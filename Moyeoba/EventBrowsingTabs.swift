import Foundation
import Observation
import SchedulingEngine
import SwiftUI
import UIKit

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

  static func waitlistStateText(
    for event: Event,
    participantID: UUID
  ) -> String? {
    guard let entry = event.waitlistEntry(for: participantID) else {
      return nil
    }
    return waitlistStateText(entry.status)
  }

  static func waitlistStateText(_ status: WaitlistEntryStatus) -> String {
    switch status {
    case .requested:
      "승인 대기"
    case .approved:
      "승인됨 · 좌석 대기"
    case .offered(let expiresAt):
      "참석 제안 중, 응답 기한 \(MoyeobaDateText.dateAndTime(expiresAt))"
    }
  }

  static func waitlistStateSymbolName(_ status: WaitlistEntryStatus) -> String {
    switch status {
    case .requested:
      "clock"
    case .approved:
      "checkmark.seal"
    case .offered:
      "envelope"
    }
  }

  static func capacityText(for event: Event) -> String {
    "참석 \(event.attendingCount)명, 제안 예약 \(event.activeOfferCount)명, 정원 \(event.capacity)명"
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
    var facts = [
      MoyeobaDateText.interval(start: event.start, end: event.end),
      capacityText(for: event),
      "내 상태 \(attendanceText(for: event, currentUserID: currentUserID))",
      creatorText(
        for: event,
        catalog: catalog,
        currentUserID: currentUserID
      ),
    ]
    if let waitlistState = waitlistStateText(
      for: event,
      participantID: currentUserID
    ) {
      facts.insert("대기 상태 \(waitlistState)", at: 3)
    }
    if event.lifecycle == .cancelled {
      facts.insert("취소된 모임", at: 0)
    }
    return facts.joined(separator: ", ")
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
        isSelected: isSelected,
        onEventChanged: {
          Task { @MainActor [model] in await model.reload() }
        }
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
  @State private var creationPresentation: EventCreationPresentation?

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _model = State(
      initialValue: EventsTabModel(
        eventRepository: environment.eventRepository,
        clock: environment.clock
      )
    )
    _creationPresentation = State(initialValue: nil)
  }

  var body: some View {
    NavigationStack {
      content
        .navigationTitle("모임")
        .navigationDestination(for: EventBrowsingRoute.self) { route in
          destination(for: route)
        }
        .toolbar {
          ToolbarItem(placement: .primaryAction) {
            Button {
              presentCreation()
            } label: {
              Label("모임 만들기", systemImage: "plus")
            }
            .disabled(
              creationPresentation != nil
                || environment.catalog.groups.isEmpty
            )
            .accessibilityIdentifier("events.add")
          }
        }
    }
    .sheet(item: $creationPresentation) { presentation in
      EventCreationFlowView(
        model: presentation.model,
        catalog: environment.catalog,
        onCancel: { creationPresentation = nil },
        onCreated: { _ in
          creationPresentation = nil
          Task { @MainActor [model] in await model.reload() }
        }
      )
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
        isSelected: isSelected,
        onEventChanged: {
          Task { @MainActor [model] in await model.reload() }
        }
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
        ContentUnavailableView {
          Label("예정된 모임이 없어요", systemImage: "person.3")
            .accessibilityIdentifier("events.empty")
        } description: {
          Text("새 모임을 만들어 함께할 시간을 찾아보세요.")
        } actions: {
          Button("모임 만들기") {
            presentCreation()
          }
          .buttonStyle(.borderedProminent)
          .disabled(environment.catalog.groups.isEmpty)
          .accessibilityIdentifier("events.empty.create")
        }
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

  private func presentCreation() {
    guard creationPresentation == nil,
      !environment.catalog.groups.isEmpty
    else {
      return
    }
    let creationModel = EventCreationModel(
      draft: EventCreationModel.defaultDraft(
        catalog: environment.catalog,
        clock: environment.clock
      ),
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    creationPresentation = EventCreationPresentation(model: creationModel)
  }
}

@MainActor
private struct EventCreationPresentation: Identifiable {
  let id = UUID()
  let model: EventCreationModel
}

@MainActor
struct EventCreationFlowView: View {
  @Bindable var model: EventCreationModel
  let catalog: DemoCatalog
  let onCancel: () -> Void
  let onCreated: (Event) -> Void

  @State private var showsForm = true
  @Environment(\.scenePhase) private var scenePhase

  var body: some View {
    NavigationStack {
      flowContent
        .toolbar {
          ToolbarItem(placement: .cancellationAction) {
            Button("취소", action: onCancel)
              .disabled(isBusy)
              .accessibilityIdentifier(model.accessibilityID("cancel"))
          }
        }
    }
    .environment(\.calendar, MoyeobaTime.seoulCalendar())
    .environment(\.timeZone, MoyeobaTime.seoulCalendar().timeZone)
    .interactiveDismissDisabled(isBusy)
    .overlay {
      if isBusy {
        ProgressView(progressText)
          .padding()
          .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 12))
          .accessibilityIdentifier(model.accessibilityID("progress"))
        }
    }
    .onChange(of: scenePhase) { _, phase in
      if phase == .active {
        model.refreshClockState()
        model.refreshAppleCalendarAuthorization()
      }
    }
    .onReceive(
      NotificationCenter.default.publisher(
        for: SystemAppleCalendarBusyProvider.storeChangedNotification
      )
    ) { _ in
      model.appleCalendarDidChange()
    }
  }

  @ViewBuilder
  private var flowContent: some View {
    if showsForm {
      EventCreationFormView(
        model: model,
        catalog: catalog,
        onResultsReady: { showsForm = false }
      )
    } else {
      switch model.phase {
      case .calendarFetchFailed:
        EventCreationCalendarFetchFailureView(
          model: model,
          onModify: { returnToForm() },
          onCompleted: onCreated
        )
      case .noCandidates(let reasons):
        EventCreationNoCandidatesView(
          model: model,
          reasons: reasons,
          onModify: {
            model.returnToEditing()
            showsForm = true
          },
          onCompleted: onCreated
        )
      case .recommendations, .saving, .failed, .created:
        EventCreationRecommendationsView(
          model: model,
          onModify: {
            returnToForm()
          },
          onCreated: onCreated
        )
      case .editing, .calculating:
        EventCreationFormView(
          model: model,
          catalog: catalog,
          onResultsReady: { showsForm = false }
        )
      }
    }
  }

  private var isBusy: Bool {
    switch model.phase {
    case .calculating, .saving:
      true
    default:
      false
    }
  }

  private var progressText: String {
    if model.phase == .saving {
      return model.isRescheduling ? "시간 변경 중" : "모임 저장 중"
    }
    return "가능한 시간 계산 중"
  }

  private func returnToForm() {
    guard model.phase != .saving, !model.isCreated else { return }
    model.returnToEditing()
    showsForm = true
  }
}

private enum EventParticipantChoice: String, CaseIterable, Hashable {
  case excluded
  case participant
  case required

  var title: String {
    switch self {
    case .excluded:
      "초대 안 함"
    case .participant:
      "참가자"
    case .required:
      "필수 참석"
    }
  }
}

@MainActor
private struct EventCreationFormView: View {
  @Bindable var model: EventCreationModel
  let catalog: DemoCatalog
  let onResultsReady: () -> Void

  @FocusState private var isTitleFocused: Bool

  var body: some View {
    Form {
      if model.isRescheduling {
        Section("현재 모임") {
          LabeledContent("모임 이름", value: model.draft.title)
          LabeledContent(
            "현재 일정",
            value: baselineIntervalText
          )
        }
        Section {
          ForEach(rescheduleParticipants) { user in
            LabeledContent(
              user.displayName,
              value: model.draft.requiredParticipantIDs.contains(user.id)
                ? "필수 참석" : "참가자"
            )
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(user.displayName)
            .accessibilityValue(
              model.draft.requiredParticipantIDs.contains(user.id)
                ? "필수 참석" : "참가자"
            )
            .accessibilityIdentifier(
              model.accessibilityID(
                "participants.\(user.id.uuidString.lowercased())"
              )
            )
          }
        } header: {
          Text("참가자")
        } footer: {
          Text("시간을 다시 정할 때 참가자와 필수 참석자는 변경되지 않아요.")
        }
      } else {
        Section("기본 정보") {
          TextField("모임 이름", text: $model.draft.title)
            .focused($isTitleFocused)
            .submitLabel(.done)
            .onSubmit { isTitleFocused = false }
            .accessibilityIdentifier("event.creation.title")

          Picker("그룹", selection: $model.draft.groupID) {
            ForEach(catalog.groups) { group in
              Text(group.name).tag(group.id)
            }
          }
          .onChange(of: model.draft.groupID) { _, groupID in
            selectGroup(groupID)
          }
          .accessibilityIdentifier("event.creation.group")

          if case .failed(.input(.emptyTitle)) = model.phase {
            validationLabel("모임 이름을 입력해 주세요.")
          }
        }

        Section {
          ForEach(selectedGroupUsers) { user in
            participantControl(for: user)
          }
        } header: {
          Text("참가자")
        } footer: {
          Text("주최자는 항상 필수 참석자에 포함돼요.")
        }
      }

      Section {
        Picker("검색 종료", selection: searchPresetBinding) {
          ForEach(EventSearchHorizonPreset.allCases, id: \.self) { preset in
            Text(EventCreationCopy.title(for: preset)).tag(preset)
          }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier(model.accessibilityID("search-preset"))

        if model.draft.schedulingScope.preset == .custom {
          DatePicker(
            "마지막 날짜와 종료 시각",
            selection: customLatestCandidateEndBinding,
            in: model.draft.schedulingScope.searchStartDay...model.maximumCustomLatestCandidateEnd,
            displayedComponents: [.date, .hourAndMinute]
          )
          .accessibilityIdentifier(model.accessibilityID("search-custom-end"))
        }

        LabeledContent(
          "검색 시작",
          value: model.draft.schedulingScope.searchStartDay.formatted(
            .dateTime.year().month().day()
          )
        )

        NavigationLink {
          EventCreationRangeOverridesView(model: model)
        } label: {
          LabeledContent(
            "날짜별 시간 조정",
            value: "\(model.draft.schedulingScope.rangeOverrides.count)일"
          )
        }
        .accessibilityIdentifier(model.accessibilityID("range-overrides"))

        NavigationLink {
          EventCreationAvailabilityOverridesView(model: model)
        } label: {
          LabeledContent(
            "내 가능 여부 조정",
            value: "\(model.draft.schedulingScope.availabilityOverrides.count)칸"
          )
        }
        .accessibilityIdentifier(model.accessibilityID("availability-overrides"))

        if model.isSearchStartDayStale {
          Button("오늘 기준으로 계속") {
            model.continueWithToday()
          }
          .accessibilityIdentifier(model.accessibilityID("search-continue"))
        }
      } header: {
        Text("검색 범위")
      } footer: {
        Text("오늘을 첫날로 계산하고 지난 30분 구간은 추천하지 않아요.")
      }

      Section {
        Stepper(
          onIncrement: { changeDuration(by: 30) },
          onDecrement: { changeDuration(by: -30) }
        ) {
          LabeledContent("모임 길이", value: durationText)
        }
        .accessibilityIdentifier(model.accessibilityID("duration"))

        if !model.isRescheduling {
          Stepper(
            onIncrement: { changeCapacity(by: 1) },
            onDecrement: { changeCapacity(by: -1) }
          ) {
            LabeledContent("정원", value: "\(model.draft.capacity)명")
          }
          .accessibilityIdentifier("event.creation.capacity")

          Stepper(
            onIncrement: { changeMinimumParticipants(by: 1) },
            onDecrement: { changeMinimumParticipants(by: -1) }
          ) {
            LabeledContent(
              "최소 인원",
              value: "\(model.draft.minimumParticipants)명"
            )
          }
          .accessibilityIdentifier("event.creation.minimum")
        }
      } header: {
        Text("모임 설정")
      } footer: {
        if model.isRescheduling {
          Text("모임 길이를 바꾸면 새 종료 시각으로 후보를 다시 계산해요.")
        } else {
          Text("최소 인원은 입력 조건이며 시간 추천에는 영향을 주지 않아요.")
        }
      }

      Section {
        ForEach(EventAvoidancePreset.allCases, id: \.self) { preset in
          Toggle(
            EventCreationCopy.title(for: preset),
            isOn: avoidanceBinding(preset)
          )
          .accessibilityIdentifier(
            model.accessibilityID("avoidance.\(preset.rawValue)")
          )
        }
      } header: {
        Text("피하고 싶은 시간")
      } footer: {
        Text("복수 선택할 수 있고, 주말에는 출퇴근 선호가 적용되지 않아요.")
      }

      Section("시간대 선호") {
        Picker("시간대", selection: $model.draft.timeOrdering) {
          ForEach(EventTimeOrdering.allCases, id: \.self) { ordering in
            Text(EventCreationCopy.title(for: ordering)).tag(ordering)
          }
        }
        .pickerStyle(.navigationLink)
        .accessibilityIdentifier(model.accessibilityID("ordering"))
      }

      appleCalendarSection

      if let failure = formFailure {
        Section("확인 필요") {
          Label(
            EventCreationCopy.message(
              for: failure,
              isRescheduling: model.isRescheduling
            ),
            systemImage: "exclamationmark.circle.fill"
          )
          .foregroundStyle(.red)
          .accessibilityIdentifier(model.accessibilityID("validation"))
        }
      }

      Section {
        Button {
          findCandidates()
        } label: {
          Label("가능한 시간 찾기", systemImage: "sparkles")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(model.isRequestingAppleCalendarAccess)
        .accessibilityIdentifier(model.accessibilityID("find"))
      }
    }
    .scrollDismissesKeyboard(.interactively)
    .navigationTitle(model.isRescheduling ? "시간 다시 정하기" : "모임 만들기")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("form"))
  }

  private var appleCalendarSection: some View {
    Section {
      Toggle(
        "Apple Calendar 반영",
        isOn: Binding(
          get: { model.includesAppleCalendar },
          set: { isIncluded in
            Task { @MainActor [model] in
              await model.setAppleCalendarIncluded(isIncluded)
            }
          }
        )
      )
      .disabled(model.isRequestingAppleCalendarAccess)
      .accessibilityIdentifier(model.accessibilityID("calendar.toggle"))

      appleCalendarStatus
    } header: {
      Text("내 Calendar 일정")
    } footer: {
      if model.isRescheduling && model.includesAppleCalendar {
        Text(
          "Calendar 복사본 때문에 현재 일정 주변 후보가 제외될 수 있어요. "
            + "새 시간으로 변경해도 기존 복사본은 자동 변경되지 않아요."
        )
      } else {
        Text(
          "선택한 검색 범위만 확인하며 제목·장소 같은 세부정보는 사용하거나 저장하지 않아요."
        )
      }
    }
  }

  @ViewBuilder
  private var appleCalendarStatus: some View {
    switch model.appleCalendarSourceState {
    case .notIncluded:
      Label("Apple Calendar 미포함", systemImage: "calendar.badge.minus")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .requestingAccess:
      HStack {
        ProgressView()
        Text("Calendar 읽기 권한 확인 중")
      }
      .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .ready:
      Label("다음 계산에 Apple Calendar 반영", systemImage: "calendar")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .fetching:
      Label("Apple Calendar 불러오는 중", systemImage: "calendar")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .included:
      Label("Apple Calendar 포함", systemImage: "calendar.badge.checkmark")
        .foregroundStyle(.secondary)
        .accessibilityIdentifier(model.accessibilityID("calendar.status"))
    case .unavailable(let authorization):
      Label(
        calendarUnavailableMessage(for: authorization),
        systemImage: "calendar.badge.exclamationmark"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier(model.accessibilityID("calendar.status"))

      if authorization != .notDetermined {
        Button("설정 열기") {
          guard let url = URL(string: UIApplication.openSettingsURLString)
          else { return }
          UIApplication.shared.open(url)
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.settings"))
      }
    case .fetchFailed(let usingManualFallback):
      Label(
        usingManualFallback
          ? "Calendar를 불러오지 못해 수동 일정만 반영 중"
          : "Apple Calendar를 불러오지 못했어요.",
        systemImage: "exclamationmark.triangle"
      )
      .foregroundStyle(.orange)
      .accessibilityIdentifier(model.accessibilityID("calendar.error"))

      Button("다시 시도") {
        retryAppleCalendarFetch()
      }
      .accessibilityIdentifier(model.accessibilityID("calendar.retry"))

      if !usingManualFallback {
        Button("수동 일정만으로 계속") {
          continueWithoutAppleCalendar()
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.fallback"))
      }
    }
  }

  private func calendarUnavailableMessage(
    for authorization: AppleCalendarAuthorization
  ) -> String {
    switch authorization {
    case .notDetermined:
      "Apple Calendar 미포함"
    case .denied:
      "Calendar 읽기 권한이 거부되었어요. 수동 일정만 반영합니다."
    case .restricted:
      "Calendar 접근이 제한되었어요. 수동 일정만 반영합니다."
    case .writeOnly:
      "Calendar 읽기 권한이 없어요. 수동 일정만 반영합니다."
    case .fullAccess:
      "Apple Calendar를 다시 확인해 주세요."
    }
  }

  private func retryAppleCalendarFetch() {
    Task {
      await model.retryAppleCalendarFetch()
      finishCalendarRecoveryIfNeeded()
    }
  }

  private func continueWithoutAppleCalendar() {
    Task {
      await model.continueWithoutAppleCalendarAfterFetchFailure()
      finishCalendarRecoveryIfNeeded()
    }
  }

  private func finishCalendarRecoveryIfNeeded() {
    switch model.phase {
    case .recommendations, .noCandidates:
      isTitleFocused = false
      onResultsReady()
    default:
      break
    }
  }

  @ViewBuilder
  private func participantControl(for user: UserProfile) -> some View {
    if user.id == catalog.currentUser.id {
      LabeledContent(user.displayName, value: "주최자 · 필수 참석")
        .accessibilityIdentifier(
          "event.creation.participants.\(user.id.uuidString.lowercased())"
        )
    } else {
      Picker(
        user.displayName,
        selection: participantChoiceBinding(for: user.id)
      ) {
        ForEach(EventParticipantChoice.allCases, id: \.self) { choice in
          Text(choice.title).tag(choice)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier(
        "event.creation.participants.\(user.id.uuidString.lowercased())"
      )
    }
  }

  private var selectedGroupUsers: [UserProfile] {
    guard let group = catalog.groups.first(where: {
      $0.id == model.draft.groupID
    }) else {
      return []
    }
    return group.memberIDs.compactMap(catalog.user(withID:))
  }

  private var rescheduleParticipants: [UserProfile] {
    model.draft.participantIDs.compactMap(catalog.user(withID:))
  }

  private var baselineIntervalText: String {
    guard let event = model.baselineEvent else { return "-" }
    return MoyeobaDateText.interval(start: event.start, end: event.end)
  }

  private var durationText: String {
    let hours = model.draft.durationMinutes / 60
    let minutes = model.draft.durationMinutes % 60
    if hours == 0 { return "\(minutes)분" }
    if minutes == 0 { return "\(hours)시간" }
    return "\(hours)시간 \(minutes)분"
  }

  private var formFailure: EventCreationFailure? {
    guard case .failed(let failure) = model.phase else { return nil }
    return failure
  }

  private func selectGroup(_ groupID: UUID) {
    guard let group = catalog.groups.first(where: { $0.id == groupID }) else {
      return
    }
    var draft = model.draft
    draft.participantIDs = group.memberIDs
    draft.requiredParticipantIDs = group.memberIDs.contains(
      catalog.currentUser.id
    ) ? [catalog.currentUser.id] : []
    draft.capacity = max(1, group.memberIDs.count)
    draft.minimumParticipants = min(2, draft.capacity)
    model.draft = draft
  }

  private func participantChoiceBinding(
    for participantID: UUID
  ) -> Binding<EventParticipantChoice> {
    Binding(
      get: {
        if model.draft.requiredParticipantIDs.contains(participantID) {
          return .required
        }
        return model.draft.participantIDs.contains(participantID)
          ? .participant : .excluded
      },
      set: { choice in
        var draft = model.draft
        var participantIDs = Set(draft.participantIDs)
        switch choice {
        case .excluded:
          participantIDs.remove(participantID)
          draft.requiredParticipantIDs.remove(participantID)
        case .participant:
          participantIDs.insert(participantID)
          draft.requiredParticipantIDs.remove(participantID)
        case .required:
          participantIDs.insert(participantID)
          draft.requiredParticipantIDs.insert(participantID)
        }
        if let group = catalog.groups.first(where: {
          $0.id == draft.groupID
        }) {
          draft.participantIDs = group.memberIDs.filter {
            participantIDs.contains($0)
          }
        }
        model.draft = draft
      }
    )
  }

  private var searchPresetBinding: Binding<EventSearchHorizonPreset> {
    Binding(
      get: { model.draft.schedulingScope.preset },
      set: { model.applySearchPreset($0) }
    )
  }

  private var customLatestCandidateEndBinding: Binding<Date> {
    Binding(
      get: { model.draft.schedulingScope.latestCandidateEnd },
      set: { model.setCustomLatestCandidateEnd($0) }
    )
  }

  private func avoidanceBinding(
    _ preset: EventAvoidancePreset
  ) -> Binding<Bool> {
    Binding(
      get: { model.draft.avoidancePresets.contains(preset) },
      set: { isSelected in
        var draft = model.draft
        if isSelected {
          draft.avoidancePresets.insert(preset)
        } else {
          draft.avoidancePresets.remove(preset)
        }
        model.draft = draft
      }
    )
  }

  private func changeDuration(by amount: Int) {
    var draft = model.draft
    draft.durationMinutes = max(30, draft.durationMinutes + amount)
    model.draft = draft
  }

  private func changeCapacity(by amount: Int) {
    var draft = model.draft
    draft.capacity = max(1, draft.capacity + amount)
    model.draft = draft
  }

  private func changeMinimumParticipants(by amount: Int) {
    var draft = model.draft
    draft.minimumParticipants = max(1, draft.minimumParticipants + amount)
    model.draft = draft
  }

  private func findCandidates() {
    Task {
      await model.findCandidates()
      switch model.phase {
      case .recommendations, .noCandidates:
        isTitleFocused = false
        onResultsReady()
      case .failed(let failure):
        if failure == .input(.emptyTitle) {
          isTitleFocused = true
        }
        UIAccessibility.post(
          notification: .announcement,
          argument: EventCreationCopy.message(
            for: failure,
            isRescheduling: model.isRescheduling
          )
        )
      default:
        break
      }
    }
  }

  private func validationLabel(_ message: String) -> some View {
    Label(message, systemImage: "exclamationmark.circle.fill")
      .foregroundStyle(.red)
      .accessibilityIdentifier("event.creation.validation.title")
  }
}

@MainActor
private struct EventCreationRangeOverridesView: View {
  @Bindable var model: EventCreationModel

  var body: some View {
    List(model.searchHorizonDays, id: \.self) { day in
      NavigationLink {
        EventCreationDayRangeOverrideView(model: model, day: day)
      } label: {
        LabeledContent {
          Text(rangeSummary(for: day))
            .foregroundStyle(.secondary)
        } label: {
          Text(day, format: .dateTime.month().day().weekday())
        }
      }
      .accessibilityIdentifier(
        model.accessibilityID(
          "range-day.\(Int(day.timeIntervalSince1970))"
        )
      )
    }
    .navigationTitle("날짜별 시간 조정")
    .navigationBarTitleDisplayMode(.inline)
    .overlay {
      if model.searchHorizonDays.isEmpty {
        ContentUnavailableView(
          "조정할 날짜가 없어요",
          systemImage: "calendar.badge.exclamationmark"
        )
      }
    }
  }

  private func rangeSummary(for day: Date) -> String {
    guard let override = model.rangeOverride(on: day) else {
      return "기본 09:00–18:00"
    }
    guard !override.ranges.isEmpty else { return "제외" }
    return "직접 설정 \(override.ranges.count)개"
  }
}

@MainActor
private struct EventCreationDayRangeOverrideView: View {
  @Bindable var model: EventCreationModel
  let day: Date

  var body: some View {
    Form {
      Section {
        Toggle("이 날짜 제외", isOn: excludedBinding)
          .accessibilityIdentifier(model.accessibilityID("range-day.excluded"))
      }

      if !isExcluded {
        Section {
          if let override = model.rangeOverride(on: day) {
            ForEach(Array(override.ranges.enumerated()), id: \.element.id) {
              index,
              range in
              DatePicker(
                "시작 \(index + 1)",
                selection: rangeBinding(id: range.id, keyPath: \.start),
                in: day...endOfDay,
                displayedComponents: .hourAndMinute
              )
              DatePicker(
                "종료 \(index + 1)",
                selection: rangeBinding(id: range.id, keyPath: \.end),
                in: day...endOfDay,
                displayedComponents: .hourAndMinute
              )
              Button("시간 범위 \(index + 1) 삭제", role: .destructive) {
                removeRange(id: range.id)
              }
            }

            Button {
              addRange()
            } label: {
              Label("나뉜 시간 범위 추가", systemImage: "plus")
            }
          } else {
            LabeledContent("현재 범위", value: "09:00–18:00")
            Button("시간 직접 조정") {
              model.setRangeOverride([defaultRange], on: day)
            }
          }
        } header: {
          Text("시간 범위")
        } footer: {
          Text("30분 경계에 맞추세요. 겹치거나 맞닿은 범위는 자동으로 합쳐져요.")
        }
      }

      if model.rangeOverride(on: day) != nil {
        Section {
          Button("기본 09:00–18:00으로 되돌리기") {
            model.setRangeOverride(nil, on: day)
          }
        }
      }
    }
    .navigationTitle(day.formatted(.dateTime.month().day().weekday()))
    .navigationBarTitleDisplayMode(.inline)
  }

  private var isExcluded: Bool {
    model.rangeOverride(on: day)?.ranges.isEmpty == true
  }

  private var excludedBinding: Binding<Bool> {
    Binding(
      get: { isExcluded },
      set: { excluded in
        model.setRangeOverride(excluded ? [] : nil, on: day)
      }
    )
  }

  private var defaultRange: EventCandidateRangeDraft {
    let calendar = MoyeobaTime.seoulCalendar()
    return EventCandidateRangeDraft(
      id: UUID(),
      start: calendar.date(
        bySettingHour: 9,
        minute: 0,
        second: 0,
        of: day
      )!,
      end: calendar.date(
        bySettingHour: 18,
        minute: 0,
        second: 0,
        of: day
      )!
    )
  }

  private var endOfDay: Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(byAdding: .day, value: 1, to: day)!
      .addingTimeInterval(-1)
  }

  private func rangeBinding(
    id: UUID,
    keyPath: WritableKeyPath<EventCandidateRangeDraft, Date>
  ) -> Binding<Date> {
    Binding(
      get: {
        model.rangeOverride(on: day)?.ranges.first(where: { $0.id == id })?[
          keyPath: keyPath
        ] ?? day
      },
      set: { date in
        guard var ranges = model.rangeOverride(on: day)?.ranges,
          let index = ranges.firstIndex(where: { $0.id == id })
        else { return }
        ranges[index][keyPath: keyPath] = date
        model.setRangeOverride(ranges, on: day)
      }
    )
  }

  private func addRange() {
    let calendar = MoyeobaTime.seoulCalendar()
    guard let start = calendar.date(
      bySettingHour: 18,
      minute: 30,
      second: 0,
      of: day
    ), let end = calendar.date(
      bySettingHour: 19,
      minute: 30,
      second: 0,
      of: day
    ) else { return }
    var ranges = model.rangeOverride(on: day)?.ranges ?? []
    ranges.append(EventCandidateRangeDraft(id: UUID(), start: start, end: end))
    model.setRangeOverride(ranges, on: day)
  }

  private func removeRange(id: UUID) {
    guard var ranges = model.rangeOverride(on: day)?.ranges else { return }
    ranges.removeAll { $0.id == id }
    model.setRangeOverride(ranges, on: day)
  }
}

@MainActor
private struct EventCreationAvailabilityOverridesView: View {
  @Bindable var model: EventCreationModel

  var body: some View {
    List(model.availabilityOverrideCellStarts, id: \.self) { cellStart in
      Picker(
        cellStart.formatted(.dateTime.month().day().weekday().hour().minute()),
        selection: statusBinding(at: cellStart)
      ) {
        ForEach(EventAvailabilityOverrideStatus.allCases, id: \.self) {
          status in
          Text(EventCreationCopy.title(for: status)).tag(status)
        }
      }
      .pickerStyle(.menu)
      .accessibilityIdentifier(
        model.accessibilityID(
          "availability.\(Int(cellStart.timeIntervalSince1970))"
        )
      )
    }
    .navigationTitle("내 가능 여부")
    .navigationBarTitleDisplayMode(.inline)
    .safeAreaInset(edge: .bottom) {
      Text("가능은 내 자동 busy와 30분 buffer보다 우선하고, 불가능에는 buffer를 더하지 않아요.")
        .font(.footnote)
        .foregroundStyle(.secondary)
        .padding()
        .background(.bar)
    }
  }

  private func statusBinding(
    at cellStart: Date
  ) -> Binding<EventAvailabilityOverrideStatus> {
    Binding(
      get: { model.availabilityOverrideStatus(at: cellStart) },
      set: { model.setAvailabilityOverride($0, at: cellStart) }
    )
  }
}

@MainActor
private struct EventCreationCalendarFetchFailureView: View {
  @Bindable var model: EventCreationModel
  let onModify: () -> Void
  let onCompleted: (Event) -> Void

  var body: some View {
    List {
      if let baselineEvent = model.baselineEvent {
        Section("현재 일정") {
          Button {
            model.selectBaseline()
          } label: {
            Label(
              MoyeobaDateText.interval(
                start: baselineEvent.start,
                end: baselineEvent.end
              ),
              systemImage: model.isBaselineSelected
                ? "checkmark.circle.fill" : "calendar"
            )
          }
          .accessibilityIdentifier("event.reschedule.baseline")

          if model.isBaselineSelected {
            Button("현재 일정 유지") {
              if let event = model.keepBaseline() {
                onCompleted(event)
              }
            }
            .buttonStyle(.borderedProminent)
            .accessibilityIdentifier("event.reschedule.confirm")
          }
        }
      }

      Section("Apple Calendar") {
        Label(
          "Apple Calendar를 불러오지 못해 추천을 아직 계산하지 않았어요.",
          systemImage: "exclamationmark.triangle.fill"
        )
        .foregroundStyle(.orange)
        .accessibilityIdentifier(model.accessibilityID("calendar.error"))

        Button("다시 시도") {
          Task { await model.retryAppleCalendarFetch() }
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.retry"))

        Button("수동 일정만으로 계속") {
          Task {
            await model.continueWithoutAppleCalendarAfterFetchFailure()
          }
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.fallback"))
      }

      Section {
        Button("조건 수정", action: onModify)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
    }
    .navigationTitle("Calendar 확인 필요")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("calendar.failure"))
  }
}

@MainActor
private struct AppleCalendarManualFallbackNotice: View {
  @Bindable var model: EventCreationModel

  var body: some View {
    if model.appleCalendarSourceState
      == .fetchFailed(usingManualFallback: true)
    {
      Section("Apple Calendar") {
        Label(
          "Calendar를 불러오지 못해 수동 일정만 반영한 결과예요.",
          systemImage: "exclamationmark.triangle"
        )
        .foregroundStyle(.orange)
        .accessibilityIdentifier(model.accessibilityID("calendar.error"))

        Button("Apple Calendar 다시 시도") {
          Task { await model.retryAppleCalendarFetch() }
        }
        .accessibilityIdentifier(model.accessibilityID("calendar.retry"))
      }
    }
  }
}

@MainActor
private struct EventCreationRecommendationsView: View {
  @Bindable var model: EventCreationModel
  let onModify: () -> Void
  let onCreated: (Event) -> Void

  var body: some View {
    List {
      if let baselineEvent = model.baselineEvent {
        Section("현재 일정") {
          Button {
            model.selectBaseline()
          } label: {
            HStack {
              VStack(alignment: .leading, spacing: 4) {
                Text("현재 일정 유지")
                  .font(.headline)
                Text(
                  MoyeobaDateText.interval(
                    start: baselineEvent.start,
                    end: baselineEvent.end
                  )
                )
                .font(.subheadline)
                .foregroundStyle(.secondary)
              }
              Spacer()
              if model.isBaselineSelected {
                Image(systemName: "checkmark.circle.fill")
                  .foregroundStyle(.tint)
              }
            }
            .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityAddTraits(
            model.isBaselineSelected ? .isSelected : []
          )
          .accessibilityIdentifier("event.reschedule.baseline")
        }
      }

      AppleCalendarManualFallbackNotice(model: model)

      Section("추천 시간") {
        ForEach(model.topCandidates, id: \.candidate.interval) { candidate in
          candidateRow(candidate)
        }
      }

      Section {
        NavigationLink {
          EventCreationAllCandidatesView(model: model)
        } label: {
          LabeledContent(
            "전체 availability timeline",
            value: "\(model.timelineEvaluations.count)개"
          )
        }
        .disabled(
          model.timelineEvaluations.isEmpty || model.phase != .recommendations
        )
        .accessibilityIdentifier(model.accessibilityID("show-all"))
      }

      if let failure {
        Section("확인 필요") {
          Label(
            EventCreationCopy.message(
              for: failure,
              isRescheduling: model.isRescheduling
            ),
            systemImage: "exclamationmark.triangle.fill"
          )
          .foregroundStyle(.red)
          .accessibilityIdentifier(model.accessibilityID("error"))
        }
      }

      Section {
        Button {
          createEvent()
        } label: {
          Label(confirmTitle, systemImage: "checkmark.circle.fill")
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canConfirm)
        .accessibilityIdentifier(model.accessibilityID("confirm"))

        Button("조건 수정", action: onModify)
          .frame(maxWidth: .infinity)
          .disabled(model.phase == .saving || model.isCreated)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
    }
    .navigationTitle("추천 시간")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("recommendations"))
    .onAppear { model.recommendationScreenDidAppear() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }

  private var failure: EventCreationFailure? {
    guard case .failed(let failure) = model.phase else { return nil }
    return failure
  }

  private var canConfirm: Bool {
    guard model.selectedCandidate != nil || model.isBaselineSelected else {
      return false
    }
    switch model.phase {
    case .recommendations, .noCandidates, .failed(.creationUnavailable):
      return true
    default:
      return false
    }
  }

  private var confirmTitle: String {
    if model.phase == .failed(.creationUnavailable) {
      return model.isRescheduling ? "다시 변경" : "다시 저장"
    }
    if model.isBaselineSelected {
      return "현재 일정 유지"
    }
    return model.isRescheduling ? "이 시간으로 변경" : "이 시간으로 모임 만들기"
  }

  private func candidateRow(
    _ candidate: RankedCandidate
  ) -> some View {
    EventCandidateChoiceRow(
      candidate: candidate,
      isSelected: model.selectedCandidate == candidate,
      isEnabled: model.phase == .recommendations,
      accessibilityPrefix: model.accessibilityPrefix
    ) {
      model.selectCandidate(candidate)
    }
  }

  private func createEvent() {
    if model.isBaselineSelected, let event = model.keepBaseline() {
      onCreated(event)
      return
    }

    Task {
      if let event = await model.saveSelectedEvent() {
        onCreated(event)
      } else if case .failed(let failure) = model.phase {
        UIAccessibility.post(
          notification: .announcement,
          argument: EventCreationCopy.message(
            for: failure,
            isRescheduling: model.isRescheduling
          )
        )
      }
    }
  }
}

@MainActor
private struct EventCreationAllCandidatesView: View {
  @Bindable var model: EventCreationModel
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    List(model.timelineEvaluations, id: \.self) { evaluation in
      EventCandidateEvaluationRow(
        evaluation: evaluation,
        selectedCandidate: model.selectedCandidate,
        isEnabled: model.phase == .recommendations,
        accessibilityPrefix: model.accessibilityPrefix
      ) {
        model.selectEvaluation(evaluation)
      }
    }
    .navigationTitle("전체 availability")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("all"))
    .toolbar {
      ToolbarItem(placement: .confirmationAction) {
        Button("완료") { dismiss() }
          .accessibilityIdentifier(model.accessibilityID("all.done"))
      }
    }
    .onAppear { model.recommendationScreenDidAppear() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }
}

private struct EventCandidateEvaluationRow: View {
  let evaluation: CandidateEvaluation
  let selectedCandidate: RankedCandidate?
  let isEnabled: Bool
  let accessibilityPrefix: String
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 6) {
          Text(
            MoyeobaDateText.interval(
              start: evaluation.interval.start,
              end: evaluation.interval.end
            )
          )
          .font(.headline)
          .foregroundStyle(.primary)

          Text(
            "가능 \(evaluation.availableParticipantCount) / 전체 \(evaluation.totalParticipantCount)"
          )
          .font(.subheadline)
          .foregroundStyle(.secondary)

          Label(
            evaluation.isSelectable
              ? "필수 참석자 모두 가능"
              : "필수 참석자 \(evaluation.unavailableRequiredParticipantIDs.count)명 불가",
            systemImage: evaluation.isSelectable
              ? "checkmark.circle" : "xmark.circle"
          )
          .font(.subheadline)
          .foregroundStyle(
            evaluation.isSelectable ? Color.secondary : Color.orange
          )
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if isSelected {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.tint)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled || !evaluation.isSelectable)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      "\(accessibilityPrefix).candidate.\(identifier)"
    )
  }

  private var isSelected: Bool {
    selectedCandidate?.candidate.interval == evaluation.interval
      && selectedCandidate?.candidate.sourceRangeID == evaluation.sourceRangeID
  }

  private var identifier: String {
    let start = Int(evaluation.interval.start.timeIntervalSince1970)
    let end = Int(evaluation.interval.end.timeIntervalSince1970)
    return "\(start).\(end)"
  }
}

private struct EventCandidateChoiceRow: View {
  let candidate: RankedCandidate
  let isSelected: Bool
  let isEnabled: Bool
  let accessibilityPrefix: String
  let select: () -> Void

  var body: some View {
    Button(action: select) {
      HStack(alignment: .top, spacing: 12) {
        VStack(alignment: .leading, spacing: 6) {
          Text(
            MoyeobaDateText.interval(
              start: candidate.candidate.interval.start,
              end: candidate.candidate.interval.end
            )
          )
          .font(.headline)
          .foregroundStyle(.primary)

          ForEach(factTexts, id: \.self) { fact in
            Text(fact)
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)

        if isSelected {
          Image(systemName: "checkmark.circle.fill")
            .foregroundStyle(.tint)
            .accessibilityHidden(true)
        }
      }
      .padding(.vertical, 6)
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .disabled(!isEnabled)
    .accessibilityElement(children: .ignore)
    .accessibilityLabel(
      MoyeobaDateText.interval(
        start: candidate.candidate.interval.start,
        end: candidate.candidate.interval.end
      )
    )
    .accessibilityValue(factTexts.joined(separator: ", "))
    .accessibilityHint("이 시간을 선택합니다.")
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .accessibilityIdentifier(
      "\(accessibilityPrefix).candidate.\(EventCreationCopy.identifier(for: candidate))"
    )
  }

  private var factTexts: [String] {
    candidate.facts.map(EventCreationCopy.text(for:))
  }
}

private struct EventCreationNoCandidatesView: View {
  @Bindable var model: EventCreationModel
  let reasons: Set<NoCandidateReason>
  let onModify: () -> Void
  let onCompleted: (Event) -> Void

  var body: some View {
    List {
      if let baselineEvent = model.baselineEvent {
        Section("현재 일정") {
          Button {
            completeWithBaseline()
          } label: {
            VStack(alignment: .leading, spacing: 4) {
              Text("현재 일정 유지")
                .font(.headline)
              Text(
                MoyeobaDateText.interval(
                  start: baselineEvent.start,
                  end: baselineEvent.end
                )
              )
              .font(.subheadline)
              .foregroundStyle(.secondary)
            }
          }
          .accessibilityIdentifier("event.reschedule.baseline")
        }
      }

      AppleCalendarManualFallbackNotice(model: model)

      Section {
        ContentUnavailableView(
          model.isRescheduling
            ? "새로 선택할 시간이 없어요" : "가능한 시간이 없어요",
          systemImage: "calendar.badge.exclamationmark",
          description: Text(
            model.isRescheduling
              ? "현재 일정을 유지하거나 조건을 바꾸고 다시 찾아보세요."
              : "조건을 바꾸고 다시 찾아보세요."
          )
        )
      }

      if !reasonTexts.isEmpty {
        Section("확인할 조건") {
          ForEach(reasonTexts, id: \.self) { reason in
            Label(reason, systemImage: "info.circle")
          }
        }
      }

      if !model.timelineEvaluations.isEmpty {
        Section {
          NavigationLink {
            EventCreationAllCandidatesView(model: model)
          } label: {
            LabeledContent(
              "전체 availability timeline",
              value: "\(model.timelineEvaluations.count)개"
            )
          }
        }
      }

      Section {
        Button("조건 수정", action: onModify)
          .frame(maxWidth: .infinity)
          .buttonStyle(.borderedProminent)
          .accessibilityIdentifier(model.accessibilityID("modify"))
      }
    }
    .navigationTitle("가능한 시간")
    .navigationBarTitleDisplayMode(.inline)
    .accessibilityIdentifier(model.accessibilityID("no-candidates"))
    .onAppear { model.recommendationScreenDidAppear() }
    .onDisappear { model.recommendationScreenDidDisappear() }
  }

  private var reasonTexts: [String] {
    reasons.map(EventCreationCopy.text(for:)).sorted()
  }

  private func completeWithBaseline() {
    if let event = model.keepBaseline() {
      onCompleted(event)
    }
  }
}

private enum EventCreationCopy {
  static func title(for preset: EventSearchHorizonPreset) -> String {
    switch preset {
    case .todayIncludedThreeDays:
      "오늘 포함 3일"
    case .todayIncludedOneWeek:
      "오늘 포함 1주"
    case .todayIncludedTwoWeeks:
      "오늘 포함 2주"
    case .custom:
      "직접 선택"
    }
  }

  static func title(for status: EventAvailabilityOverrideStatus) -> String {
    switch status {
    case .automatic:
      "자동"
    case .available:
      "가능"
    case .unavailable:
      "불가능"
    }
  }

  static func title(for preset: EventAvoidancePreset) -> String {
    switch preset {
    case .lunch:
      "점심 (12:00–13:30)"
    case .dinner:
      "저녁 (18:00–19:30)"
    case .weekdayMorningCommute:
      "평일 출근 (08:00–09:30)"
    case .weekdayEveningCommute:
      "평일 퇴근 (17:30–19:30)"
    }
  }

  static func title(for ordering: EventTimeOrdering) -> String {
    switch ordering {
    case .standard:
      "기본"
    case .earlier:
      "하루 중 이른 시간 우선"
    case .later:
      "하루 중 늦은 시간 우선"
    }
  }

  static func text(for fact: RecommendationFact) -> String {
    switch fact {
    case .availableParticipants(let count, let total):
      "총 \(total)명 중 \(count)명 참석 가능"
    case .allRequiredParticipantsAvailable:
      "필수 참석자 모두 가능"
    case .avoidedWindowOverlapMinutes(let minutes):
      minutes == 0
        ? "피하고 싶은 시간과 겹치지 않아요"
        : "피하고 싶은 시간과 \(minutes)분 겹쳐요"
    case .earlierAmongEquivalentCandidates:
      "비슷한 조건 중 더 이른 시간이에요"
    case .laterAmongEquivalentCandidates:
      "비슷한 조건 중 더 늦은 시간이에요"
    @unknown default:
      "추천 조건을 만족해요"
    }
  }

  static func text(for reason: NoCandidateReason) -> String {
    switch reason {
    case .noCandidateRanges:
      "가능한 날짜와 시간 범위를 추가해 주세요."
    case .candidateRangeTooShort:
      "선택한 시간 범위가 모임 길이보다 짧아요."
    case .searchHorizonTooShort:
      "검색 종료 시각 전에는 모임 길이만큼 남은 시간이 없어요."
    case .requiredParticipantUnavailable:
      "필수 참석자가 모두 가능한 시간이 없어요."
    @unknown default:
      "입력한 조건에서 가능한 시간이 없어요."
    }
  }

  static func message(
    for failure: EventCreationFailure,
    isRescheduling: Bool = false
  ) -> String {
    switch failure {
    case .input(let error):
      inputMessage(error)
    case .schedulingScope(let error):
      schedulingScopeMessage(error)
    case .scheduling(let error):
      schedulingMessage(error)
    case .availabilityUnavailable:
      "참가자 일정을 불러오지 못했어요. 다시 시도해 주세요."
    case .creationUnavailable:
      isRescheduling
        ? "시간을 변경하지 못했어요. 다시 시도해 주세요."
        : "모임을 저장하지 못했어요. 다시 시도해 주세요."
    }
  }

  static func identifier(for candidate: RankedCandidate) -> String {
    let start = Int(candidate.candidate.interval.start.timeIntervalSince1970)
    let end = Int(candidate.candidate.interval.end.timeIntervalSince1970)
    return "\(start).\(end)"
  }

  private static func inputMessage(
    _ error: EventCreationInputError
  ) -> String {
    switch error {
    case .emptyTitle:
      "모임 이름을 입력해 주세요."
    case .unknownGroup:
      "만들 그룹을 선택해 주세요."
    case .creatorNotInGroup:
      "현재 사용자가 속한 그룹을 선택해 주세요."
    case .noParticipants:
      "참가자를 한 명 이상 선택해 주세요."
    case .duplicateParticipant:
      "중복된 참가자가 있어요."
    case .participantNotInGroup:
      "그룹에 속하지 않은 참가자가 있어요."
    case .creatorNotSelected, .creatorNotRequired:
      "주최자는 필수 참석자여야 해요."
    case .requiredParticipantNotSelected:
      "필수 참석자를 참가자에 포함해 주세요."
    case .invalidCapacity:
      "정원은 1명 이상이어야 해요."
    case .invalidMinimumParticipants:
      "최소 인원은 1명 이상이어야 해요."
    case .minimumParticipantsExceedsSelectedCount:
      "최소 인원은 선택한 참가자 수보다 많을 수 없어요."
    case .minimumParticipantsExceedsCapacity:
      "최소 인원은 정원보다 많을 수 없어요."
    case .invalidCandidateRange:
      "종료 시간은 시작 시간보다 늦어야 해요."
    case .candidateRangeCrossesSeoulDate, .selectedCandidateCrossesSeoulDate:
      "가능한 시간은 하나의 날짜 안에 있어야 해요."
    }
  }

  private static func schedulingMessage(
    _ error: SchedulingInputError
  ) -> String {
    switch error {
    case .invalidDuration:
      "모임 길이는 30분 단위로 선택해 주세요."
    case .unalignedCandidateRange:
      "가능한 시간의 경계를 30분 단위로 맞춰 주세요."
    default:
      "입력한 날짜, 시간과 참가자 조건을 확인해 주세요."
    }
  }

  private static func schedulingScopeMessage(
    _ error: EventSchedulingScopeError
  ) -> String {
    switch error {
    case .searchStartDayExpired:
      "날짜가 바뀌었어요. 오늘 기준으로 검색 범위를 다시 적용해 주세요."
    case .searchHorizonExceedsMaximumDays:
      "검색 범위는 오늘 포함 최대 14일까지 선택할 수 있어요."
    case .unalignedRangeOverride, .unalignedAvailabilityOverrideCell:
      "시간 범위를 30분 경계에 맞춰 주세요."
    case .rangeOverrideCrossesSeoulDate:
      "날짜별 시간 범위는 같은 날짜 안에 있어야 해요."
    default:
      "검색 날짜와 시간 범위를 확인해 주세요."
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

private struct EventSummaryRow: View {
  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID

  var body: some View {
    VStack(alignment: .leading, spacing: 7) {
      Text(event.title)
        .font(.headline)
        .foregroundStyle(.primary)
      if event.lifecycle == .cancelled {
        Label("취소된 모임", systemImage: "calendar.badge.exclamationmark")
          .foregroundStyle(.red)
      }
      Label(
        MoyeobaDateText.interval(start: event.start, end: event.end),
        systemImage: "clock"
      )
      Label(
        EventPresentation.capacityText(for: event),
        systemImage: "person.2"
      )
      Label(
        "내 상태 · \(EventPresentation.attendanceText(for: event, currentUserID: currentUserID))",
        systemImage: EventPresentation.statusSymbolName(
          event.participant(withID: currentUserID)?.status
        )
      )
      if let entry = event.waitlistEntry(for: currentUserID) {
        Label(
          "대기 상태 · \(EventPresentation.waitlistStateText(entry.status))",
          systemImage: EventPresentation.waitlistStateSymbolName(entry.status)
        )
      }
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
