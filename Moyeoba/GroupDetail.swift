import Foundation
import Observation
import SwiftUI

enum GroupDetailSchedulingSessionState: Equatable {
  case active
  case deadlineExpired
  case rescheduleTargetUnavailable
}

struct GroupDetailSchedulingSession: Equatable, Identifiable {
  let session: SchedulingSession
  let state: GroupDetailSchedulingSessionState

  var id: UUID { session.id }
}

struct GroupDetailSnapshot: Equatable {
  let events: [Event]
  let coordinatingSessions: [GroupDetailSchedulingSession]
}

@MainActor
@Observable
final class GroupDetailModel {
  private let groupID: UUID
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let schedulingSessionRepository: any SchedulingSessionRepository
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0

  private(set) var phase: SnapshotPhase<GroupDetailSnapshot> = .idle

  init(
    groupID: UUID,
    eventRepository: any EventRepository,
    schedulingSessionRepository: any SchedulingSessionRepository,
    clock: AppClock = .system()
  ) {
    self.groupID = groupID
    self.eventRepository = eventRepository
    self.schedulingSessionRepository = schedulingSessionRepository
    self.clock = clock
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let requestedAt = clock.now()
    phase = .loading
    do {
      let eventSnapshot = try await eventRepository.snapshot()
      let sessionSnapshot = try await schedulingSessionRepository.snapshot()
      guard generation == reloadGeneration, !Task.isCancelled else { return }
      let events = sortedEvents(
        eventSnapshot.events.filter { $0.groupID == groupID },
        at: requestedAt
      )
      let eventsByID = Dictionary(uniqueKeysWithValues: events.map { ($0.id, $0) })
      let sessions = sessionSnapshot.coordinatingSessions
        .filter { $0.groupID == groupID }
        .map { session in
          GroupDetailSchedulingSession(
            session: session,
            state: schedulingSessionState(
              session,
              eventsByID: eventsByID,
              at: requestedAt
            )
          )
        }
        .sorted { lhs, rhs in
          if lhs.state.sortPriority != rhs.state.sortPriority {
            return lhs.state.sortPriority < rhs.state.sortPriority
          }
          if lhs.session.schedulingScope.latestCandidateEnd
            != rhs.session.schedulingScope.latestCandidateEnd
          {
            return lhs.session.schedulingScope.latestCandidateEnd
              < rhs.session.schedulingScope.latestCandidateEnd
          }
          return lhs.id.uuidString < rhs.id.uuidString
        }
      phase = .loaded(
        GroupDetailSnapshot(
          events: events,
          coordinatingSessions: sessions
        )
      )
    } catch is CancellationError {
      guard generation == reloadGeneration else { return }
      phase = .idle
    } catch {
      guard generation == reloadGeneration else { return }
      phase = .failed
    }
  }

  func cancel(
    sessionID: UUID,
    actingUserID: UUID
  ) async -> Bool {
    do {
      _ = try await schedulingSessionRepository.cancel(
        sessionID: sessionID,
        actingUserID: actingUserID
      )
      await reload()
      return true
    } catch {
      return false
    }
  }

  private func sortedEvents(_ events: [Event], at now: Date) -> [Event] {
    events.sorted { lhs, rhs in
      let lhsIsUpcoming = lhs.lifecycle == .active && lhs.start >= now
      let rhsIsUpcoming = rhs.lifecycle == .active && rhs.start >= now
      if lhsIsUpcoming != rhsIsUpcoming { return lhsIsUpcoming }
      if lhs.start != rhs.start {
        return lhsIsUpcoming ? lhs.start < rhs.start : lhs.start > rhs.start
      }
      if lhs.end != rhs.end {
        return lhsIsUpcoming ? lhs.end < rhs.end : lhs.end > rhs.end
      }
      return lhs.id.uuidString < rhs.id.uuidString
    }
  }

  private func schedulingSessionState(
    _ session: SchedulingSession,
    eventsByID: [UUID: Event],
    at now: Date
  ) -> GroupDetailSchedulingSessionState {
    if let eventID = session.rescheduleOf {
      guard let event = eventsByID[eventID],
        event.lifecycle == .active,
        event.start >= now
      else {
        return .rescheduleTargetUnavailable
      }
    }
    return session.freshness(at: now) == .expired
      ? .deadlineExpired : .active
  }
}

extension GroupDetailSchedulingSessionState {
  var sortPriority: Int {
    switch self {
    case .active: 0
    case .deadlineExpired: 1
    case .rescheduleTargetUnavailable: 2
    }
  }
}

@MainActor
struct GroupTabRoot: View {
  let environment: AppEnvironment
  let isSelected: Bool
  @State private var selectedGroupID: UUID?
  @State private var reloadID = 0

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _selectedGroupID = State(initialValue: environment.catalog.groups.first?.id)
  }

  var body: some View {
    NavigationStack {
      VStack(spacing: 0) {
        if let selectedGroupID {
          Picker("현재 그룹", selection: $selectedGroupID) {
            ForEach(environment.catalog.groups) { group in
              Text(group.name).tag(Optional(group.id))
            }
          }
          .pickerStyle(.menu)
          .frame(maxWidth: .infinity, alignment: .leading)
          .padding(.horizontal)
          .padding(.vertical, 8)
          .accessibilityIdentifier("group.selector")

          GroupDetailRoot(
            environment: environment,
            groupID: selectedGroupID,
            isSelected: isSelected
          )
          .id("\(selectedGroupID)-\(reloadID)")
        } else {
          ContentUnavailableView(
            "아직 소속된 그룹이 없어요", systemImage: "person.3",
            description: Text("가입한 그룹의 활동과 일정을 여기에서 확인할 수 있어요.")
          )
          .accessibilityIdentifier("group.empty")
          .navigationTitle("그룹")
        }
      }
      .navigationDestination(for: EventBrowsingRoute.self) { route in
        if case .detail(let eventID) = route {
          EventDetailRoot(
            environment: environment, eventID: eventID, isSelected: isSelected,
            onEventChanged: { reloadID += 1 }
          )
        }
      }
    }
  }
}

@MainActor
struct GroupDetailRoot: View {
  private let environment: AppEnvironment
  private let group: Group?
  private let isSelected: Bool
  private let onSnapshotChanged: @MainActor () -> Void
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize
  @State private var model: GroupDetailModel?
  @State private var schedulingPresentation: GroupSchedulingPresentation?
  @State private var activityCreationPresentation: GroupActivityCreationPresentation?
  @State private var cancellationFailure = false

  init(
    environment: AppEnvironment,
    groupID: UUID,
    isSelected: Bool,
    onSnapshotChanged: @escaping @MainActor () -> Void = {}
  ) {
    self.environment = environment
    group = environment.catalog.groups.first(where: { $0.id == groupID })
    self.isSelected = isSelected
    self.onSnapshotChanged = onSnapshotChanged
    if let repository = environment.schedulingSessionRepository {
      _model = State(
        initialValue: GroupDetailModel(
          groupID: groupID,
          eventRepository: environment.eventRepository,
          schedulingSessionRepository: repository,
          clock: environment.clock
        )
      )
    } else {
      _model = State(initialValue: nil)
    }
    _schedulingPresentation = State(initialValue: nil)
    _activityCreationPresentation = State(initialValue: nil)
  }

  var body: some View {
    content
      .navigationTitle(group?.name ?? "그룹")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .primaryAction) {
          Menu {
            Button {
              presentActivityCreation()
            } label: {
              Label("활동 만들기", systemImage: "calendar.badge.plus")
            }
            .accessibilityIdentifier("group.detail.add.activity")

            Button {
              presentSchedulingCreation()
            } label: {
              Label("일정 만들기", systemImage: "calendar.badge.clock")
            }
            .accessibilityIdentifier("group.detail.add.scheduling")
          } label: {
            Label("만들기", systemImage: "plus")
          }
          .disabled(
            group == nil
              || schedulingPresentation != nil
              || activityCreationPresentation != nil
          )
          .accessibilityIdentifier("group.detail.add")
        }
      }
      .task(id: isSelected) {
        guard isSelected else { return }
        await model?.reload()
      }
      .sheet(
        item: $schedulingPresentation,
        onDismiss: { Task { await model?.reload() } },
        content: { presentation in
          EventCreationFlowView(
            model: presentation.model,
            catalog: environment.catalog,
            onCancel: { schedulingPresentation = nil },
            onCreated: { _ in
              schedulingPresentation = nil
              onSnapshotChanged()
            }
          )
        }
      )
      .sheet(item: $activityCreationPresentation) { presentation in
        ActivityCreationView(
          model: presentation.model,
          catalog: environment.catalog,
          onCancel: { activityCreationPresentation = nil },
          onCreated: { _ in
            activityCreationPresentation = nil
            onSnapshotChanged()
            Task { await model?.reload() }
          }
        )
      }
      .alert("세션을 취소하지 못했어요", isPresented: $cancellationFailure) {
        Button("확인", role: .cancel) {}
      } message: {
        Text("잠시 후 다시 시도해 주세요.")
      }
  }

  @ViewBuilder
  private var content: some View {
    if let group, let model {
      switch model.phase {
      case .idle, .loading:
        SnapshotLoadingView()
      case .failed:
        EventSnapshotFailureView(
          description: "그룹 정보를 다시 불러와 주세요.",
          accessibilityIdentifier: "group.detail.error"
        ) {
          Task { await model.reload() }
        }
      case .loaded(let snapshot):
        loadedContent(group: group, snapshot: snapshot)
      }
    } else {
      ContentUnavailableView(
        "그룹을 찾을 수 없어요",
        systemImage: "person.3.sequence",
        description: Text("홈에서 그룹을 다시 선택해 주세요.")
      )
      .accessibilityIdentifier("group.detail.missing")
    }
  }

  private func loadedContent(
    group: Group,
    snapshot: GroupDetailSnapshot
  ) -> some View {
    List {
      Section {
        if snapshot.events.isEmpty {
          Text("아직 확정된 활동이 없어요.")
            .font(.body)
            .foregroundStyle(.secondary)
        } else {
          ForEach(snapshot.events) { event in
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
            .accessibilityHint("활동 상세를 엽니다.")
            .accessibilityIdentifier(
              "group.detail.event.\(event.id.uuidString.lowercased())"
            )
          }
        }
      } header: {
        Text("활동")
          .font(.headline)
      }

      Section {
        if snapshot.coordinatingSessions.isEmpty {
          Text("진행 중인 일정 조율이 없어요.")
            .font(.body)
            .foregroundStyle(.secondary)
        } else {
          ForEach(snapshot.coordinatingSessions) { item in
            schedulingSessionRow(item, events: snapshot.events)
          }
        }
      } header: {
        Text("일정 조율 중")
          .font(.headline)
      }

      Section {
        ForEach(group.members, id: \.userID) { member in
          memberRowLayout {
            Text(
              environment.catalog.user(withID: member.userID)?.displayName
                ?? "알 수 없음"
            )
            .font(.body)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(member.role == .organizer ? "운영진" : "구성원")
              .font(.body)
              .foregroundStyle(.secondary)
              .fixedSize(horizontal: false, vertical: true)
          }
          .accessibilityElement(children: .combine)
          .accessibilityIdentifier(
            "group.detail.member.\(member.userID.uuidString.lowercased())"
          )
        }
      } header: {
        Text("구성원")
          .font(.headline)
      }
    }
    .accessibilityIdentifier("group.detail.content")
  }

  private var memberRowLayout: AnyLayout {
    if dynamicTypeSize.isAccessibilitySize {
      AnyLayout(VStackLayout(alignment: .leading, spacing: 4))
    } else {
      AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: 8))
    }
  }

  private func schedulingSessionRow(
    _ item: GroupDetailSchedulingSession,
    events: [Event]
  ) -> some View {
    let session = item.session
    let isOwner = session.creatorID == environment.catalog.currentUser.id
    let isExpired = item.state == .deadlineExpired
    let isTargetUnavailable = item.state == .rescheduleTargetUnavailable
    return VStack(alignment: .leading, spacing: 8) {
      Button {
        present(item: item, events: events)
      } label: {
        HStack(alignment: .top, spacing: 12) {
          Image(
            systemName: isExpired || isTargetUnavailable
              ? "clock.badge.exclamationmark" : "clock"
          )
          .accessibilityHidden(true)
          .foregroundStyle(
            isExpired || isTargetUnavailable ? Color.orange : Color.accentColor
          )
          VStack(alignment: .leading, spacing: 4) {
            Text("[일정 조율 중] \(session.title)")
              .font(.body.weight(.semibold))
              .foregroundStyle(.primary)
            Text(
              "기한 \(MoyeobaDateText.dateAndTime(session.schedulingScope.latestCandidateEnd))"
            )
            .font(.footnote)
            .foregroundStyle(.secondary)
            if isExpired {
              Text("기한 만료 · 기한 재설정 또는 취소 필요")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
            } else if isTargetUnavailable {
              Text("대상 활동 종료 · 세션 취소 필요")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.orange)
            }
          }
          Spacer()
          Image(systemName: "chevron.right")
            .accessibilityHidden(true)
            .foregroundStyle(.tertiary)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .disabled(!isOwner || isTargetUnavailable)
      .accessibilityElement(children: .ignore)
      .accessibilityLabel("[일정 조율 중] \(session.title)")
      .accessibilityValue(accessibilityValue(for: item))
      .accessibilityHint(
        accessibilityHint(
          isOwner: isOwner,
          isTargetUnavailable: isTargetUnavailable
        )
      )
      .accessibilityIdentifier(
        "group.detail.session.\(session.id.uuidString.lowercased())"
      )

      if isOwner {
        Button("세션 취소", role: .destructive) {
          Task {
            let cancelled =
              await model?.cancel(
                sessionID: session.id,
                actingUserID: environment.catalog.currentUser.id
              ) ?? false
            cancellationFailure = !cancelled
            if cancelled {
              onSnapshotChanged()
            }
          }
        }
        .buttonStyle(.borderless)
        .font(.footnote)
        .accessibilityIdentifier(
          "group.detail.session.cancel.\(session.id.uuidString.lowercased())"
        )
      }
    }
  }

  private func accessibilityValue(
    for item: GroupDetailSchedulingSession
  ) -> String {
    let deadline =
      "기한 \(MoyeobaDateText.dateAndTime(item.session.schedulingScope.latestCandidateEnd))"
    switch item.state {
    case .active:
      return deadline
    case .deadlineExpired:
      return "\(deadline), 기한 만료, 기한 재설정 또는 취소 필요"
    case .rescheduleTargetUnavailable:
      return "\(deadline), 대상 활동 종료, 세션 취소 필요"
    }
  }

  private func accessibilityHint(
    isOwner: Bool,
    isTargetUnavailable: Bool
  ) -> String {
    if isTargetUnavailable {
      return "대상 활동이 종료되어 세션을 재개할 수 없습니다."
    }
    return isOwner
      ? "일정 조율을 재개합니다."
      : "세션 소유자만 일정 조율을 재개할 수 있습니다."
  }

  private func present(
    item: GroupDetailSchedulingSession,
    events: [Event]
  ) {
    let session = item.session
    guard let repository = environment.schedulingSessionRepository,
      session.creatorID == environment.catalog.currentUser.id,
      item.state != .rescheduleTargetUnavailable
    else { return }
    let operation: EventSchedulingOperation
    if let eventID = session.rescheduleOf {
      guard let event = events.first(where: { $0.id == eventID }) else {
        return
      }
      operation = .reschedule(event)
    } else {
      operation = .create
    }
    let creationModel = EventCreationModel(
      draft: EventCreationModel.resumedDraft(for: session),
      operation: operation,
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      schedulingSessionRepository: repository,
      schedulingSessionID: session.id,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    schedulingPresentation = GroupSchedulingPresentation(model: creationModel)
  }

  private func presentSchedulingCreation() {
    guard let group,
      schedulingPresentation == nil,
      activityCreationPresentation == nil
    else {
      return
    }
    var draft = EventCreationModel.defaultDraft(
      catalog: environment.catalog,
      clock: environment.clock
    )
    draft.groupID = group.id
    draft.participantIDs = group.memberIDs
    let creationModel = EventCreationModel(
      draft: draft,
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      schedulingSessionRepository:
        environment.schedulingSessionRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    schedulingPresentation = GroupSchedulingPresentation(model: creationModel)
  }

  private func presentActivityCreation() {
    guard let group,
      schedulingPresentation == nil,
      activityCreationPresentation == nil
    else {
      return
    }
    var draft = ActivityCreationModel.defaultDraft(
      catalog: environment.catalog,
      clock: environment.clock
    )
    draft.groupID = group.id
    let creationModel = ActivityCreationModel(
      draft: draft,
      catalog: environment.catalog,
      eventRepository: environment.eventRepository,
      clock: environment.clock
    )
    activityCreationPresentation = GroupActivityCreationPresentation(
      model: creationModel
    )
  }

}

@MainActor
private struct GroupSchedulingPresentation: Identifiable {
  let id = UUID()
  let model: EventCreationModel
}

@MainActor
private struct GroupActivityCreationPresentation: Identifiable {
  let id = UUID()
  let model: ActivityCreationModel
}
