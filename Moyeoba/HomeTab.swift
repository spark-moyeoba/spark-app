import Foundation
import Observation
import SwiftUI
import UIKit

@MainActor
@Observable
final class HomeTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let calendar: Calendar
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<[Event]> = .idle

  private(set) var phase: SnapshotPhase<[Event]> = .idle
  private(set) var selectedDate: Date
  private(set) var today: Date

  init(
    eventRepository: any EventRepository,
    clock: AppClock = .system()
  ) {
    self.eventRepository = eventRepository
    self.clock = clock
    let calendar = MoyeobaTime.seoulCalendar()
    self.calendar = calendar
    let startOfToday = calendar.startOfDay(for: clock.now())
    today = startOfToday
    selectedDate = startOfToday
  }

  private var nextSeoulMidnight: Date {
    guard
      let next = calendar.date(
        byAdding: .day,
        value: 1,
        to: calendar.startOfDay(for: clock.now())
      )
    else {
      preconditionFailure("A Seoul midnight must be constructible")
    }
    return next
  }

  // 앱을 켜둔 채 자정을 넘겨도 "오늘"이 어제에 머물지 않도록 한다.
  // 사용자가 다른 날짜를 탐색 중이었다면 선택은 보존한다.
  func refreshToday() {
    let newToday = calendar.startOfDay(for: clock.now())
    guard newToday != today else { return }
    let wasViewingToday = calendar.isDate(
      selectedDate,
      inSameDayAs: today
    )
    today = newToday
    if wasViewingToday {
      selectedDate = newToday
    }
  }

  // 화면이 살아 있는 동안 서울 자정마다 다시 발화한다. 호출한 Task가
  // 취소되면 루프도 함께 끝나고, 늦게 깨어난 경우는 foreground 복귀의
  // refreshToday()가 보완한다.
  func runMidnightRefreshLoop() async {
    while !Task.isCancelled {
      do {
        try await clock.sleep(until: nextSeoulMidnight)
      } catch {
        return
      }
      guard !Task.isCancelled else { return }
      refreshToday()
      await reload()
    }
  }

  var weekDates: [Date] {
    guard
      let interval = calendar.dateInterval(
        of: .weekOfYear,
        for: selectedDate
      )
    else {
      preconditionFailure("A valid Seoul date must belong to a week")
    }
    return (0..<7).map { dayOffset in
      guard
        let date = calendar.date(
          byAdding: .day,
          value: dayOffset,
          to: interval.start
        )
      else {
        preconditionFailure("A Seoul week date must be constructible")
      }
      return date
    }
  }

  var eventsForSelectedDate: [Event] {
    guard case .loaded(let events) = phase,
      let nextDate = calendar.date(
        byAdding: .day,
        value: 1,
        to: selectedDate
      )
    else {
      return []
    }

    return events.filter {
      selectedDate <= $0.start && $0.start < nextDate
    }
  }

  func selectDate(_ date: Date) {
    let normalizedDate = calendar.startOfDay(for: date)
    guard
      weekDates.contains(where: {
        calendar.isDate($0, inSameDayAs: normalizedDate)
      })
    else {
      return
    }
    selectedDate = normalizedDate
  }

  func moveWeek(by offset: Int) {
    guard offset != 0,
      let shiftedDate = calendar.date(
        byAdding: .weekOfYear,
        value: offset,
        to: selectedDate
      )
    else {
      return
    }
    selectedDate = calendar.startOfDay(for: shiftedDate)
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let previousPhase: SnapshotPhase<[Event]>
    if case .loading = phase {
      previousPhase = settledPhase
    } else {
      previousPhase = phase
    }
    phase = .loading

    do {
      let snapshot = try await eventRepository.snapshot()
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      let loadedPhase = SnapshotPhase.loaded(
        EventBrowsingOrdering.sorted(snapshot.events)
      )
      settledPhase = loadedPhase
      phase = loadedPhase
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = previousPhase
    } catch {
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }
      settledPhase = .failed
      phase = .failed
    }
  }
}

@MainActor
struct HomeTabRoot: View {
  private let environment: AppEnvironment
  private let isSelected: Bool
  @State private var model: HomeTabModel
  @Environment(\.scenePhase) private var scenePhase

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _model = State(
      initialValue: HomeTabModel(
        eventRepository: environment.eventRepository,
        clock: environment.clock
      )
    )
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("홈")
        .navigationDestination(for: EventBrowsingRoute.self) { route in
          destination(for: route)
        }
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
      await model.runMidnightRefreshLoop()
    }
    .onChange(of: scenePhase) { _, newPhase in
      guard newPhase == .active, isSelected else { return }
      model.refreshToday()
      Task { await model.reload() }
    }
  }

  @ViewBuilder
  private func destination(for route: EventBrowsingRoute) -> some View {
    switch route {
    case .detail(let eventID):
      EventDetailRoot(
        environment: environment,
        eventID: eventID,
        isSelected: isSelected,
        onEventChanged: {
          Task { @MainActor [model] in await model.reload() }
        }
      )
    case .group(let groupID):
      GroupDetailRoot(
        environment: environment,
        groupID: groupID,
        isSelected: isSelected
      )
    }
  }

  @ViewBuilder
  private var content: some View {
    switch model.phase {
    case .idle, .loading:
      SnapshotLoadingView()
    case .failed:
      EventSnapshotFailureView(
        description: "홈의 모임을 다시 불러와 주세요.",
        accessibilityIdentifier: "home.error"
      ) {
        Task { @MainActor [model] in await model.reload() }
      }
    case .loaded:
      loadedContent
    }
  }

  private var loadedContent: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 20) {
        VStack(alignment: .leading, spacing: 6) {
          Text("\(environment.catalog.currentUser.displayName)님, 안녕하세요")
            .font(.title2.bold())
          Text("날짜를 고르고 함께할 모임을 확인해 보세요.")
            .foregroundStyle(.secondary)
        }

        WeekDateSelector(model: model)
          .padding(16)
          .background(
            Color(uiColor: .secondarySystemGroupedBackground),
            in: RoundedRectangle(cornerRadius: 16)
          )

        VStack(alignment: .leading, spacing: 12) {
          Text(MoyeobaDateText.fullDate(model.selectedDate))
            .font(.title3.bold())
            .accessibilityAddTraits(.isHeader)

          if model.eventsForSelectedDate.isEmpty {
            ContentUnavailableView(
              "선택한 날짜에 모임이 없어요",
              systemImage: "calendar.badge.clock",
              description: Text("다른 날짜를 선택해 확인해 보세요.")
            )
            .frame(maxWidth: .infinity, minHeight: 220)
            .accessibilityIdentifier("home.empty")
          } else {
            ForEach(model.eventsForSelectedDate) { event in
              eventLink(
                event,
                accessibilityIdentifier: Self.eventIdentifier(
                  prefix: "home",
                  eventID: event.id
                )
              )
            }
          }
        }
      }
      .padding(.horizontal, 16)
      .padding(.bottom, 24)
    }
    .background(Color(uiColor: .systemGroupedBackground))
    .accessibilityIdentifier("home.content")
  }

  private func eventLink(
    _ event: Event,
    accessibilityIdentifier: String
  ) -> some View {
    NavigationLink(value: EventBrowsingRoute.detail(event.id)) {
      EventSummaryRow(
        event: event,
        catalog: environment.catalog,
        currentUserID: environment.catalog.currentUser.id
      )
    }
    .buttonStyle(.plain)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(event.title)
    .accessibilityValue(
      EventPresentation.accessibilitySummary(
        for: event,
        catalog: environment.catalog,
        currentUserID: environment.catalog.currentUser.id
      )
    )
    .accessibilityHint("모임 상세를 엽니다.")
    .accessibilityIdentifier(accessibilityIdentifier)
  }

  private static func eventIdentifier(
    prefix: String,
    eventID: UUID
  ) -> String {
    "\(prefix).event.\(eventID.uuidString.lowercased())"
  }
}

@MainActor
private struct WeekDateSelector: View {
  @Bindable var model: HomeTabModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      HStack {
        Button {
          model.moveWeek(by: -1)
        } label: {
          Image(systemName: "chevron.left")
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("이전 주")
        .accessibilityIdentifier("home.week.previous")

        Spacer()

        Text(MoyeobaDateText.monthYear(model.selectedDate))
          .font(.headline)
          .accessibilityAddTraits(.isHeader)
          .accessibilityIdentifier("home.month")

        Spacer()

        Button {
          model.moveWeek(by: 1)
        } label: {
          Image(systemName: "chevron.right")
            .frame(minWidth: 44, minHeight: 44)
        }
        .accessibilityLabel("다음 주")
        .accessibilityIdentifier("home.week.next")
      }

      ScrollView(.horizontal, showsIndicators: false) {
        HStack(spacing: 6) {
          ForEach(model.weekDates, id: \.self) { date in
            dateButton(date)
          }
        }
      }
    }
    .padding(.vertical, 4)
  }

  private func dateButton(_ date: Date) -> some View {
    let isSelected = MoyeobaTime.seoulCalendar().isDate(
      date,
      inSameDayAs: model.selectedDate
    )

    return Button {
      model.selectDate(date)
    } label: {
      VStack(spacing: 5) {
        Text(MoyeobaDateText.shortWeekday(date))
          .font(.caption)
        Text(MoyeobaDateText.dayNumber(date))
          .font(.body.weight(.semibold))
      }
      .frame(minWidth: 44, minHeight: 48)
      .foregroundStyle(isSelected ? Color.white : Color.primary)
      .background(
        isSelected ? Color.accentColor : Color.secondary.opacity(0.12),
        in: RoundedRectangle(cornerRadius: 10)
      )
    }
    .buttonStyle(.plain)
    .accessibilityLabel(MoyeobaDateText.fullDate(date))
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      "home.date.\(MoyeobaDateText.dateIdentifier(date))"
    )
  }
}
