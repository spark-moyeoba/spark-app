import Foundation
import Observation
import SchedulingEngine

@MainActor
@Observable
final class LiveWorkspace {
  private(set) var profile: PrivateAccountProfile
  let api: any LiveAPI
  let schedules: DeviceScheduleRepository?
  let scheduleStorageError: String?
  let clock: AppClock
  let calendarSync: AppleCalendarSync?
  private(set) var personalSchedules: [ScheduleBlock] = []
  private(set) var joinRequests: [JoinRequestsDTO.Request] = []
  private(set) var seenRevisions: [String: Int64] = [:]
  @ObservationIgnored private var loadedRevisions: [UUID: Int64] = [:]
  @ObservationIgnored private let preferences: UserDefaults
  private var readKey: String { "moyeoba.groups.seen." + profile.member.id.uuidString }
  var unreadGroupCount: Int { groups.filter { hasUnreadChanges($0) }.count }

  private(set) var groups: [LiveGroup] = []
  private(set) var events: [UUID: [LiveEvent]] = [:]
  private(set) var sessions: [UUID: [LiveSession]] = [:]
  private(set) var loading = false
  var errorMessage: String?
  @ObservationIgnored private var active = true
  @ObservationIgnored private var groupsLoaded = false
  @ObservationIgnored private var groupsRequest = 0
  @ObservationIgnored private var groupRequests: [UUID: Int] = [:]
  @ObservationIgnored private let authenticationFailed: () async -> Void

  init(profile: PrivateAccountProfile, api: any LiveAPI, schedules: DeviceScheduleRepository?, scheduleStorageError: String? = nil,
       clock: AppClock = .system(), preferences: UserDefaults = .standard, authenticationFailed: @escaping () async -> Void) {
    self.profile = profile; self.api = api; self.schedules = schedules; self.scheduleStorageError = scheduleStorageError
    self.clock = clock; self.authenticationFailed = authenticationFailed
    self.preferences = preferences
    self.calendarSync = schedules.map { AppleCalendarSync(repository: $0, clock: clock) }
    self.seenRevisions = (preferences.dictionary(forKey: "moyeoba.groups.seen." + profile.member.id.uuidString) ?? [:]).compactMapValues { ($0 as? NSNumber)?.int64Value }
  }

  func deactivate() {
    active = false; groupsRequest += 1
    calendarSync?.deactivate(); schedules?.deactivate(); groups = []; events = [:]; sessions = [:]; personalSchedules = []; joinRequests = []
  }

  func refresh() async {
    guard active else { return }
    groupsRequest += 1; let request = groupsRequest
    loading = true
    do {
      let response: GroupsDTO = try await api.request("list_groups")
      guard active, request == groupsRequest else { return }
      let updated = try response.groups.map { try $0.domain(actor: profile.member.id) }
      guard Set(updated.map(\.id)).count == updated.count else { throw LiveError.invalidResponse }
      groups = updated; groupsLoaded = true
      let ids = Set(updated.map(\.id))
      events = events.filter { ids.contains($0.key) }; sessions = sessions.filter { ids.contains($0.key) }
      errorMessage = nil; loading = false
      let requests: JoinRequestsDTO = try await api.request("my_join_requests")
      guard active, request == groupsRequest else { return }
      joinRequests = requests.requests
      await refreshPersonalSchedules()
      for group in updated {
        guard active, request == groupsRequest else { return }
        await refreshGroup(group.id)
      }
    } catch {
      guard active, request == groupsRequest else { return }
      loading = false; await failed(error)
    }
  }

  func refreshGroup(_ id: UUID) async {
    guard active else { return }
    groupRequests[id, default: 0] += 1
    let request = groupRequests[id]
    do {
      let response: GroupEventsDTO = try await api.request("group_events", ["group_id": .uuid(id)])
      guard active, groupRequests[id] == request else { return }
      let group = try response.group.domain(actor: profile.member.id)
      guard group.id == id else { throw LiveError.invalidResponse }
      let activities = try response.events.map { try $0.domain(groupID: id) }
      guard Set(activities.map(\.id)).count == activities.count else { throw LiveError.invalidResponse }
      if let index = groups.firstIndex(where: { $0.id == id }), groups[index].revision <= group.revision {
        groups[index] = group; events[id] = activities
      }
      let sessionResponse: SessionsDTO = try await api.request("list_scheduling_sessions", ["group_id": .uuid(id)])
      guard active, groupRequests[id] == request else { return }
      let coordinating = try sessionResponse.sessions.map { try $0.domain(groupID: id) }
      guard Set(coordinating.map(\.id)).count == coordinating.count else { throw LiveError.invalidResponse }
      sessions[id] = coordinating
      loadedRevisions[id] = group.revision
    } catch {
      guard active, groupRequests[id] == request else { return }
      if error as? LiveError == .rejected("42501") { events[id] = nil; sessions[id] = nil; groups.removeAll { $0.id == id } }
      await failed(error)
    }
  }

  func command<T: Decodable & Sendable>(_ name: String, _ input: [String: APIValue], groupID: UUID? = nil, as type: T.Type = T.self) async throws -> T {
    guard active else { throw LiveError.authenticationRequired }
    groupsRequest += 1
    if let groupID { groupRequests[groupID, default: 0] += 1 }
    do {
      let result: T = try await api.request(name, input)
      guard active else { throw LiveError.authenticationRequired }
      errorMessage = nil
      if let groupID { await refreshGroup(groupID) } else { await refresh() }
      return result
    } catch {
      if active { await failed(error) }
      throw error
    }
  }

  func hasUnreadChanges(_ group: LiveGroup) -> Bool {
    group.revision > (seenRevisions[group.id.uuidString] ?? 0)
  }
  func markGroupRead(_ id: UUID) {
    guard active, let revision = loadedRevisions[id] else { return }
    seenRevisions[id.uuidString] = max(revision, seenRevisions[id.uuidString] ?? 0)
    preferences.set(seenRevisions, forKey: readKey)
  }
  func clearPreferences() { preferences.removeObject(forKey: readKey) }
  func refreshPersonalSchedules() async {
    guard active, let schedules else { return }
    if let snapshot = try? await schedules.snapshot(), active { personalSchedules = snapshot.currentUserSchedules }
  }
  func synchronizeCalendar() async {
    guard active else { return }
    await calendarSync?.synchronize(activities: groupsLoaded && groups.allSatisfy({ loadedRevisions[$0.id] != nil }) ? events.values.flatMap { $0 } : nil, accountID: profile.member.id)
    await refreshPersonalSchedules()
  }
  func updateName(_ value: String) async throws {
    guard active else { throw LiveError.authenticationRequired }
    let result: AccountResultDTO = try await api.request("update_display_name", ["display_name": .string(value)])
    guard active, case .ready(let updated) = try result.domain(expectedAccountID: profile.member.id) else { throw LiveError.accountMismatch }
    profile = updated
    await refresh()
  }

  private func failed(_ error: any Error) async {
    errorMessage = LiveError.message(for: error)
    if error as? LiveError == .authenticationRequired { await authenticationFailed() }
  }
}

@MainActor
@Observable
final class LiveSchedulingModel {
  let workspace: LiveWorkspace
  let groupID: UUID
  let sessionID: UUID
  let rescheduleOf: UUID?
  var draft: EventCreationDraft { didSet { if oldValue != draft { invalidate() } } }
  var includesAppleCalendar = false { didSet { if oldValue != includesAppleCalendar { invalidate() } } }
  private(set) var candidates: [RankedCandidate] = []
  private(set) var saving = false
  private(set) var errorMessage: String?
  private(set) var revision: Int64?
  private(set) var missingMembers: [String] = []
  private(set) var calendarFailed = false
  @ObservationIgnored private var requestGeneration = 0
  @ObservationIgnored private var token: String?
  @ObservationIgnored private var operationKey = UUID()
  @ObservationIgnored private var calendarBusyAtCalculation: [BusyInterval] = []
  @ObservationIgnored private let calendarProvider: any AppleCalendarBusyProviding

  init(workspace: LiveWorkspace, group: LiveGroup, resumed: LiveSession? = nil,
       event: LiveEvent? = nil, calendarProvider: any AppleCalendarBusyProviding = SystemAppleCalendarBusyProvider()) {
    self.workspace = workspace; self.groupID = group.id
    sessionID = resumed?.id ?? UUID(); rescheduleOf = resumed?.session.rescheduleOf ?? event?.id
    revision = resumed?.revision; self.calendarProvider = calendarProvider
    if let resumed { draft = EventCreationModel.resumedDraft(for: resumed.session) }
    else {
      draft = EventCreationDraft(title: event?.event.title ?? "", groupID: group.id,
        participantIDs: event?.participants.map(\.id) ?? group.members.map(\.id), attendancePolicy: .everyone,
        schedulingScope: EventSchedulingScopeMaterializer().defaultScope(capturedNow: workspace.clock.now()),
        durationMinutes: event.map { Int($0.event.end.timeIntervalSince($0.event.start) / 60) } ?? 60,
        capacity: nil, avoidancePresets: [], timeOrdering: .standard)
    }
  }

  func invalidate() { requestGeneration += 1; candidates = []; token = nil; missingMembers = []; operationKey = UUID() }

  func calculate() async {
    guard !saving else { return }
    saving = true; defer { saving = false }
    invalidate(); let request = requestGeneration
    errorMessage = nil; calendarFailed = false
    do {
      guard let schedules = workspace.schedules else { throw LiveError.storage }
      await schedules.synchronize()
      guard schedules.canCoordinate else { throw LiveError.rejected("MV019") }
      await workspace.refreshGroup(groupID)
      guard let group = workspace.groups.first(where: { $0.id == groupID }) else { throw LiveError.rejected("42501") }
      let materialization = try EventSchedulingScopeMaterializer().materialize(draft.schedulingScope, evaluationNow: workspace.clock.now())
      let payload: [String: APIValue] = [
        "id": .uuid(sessionID), "group_id": .uuid(groupID), "title": .string(draft.title),
        "reschedule_of": rescheduleOf.map(APIValue.uuid) ?? .null,
        "duration_minutes": .integer(Int64(draft.durationMinutes)), "policy": .string(draft.attendancePolicy.rawValue),
        "participant_ids": .array(draft.participantIDs.sorted { $0.uuidString < $1.uuidString }.map(APIValue.uuid)),
        "scope": ScopeDTO.payload(draft.schedulingScope), "avoidance_presets": .array(draft.avoidancePresets.map(\.rawValue).sorted().map(APIValue.string)),
        "time_ordering": .string(draft.timeOrdering.rawValue), "expected_revision": revision.map(APIValue.integer) ?? .null]
      let saved: SessionDTO = try await workspace.command("save_scheduling_session", payload, groupID: groupID)
      guard request == requestGeneration else { return }
      let live = try saved.domain(groupID: groupID)
      guard live.id == sessionID, live.session.creatorID == workspace.profile.member.id else { throw LiveError.invalidResponse }
      revision = live.revision
      let availability: SchedulingAvailabilityDTO = try await workspace.api.request("scheduling_availability", ["session_id": .uuid(sessionID)])
      guard request == requestGeneration else { return }
      guard availability.session.id == sessionID, availability.session.revision == revision,
        Set(availability.participants.map(\.account_id)) == Set(draft.participantIDs),
        availability.participants.count == draft.participantIDs.count, !availability.token.isEmpty
      else { throw LiveError.invalidResponse }
      missingMembers = availability.participants.filter { !$0.published }.map { missing in
        group.members.first(where: { $0.id == missing.account_id })?.displayName ?? "멤버"
      }
      guard missingMembers.isEmpty else { throw LiveError.rejected("MV019") }
      var records = try availability.participants.map { participant in
        ParticipantBusyIntervals(participantID: participant.account_id, intervals: try participant.intervals.map { try $0.domain() })
      }
      if includesAppleCalendar {
        do {
          if calendarProvider.authorizationStatus() == .notDetermined {
            _ = try await calendarProvider.requestFullAccess()
          }
          let calendarBusy = try await calendarProvider.busyIntervals(
            in: AppleCalendarQueryPlanner.queryRanges(for: materialization.candidateRanges.map(\.interval)))
          calendarBusyAtCalculation = calendarBusy
          if let index = records.firstIndex(where: { $0.participantID == workspace.profile.member.id }) {
            records[index] = .init(participantID: records[index].participantID, intervals: records[index].intervals + calendarBusy)
          }
        } catch { calendarFailed = true; throw error }
      }
      guard request == requestGeneration else { return }
      let snapshot = ScheduleSnapshot(currentUserID: workspace.profile.member.id, currentUserSchedules: [], participantBusyIntervals: records)
      let adapter = EventSchedulingAdapter()
      let query = try adapter.feasibilityRequest(draft: draft, group: group.group, creatorID: workspace.profile.member.id,
        requiresCreatorInTargetSet: rescheduleOf == nil, scheduleSnapshot: snapshot, materialization: materialization)
      let feasible = try SchedulingEngine().feasibleCandidates(for: query)
      let recommendations = try SchedulingEngine().recommendations(for: adapter.recommendationRequest(candidates: feasible.selectableCandidates, draft: draft, materialization: materialization))
      candidates = recommendations.topCandidates
      token = availability.token
      if candidates.isEmpty { errorMessage = "조건에 맞는 시간이 없습니다. 대상, 날짜 범위 또는 참석 기준을 변경해 주세요." }
    } catch {
      guard request == requestGeneration else { return }
      errorMessage = calendarFailed ? "Apple Calendar를 읽지 못했습니다. 권한을 확인하거나 Calendar 반영을 끄고 다시 계산해 주세요." : LiveError.message(for: error)
      if let scope = error as? EventSchedulingScopeError, scope == .deadlineExpired { errorMessage = LiveError.rejected("MV016").message }
      if error as? LiveError == .rejected("MV014") {
        let response = try? await workspace.api.request("list_scheduling_sessions", ["group_id": .uuid(groupID)], as: SessionsDTO.self)
        if let current = response?.sessions.first(where: { $0.id == sessionID }) { revision = current.revision }
      }
    }
  }

  func confirm(_ candidate: RankedCandidate) async -> Bool {
    guard !saving, let token, candidates.contains(candidate), workspace.schedules?.canCoordinate == true else { return false }
    saving = true; defer { saving = false }
    let request = requestGeneration
    do {
      if includesAppleCalendar {
        let materialization = try EventSchedulingScopeMaterializer().materialize(draft.schedulingScope, evaluationNow: workspace.clock.now())
        let latest = try await calendarProvider.busyIntervals(in: AppleCalendarQueryPlanner.queryRanges(for: materialization.candidateRanges.map(\.interval)))
        guard Set(latest) == Set(calendarBusyAtCalculation), request == requestGeneration else {
          invalidate(); throw LiveError.rejected("MV014")
        }
      }
      let _: EventDTO = try await workspace.command("confirm_scheduling_session", [
        "session_id": .uuid(sessionID), "operation_key": .uuid(operationKey), "token": .string(token),
        "start": .date(candidate.candidate.interval.start), "end": .date(candidate.candidate.interval.end)], groupID: groupID)
      return true
    } catch {
      errorMessage = LiveError.message(for: error)
      if error as? LiveError == .rejected("MV014") { invalidate() }
      return false
    }
  }

  func refreshTargets() async {
    guard !saving else { return }
    await workspace.refreshGroup(groupID)
    guard let group = workspace.groups.first(where: { $0.id == groupID }) else { return }
    if let rescheduleOf, let event = workspace.events[groupID]?.first(where: { $0.id == rescheduleOf }) {
      draft.participantIDs = event.participants.map(\.id)
    } else {
      draft.participantIDs = draft.participantIDs.filter { group.group.memberIDs.contains($0) }
    }
    invalidate()
  }

  func cancel() async -> Bool {
    guard !saving else { return false }
    saving = true; defer { saving = false }
    do {
      let _: SessionDTO = try await workspace.command("cancel_scheduling_session", ["session_id": .uuid(sessionID)], groupID: groupID)
      return true
    } catch { errorMessage = LiveError.message(for: error); return false }
  }
}
