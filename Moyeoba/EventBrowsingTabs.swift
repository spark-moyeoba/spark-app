import Foundation
import Observation
import SwiftUI

enum EventBrowsingRoute: Hashable {
  case detail(UUID)
}

enum EventPresentation {
  static func attendanceText(
    for event: Event,
    currentUserID: UUID
  ) -> String {
    statusText(event.participant(withID: currentUserID)?.status)
  }

  static func statusText(_ status: AttendanceStatus?) -> String {
    switch status {
    case .pending:
      "응답 대기"
    case .attending:
      "참석"
    case .declined:
      "불참"
    case .maybe:
      "미정"
    case .waitlisted:
      "대기 중"
    case nil:
      "참여 대상 아님"
    }
  }

  static func statusSymbolName(_ status: AttendanceStatus?) -> String {
    switch status {
    case .pending:
      "clock"
    case .attending:
      "checkmark.circle"
    case .declined:
      "xmark.circle"
    case .maybe:
      "questionmark.circle"
    case .waitlisted:
      "hourglass"
    case nil:
      "person.crop.circle"
    }
  }

  static func creatorName(
    for event: Event,
    catalog: DemoCatalog
  ) -> String {
    catalog.user(withID: event.creatorID)?.displayName ?? "알 수 없음"
  }

  static func creatorText(
    for event: Event,
    catalog: DemoCatalog,
    currentUserID: UUID
  ) -> String {
    if event.creatorID == currentUserID {
      return "내가 만든 모임"
    }
    return "주최자 \(creatorName(for: event, catalog: catalog))"
  }

  static func groupName(
    for event: Event,
    catalog: DemoCatalog
  ) -> String {
    catalog.groups.first(where: { $0.id == event.groupID })?.name
      ?? "알 수 없는 그룹"
  }

  static func accessibilitySummary(
    for event: Event,
    catalog: DemoCatalog,
    currentUserID: UUID
  ) -> String {
    [
      MoyeobaDateText.interval(start: event.start, end: event.end),
      "참석 \(event.attendingCount)명, 정원 \(event.capacity)명",
      "내 상태 \(attendanceText(for: event, currentUserID: currentUserID))",
      creatorText(
        for: event,
        catalog: catalog,
        currentUserID: currentUserID
      ),
    ].joined(separator: ", ")
  }
}

private enum EventBrowsingOrdering {
  static func sorted(_ events: [Event]) -> [Event] {
    events.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      if $0.end != $1.end {
        return $0.end < $1.end
      }
      return $0.id.uuidString < $1.id.uuidString
    }
  }
}

@MainActor
@Observable
final class HomeTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let calendar: Calendar
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<[Event]> = .idle

  private(set) var phase: SnapshotPhase<[Event]> = .idle
  private(set) var selectedDate: Date

  init(
    eventRepository: any EventRepository,
    clock: AppClock = .system()
  ) {
    self.eventRepository = eventRepository
    calendar = MoyeobaTime.seoulCalendar()
    selectedDate = calendar.startOfDay(for: clock.now())
  }

  var weekDates: [Date] {
    guard let interval = calendar.dateInterval(
      of: .weekOfYear,
      for: selectedDate
    ) else {
      preconditionFailure("A valid Seoul date must belong to a week")
    }
    return (0..<7).map { dayOffset in
      guard let date = calendar.date(
        byAdding: .day,
        value: dayOffset,
        to: interval.start
      ) else {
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
    guard weekDates.contains(where: {
      calendar.isDate($0, inSameDayAs: normalizedDate)
    }) else {
      return
    }
    selectedDate = normalizedDate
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
@Observable
final class EventsTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<[Event]> = .idle

  private(set) var phase: SnapshotPhase<[Event]> = .idle
  private(set) var snapshotDate: Date

  init(
    eventRepository: any EventRepository,
    clock: AppClock = .system()
  ) {
    self.eventRepository = eventRepository
    self.clock = clock
    snapshotDate = clock.now()
  }

  var upcomingEvents: [Event] {
    guard case .loaded(let events) = phase else { return [] }
    return events.filter { $0.start >= snapshotDate }
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let requestedAt = clock.now()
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
      snapshotDate = requestedAt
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
    }
  }

  @ViewBuilder
  private func destination(for route: EventBrowsingRoute) -> some View {
    switch route {
    case .detail(let eventID):
      EventDetailRoot(
        environment: environment,
        eventID: eventID,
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
    List {
      Section {
        VStack(alignment: .leading, spacing: 6) {
          Text("\(environment.catalog.currentUser.displayName)님, 안녕하세요")
            .font(.title2.bold())
          Text("함께할 모임을 날짜별로 확인해 보세요.")
            .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
      }

      Section {
        WeekDateSelector(model: model)
      }

      Section(MoyeobaDateText.fullDate(model.selectedDate)) {
        if model.eventsForSelectedDate.isEmpty {
          ContentUnavailableView(
            "선택한 날짜에 모임이 없어요",
            systemImage: "calendar.badge.clock",
            description: Text("다른 날짜를 선택해 확인해 보세요.")
          )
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
struct EventsTabRoot: View {
  private let environment: AppEnvironment
  private let isSelected: Bool
  @State private var model: EventsTabModel

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _model = State(
      initialValue: EventsTabModel(
        eventRepository: environment.eventRepository,
        clock: environment.clock
      )
    )
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("모임")
        .navigationDestination(for: EventBrowsingRoute.self) { route in
          destination(for: route)
        }
    }
    .task(id: isSelected) {
      guard isSelected else { return }
      await model.reload()
    }
  }

  @ViewBuilder
  private func destination(for route: EventBrowsingRoute) -> some View {
    switch route {
    case .detail(let eventID):
      EventDetailRoot(
        environment: environment,
        eventID: eventID,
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
        description: "예정된 모임을 다시 불러와 주세요.",
        accessibilityIdentifier: "events.error"
      ) {
        Task { @MainActor [model] in await model.reload() }
      }
    case .loaded:
      if model.upcomingEvents.isEmpty {
        ContentUnavailableView(
          "예정된 모임이 없어요",
          systemImage: "person.3",
          description: Text("새 모임이 생기면 여기에 표시돼요.")
        )
        .accessibilityIdentifier("events.empty")
      } else {
        List(model.upcomingEvents) { event in
          NavigationLink(value: EventBrowsingRoute.detail(event.id)) {
            EventSummaryRow(
              event: event,
              catalog: environment.catalog,
              currentUserID: environment.catalog.currentUser.id
            )
          }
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
          .accessibilityIdentifier(
            "events.event.\(event.id.uuidString.lowercased())"
          )
        }
        .accessibilityIdentifier("events.content")
      }
    }
  }
}

struct EventSnapshotFailureView: View {
  let description: String
  let accessibilityIdentifier: String
  let retry: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label("불러오지 못했어요", systemImage: "exclamationmark.triangle")
    } description: {
      Text(description)
    } actions: {
      Button("다시 시도", action: retry)
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("\(accessibilityIdentifier).retry")
    }
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}

@MainActor
private struct WeekDateSelector: View {
  @Bindable var model: HomeTabModel

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(MoyeobaDateText.monthYear(model.selectedDate))
        .font(.headline)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("home.month")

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

private struct EventSummaryRow: View {
  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(event.title)
        .font(.headline)
        .foregroundStyle(.primary)
      Label(
        MoyeobaDateText.interval(start: event.start, end: event.end),
        systemImage: "clock"
      )
      Label(
        "참석 \(event.attendingCount)명 · 정원 \(event.capacity)명",
        systemImage: "person.2"
      )
      Label(
        "내 상태 · \(EventPresentation.attendanceText(for: event, currentUserID: currentUserID))",
        systemImage: EventPresentation.statusSymbolName(
          event.participant(withID: currentUserID)?.status
        )
      )
      Label(
        EventPresentation.creatorText(
          for: event,
          catalog: catalog,
          currentUserID: currentUserID
        ),
        systemImage: "crown"
      )
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .padding(.vertical, 4)
  }
}
