import Foundation
import Observation
import SwiftUI
import UIKit

struct HomeTabSnapshot: Equatable {
  let upcomingEvents: [Event]
  let coordinatingSessions: [GroupDetailSchedulingSession]
}

@MainActor
@Observable
final class HomeTabModel {
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let schedulingSessionRepository: (any SchedulingSessionRepository)?
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private var reloadGeneration = 0
  @ObservationIgnored
  private var settledPhase: SnapshotPhase<HomeTabSnapshot> = .idle

  private(set) var phase: SnapshotPhase<HomeTabSnapshot> = .idle

  init(
    eventRepository: any EventRepository,
    schedulingSessionRepository:
      (any SchedulingSessionRepository)? = nil,
    clock: AppClock = .system()
  ) {
    self.eventRepository = eventRepository
    self.schedulingSessionRepository = schedulingSessionRepository
    self.clock = clock
  }

  func reload() async {
    reloadGeneration += 1
    let generation = reloadGeneration
    let requestedAt = clock.now()
    let previousPhase: SnapshotPhase<HomeTabSnapshot>
    if case .loading = phase {
      previousPhase = settledPhase
    } else {
      previousPhase = phase
    }
    phase = .loading

    do {
      let eventSnapshot = try await eventRepository.snapshot()
      let sessionSnapshot =
        try await schedulingSessionRepository?.snapshot()
        ?? SchedulingSessionSnapshot(sessions: [])
      guard generation == reloadGeneration else { return }
      guard !Task.isCancelled else {
        phase = previousPhase
        return
      }

      let allEvents = EventBrowsingOrdering.sorted(eventSnapshot.events)
      let eventsByID = Dictionary(
        uniqueKeysWithValues: allEvents.map { ($0.id, $0) }
      )
      let upcomingEvents = allEvents.filter {
        $0.lifecycle == .active && $0.start >= requestedAt
      }
      let coordinatingSessions = sessionSnapshot.coordinatingSessions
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
        .sorted(by: sessionsAreInIncreasingOrder)

      let loadedPhase = SnapshotPhase.loaded(
        HomeTabSnapshot(
          upcomingEvents: upcomingEvents,
          coordinatingSessions: coordinatingSessions
        )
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

  private func sessionsAreInIncreasingOrder(
    _ lhs: GroupDetailSchedulingSession,
    _ rhs: GroupDetailSchedulingSession
  ) -> Bool {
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
}

@MainActor
struct HomeTabRoot: View {
  private let environment: AppEnvironment
  private let isSelected: Bool
  @State private var model: HomeTabModel
  @State private var schedulingPresentation: HomeSchedulingPresentation?
  @Environment(\.scenePhase) private var scenePhase

  init(environment: AppEnvironment, isSelected: Bool) {
    self.environment = environment
    self.isSelected = isSelected
    _model = State(
      initialValue: HomeTabModel(
        eventRepository: environment.eventRepository,
        schedulingSessionRepository:
          environment.schedulingSessionRepository,
        clock: environment.clock
      )
    )
    _schedulingPresentation = State(initialValue: nil)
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
      guard isSelected, !environment.catalog.groups.isEmpty else { return }
      await model.reload()
    }
    .onChange(of: scenePhase) { _, newPhase in
      guard newPhase == .active, isSelected,
        !environment.catalog.groups.isEmpty
      else {
        return
      }
      Task { await model.reload() }
    }
    .sheet(
      item: $schedulingPresentation,
      onDismiss: { Task { await model.reload() } },
      content: { presentation in
        EventCreationFlowView(
          model: presentation.model,
          catalog: environment.catalog,
          onCancel: { schedulingPresentation = nil },
          onCreated: { _ in
            schedulingPresentation = nil
          }
        )
      }
    )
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
        isSelected: isSelected,
        onSnapshotChanged: {
          Task { @MainActor [model] in await model.reload() }
        }
      )
    }
  }

  @ViewBuilder
  private var content: some View {
    if environment.catalog.groups.isEmpty {
      noGroupsContent
    } else {
      switch model.phase {
      case .idle, .loading:
        SnapshotLoadingView()
      case .failed:
        EventSnapshotFailureView(
          description: "홈 정보를 다시 불러와 주세요.",
          accessibilityIdentifier: "home.error"
        ) {
          Task { @MainActor [model] in await model.reload() }
        }
      case .loaded(let snapshot):
        loadedContent(snapshot)
      }
    }
  }

  private var noGroupsContent: some View {
    ContentUnavailableView(
      "아직 소속된 그룹이 없어요",
      systemImage: "person.3.sequence",
      description: Text("그룹에 가입하면 활동과 일정 조율을 여기에서 확인할 수 있어요.")
    )
    .accessibilityIdentifier("home.no-groups")
  }

  private func loadedContent(_ snapshot: HomeTabSnapshot) -> some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 24) {
        VStack(alignment: .leading, spacing: 6) {
          Text("\(environment.catalog.currentUser.displayName)님, 안녕하세요")
            .font(.title2.bold())
          Text("그룹 활동과 진행 중인 일정 조율을 확인해 보세요.")
            .foregroundStyle(.secondary)
        }

        HomeGroupStrip(groups: environment.catalog.groups)

        homeSection(title: "예정된 활동") {
          if snapshot.upcomingEvents.isEmpty {
            emptySectionText("예정된 활동이 없어요.")
              .accessibilityIdentifier("home.upcoming.empty")
          } else {
            ForEach(snapshot.upcomingEvents) { event in
              eventLink(event)
            }
          }
        }
        homeSection(title: "일정 조율 중") {
          if snapshot.coordinatingSessions.isEmpty {
            emptySectionText("진행 중인 일정 조율이 없어요.")
              .accessibilityIdentifier("home.sessions.empty")
          } else {
            ForEach(snapshot.coordinatingSessions) { item in
              schedulingSessionButton(item, events: snapshot.upcomingEvents)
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

  private func homeSection<Content: View>(
    title: String,
    @ViewBuilder content: () -> Content
  ) -> some View {
    VStack(alignment: .leading, spacing: 12) {
      Text(title)
        .font(.title3.bold())
        .accessibilityAddTraits(.isHeader)
      content()
    }
  }

  private func emptySectionText(_ text: String) -> some View {
    Text(text)
      .foregroundStyle(.secondary)
      .frame(maxWidth: .infinity, alignment: .leading)
      .padding(16)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 16)
      )
  }

  private func eventLink(_ event: Event) -> some View {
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
    .accessibilityHint("활동 상세를 엽니다.")
    .accessibilityIdentifier(
      "home.event.\(event.id.uuidString.lowercased())"
    )
  }

  private func schedulingSessionButton(
    _ item: GroupDetailSchedulingSession,
    events: [Event]
  ) -> some View {
    let session = item.session
    let isOwner = session.creatorID == environment.catalog.currentUser.id
    let isExpired = item.state == .deadlineExpired
    let isTargetUnavailable = item.state == .rescheduleTargetUnavailable
    return Button {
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

        VStack(alignment: .leading, spacing: 5) {
          Text(session.title)
            .font(.body.weight(.semibold))
            .foregroundStyle(.primary)
          Text(groupName(for: session.groupID))
            .font(.subheadline)
            .foregroundStyle(.secondary)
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
            Text("대상 활동 종료 · 그룹에서 세션 취소 필요")
              .font(.footnote.weight(.semibold))
              .foregroundStyle(.orange)
          }
        }

        Spacer()
        Image(systemName: "chevron.right")
          .accessibilityHidden(true)
          .foregroundStyle(.tertiary)
      }
      .padding(16)
      .frame(maxWidth: .infinity, alignment: .leading)
      .background(
        Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 16)
      )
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
      "home.session.\(session.id.uuidString.lowercased())"
    )
  }

  private func groupName(for groupID: UUID) -> String {
    environment.catalog.groups.first(where: { $0.id == groupID })?.name
      ?? "알 수 없는 그룹"
  }

  private func accessibilityValue(
    for item: GroupDetailSchedulingSession
  ) -> String {
    let group = "그룹 \(groupName(for: item.session.groupID))"
    let deadline =
      "기한 \(MoyeobaDateText.dateAndTime(item.session.schedulingScope.latestCandidateEnd))"
    switch item.state {
    case .active:
      return "\(group), \(deadline)"
    case .deadlineExpired:
      return "\(group), \(deadline), 기한 만료, 기한 재설정 또는 취소 필요"
    case .rescheduleTargetUnavailable:
      return "\(group), \(deadline), 대상 활동 종료, 그룹에서 세션 취소 필요"
    }
  }

  private func accessibilityHint(
    isOwner: Bool,
    isTargetUnavailable: Bool
  ) -> String {
    if isTargetUnavailable {
      return "대상 활동이 종료되어 그룹 화면에서 세션을 취소해야 합니다."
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
    else {
      return
    }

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
    schedulingPresentation = HomeSchedulingPresentation(model: creationModel)
  }
}

private struct HomeGroupStrip: View {
  let groups: [Group]
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("내 그룹")
        .font(.title3.bold())
        .accessibilityAddTraits(.isHeader)

      if dynamicTypeSize.isAccessibilitySize {
        VStack(spacing: 10) {
          ForEach(groups) { group in
            groupLink(group, expandsHorizontally: true)
          }
        }
      } else {
        ScrollView(.horizontal) {
          HStack(spacing: 10) {
            ForEach(groups) { group in
              groupLink(group, expandsHorizontally: false)
            }
          }
        }
        .scrollIndicators(.hidden)
      }
    }
  }

  private func groupLink(
    _ group: Group,
    expandsHorizontally: Bool
  ) -> some View {
    NavigationLink(value: EventBrowsingRoute.group(group.id)) {
      HStack(spacing: 8) {
        if expandsHorizontally {
          VStack(alignment: .leading, spacing: 4) {
            Text(group.name)
              .font(.headline)
            Text("활동·일정·구성원 보기")
              .font(.subheadline)
              .foregroundStyle(.secondary)
          }
          .fixedSize(horizontal: false, vertical: true)
        } else {
          Label(group.name, systemImage: "person.3")
            .fixedSize(horizontal: false, vertical: true)
        }
        Spacer(minLength: 8)
        Image(systemName: "chevron.right")
          .font(.caption.bold())
          .foregroundStyle(.tertiary)
          .accessibilityHidden(true)
      }
      .padding(.horizontal, 14)
      .padding(.vertical, 10)
      .frame(
        maxWidth: expandsHorizontally ? .infinity : nil,
        alignment: .leading
      )
      .background(
        Color(uiColor: .secondarySystemGroupedBackground),
        in: RoundedRectangle(cornerRadius: 16)
      )
      .contentShape(RoundedRectangle(cornerRadius: 16))
    }
    .buttonStyle(.plain)
    .accessibilityLabel("\(group.name) 그룹")
    .accessibilityHint("그룹의 활동, 조율 중 일정과 구성원을 엽니다.")
    .accessibilityIdentifier(
      "home.group.\(group.id.uuidString.lowercased())"
    )
  }
}

@MainActor
private struct HomeSchedulingPresentation: Identifiable {
  let id = UUID()
  let model: EventCreationModel
}
