import Foundation
import Observation
import SchedulingEngine

struct EventCreationDraft: Hashable, Sendable {
  var title: String
  var groupID: UUID
  var participantIDs: [UUID]
  var attendancePolicy: AttendancePolicy
  var schedulingScope: EventSchedulingScope
  var durationMinutes: Int
  var capacity: Int?
  var avoidancePresets: Set<EventAvoidancePreset>
  var timeOrdering: EventTimeOrdering
}

enum EventCreationInputError: Error, Equatable, Sendable {
  case emptyTitle
  case unknownGroup(UUID)
  case creatorNotInGroup
  case noParticipants
  case duplicateParticipant(UUID)
  case participantNotInGroup(UUID)
  case creatorNotSelected
  case noSelectedOrganizers
  case invalidCapacity(Int)
  case invalidCandidateRange(UUID)
  case candidateRangeCrossesSeoulDate(UUID)
  case selectedCandidateCrossesSeoulDate
}

enum EventCreationFailure: Error, Equatable, Sendable {
  case input(EventCreationInputError)
  case schedulingScope(EventSchedulingScopeError)
  case scheduling(SchedulingInputError)
  case availabilityUnavailable
  case creationUnavailable
}

enum EventCreationPhase: Equatable, Sendable {
  case editing
  case calculating
  case calendarFetchFailed
  case recommendations
  case noCandidates(Set<NoCandidateReason>)
  case saving
  case created(Event)
  case failed(EventCreationFailure)
}

enum EventSchedulingOperation: Hashable, Sendable {
  case create
  case reschedule(Event)
}

struct EventSchedulingAdapter: Sendable {
  let calendar: Calendar

  init(calendar: Calendar = MoyeobaTime.seoulCalendar()) {
    self.calendar = calendar
  }

  func feasibilityRequest(
    draft: EventCreationDraft,
    catalog: DemoCatalog,
    creatorID: UUID,
    requiresCreatorInTargetSet: Bool = true,
    scheduleSnapshot: ScheduleSnapshot,
    materialization: EventSchedulingMaterialization
  ) throws -> FeasibilityRequest {
    guard let group = catalog.groups.first(where: { $0.id == draft.groupID }) else {
      throw EventCreationInputError.unknownGroup(draft.groupID)
    }
    return try feasibilityRequest(draft: draft, group: group, creatorID: creatorID,
      requiresCreatorInTargetSet: requiresCreatorInTargetSet,
      scheduleSnapshot: scheduleSnapshot, materialization: materialization)
  }

  func feasibilityRequest(
    draft: EventCreationDraft, group: Group, creatorID: UUID,
    requiresCreatorInTargetSet: Bool = true,
    scheduleSnapshot: ScheduleSnapshot, materialization: EventSchedulingMaterialization
  ) throws -> FeasibilityRequest {
    let requiredParticipantIDs = try validate(
      draft: draft,
      group: group,
      creatorID: creatorID,
      requiresCreatorInTargetSet: requiresCreatorInTargetSet
    )
    let participantIDs = group.memberIDs.filter { draft.participantIDs.contains($0) }
    let currentUserAvailabilityOverrides =
      participantIDs.contains(creatorID)
      ? ParticipantAvailabilityOverrides(
        participantID: Self.identifier(creatorID),
        cells: materialization.availabilityOverrides
      ) : nil

    let availabilities = scheduleSnapshot.participantBusyIntervals.map {
      participantAvailability in
      ParticipantAvailability(
        participantID: Self.identifier(participantAvailability.participantID),
        busyIntervals: participantAvailability.intervals.map {
          SchedulingInterval(start: $0.start, end: $0.end)
        }
      )
    }

    return FeasibilityRequest(
      candidateRanges: materialization.candidateRanges,
      latestCandidateEnd: draft.schedulingScope.latestCandidateEnd,
      durationMinutes: draft.durationMinutes,
      participantIDs: participantIDs.map(Self.identifier),
      requiredParticipantIDs: Set(
        requiredParticipantIDs.map(Self.identifier)
      ),
      availabilities: availabilities,
      currentUserAvailabilityOverrides: currentUserAvailabilityOverrides
    )
  }

  @discardableResult
  func validateDraft(
    _ draft: EventCreationDraft,
    catalog: DemoCatalog,
    creatorID: UUID,
    requiresCreatorInTargetSet: Bool = true
  ) throws -> Set<UUID> {
    try validate(
      draft: draft,
      catalog: catalog,
      creatorID: creatorID,
      requiresCreatorInTargetSet: requiresCreatorInTargetSet
    )
  }

  func requiredParticipantIDs(
    for draft: EventCreationDraft,
    catalog: DemoCatalog
  ) throws -> Set<UUID> {
    guard let group = catalog.groups.first(where: { $0.id == draft.groupID })
    else {
      throw EventCreationInputError.unknownGroup(draft.groupID)
    }
    return try requiredParticipantIDs(for: draft, group: group)
  }

  func requiredParticipantIDs(for draft: EventCreationDraft, group: Group) throws -> Set<UUID> {
    let selectedParticipantIDs = Set(draft.participantIDs)
    switch draft.attendancePolicy {
    case .everyone:
      return selectedParticipantIDs
    case .allOrganizers:
      let organizerIDs = Set(
        group.members.compactMap { member in
          member.role == .organizer ? member.userID : nil
        }
      ).intersection(selectedParticipantIDs)
      guard !organizerIDs.isEmpty else {
        throw EventCreationInputError.noSelectedOrganizers
      }
      return organizerIDs
    case .maximizeAttendance:
      return []
    }
  }

  func recommendationRequest(
    candidates: [FeasibleCandidate],
    draft: EventCreationDraft,
    materialization: EventSchedulingMaterialization
  ) -> RecommendationRequest {
    let rankingInputs = candidates.map { candidate in
      CandidateRankingInput(
        candidate: candidate,
        localStartMinute: localStartMinute(for: candidate.interval.start)
      )
    }
    return RecommendationRequest(
      candidates: rankingInputs,
      avoidanceIntervals: avoidanceIntervals(
        for: draft,
        materialization: materialization
      ),
      timeOrdering: draft.timeOrdering.schedulingValue
    )
  }

  func validateSelectedCandidate(_ candidate: RankedCandidate) throws {
    try validateSeoulInterval(
      start: candidate.candidate.interval.start,
      end: candidate.candidate.interval.end,
      invalidError: .selectedCandidateCrossesSeoulDate,
      crossingError: .selectedCandidateCrossesSeoulDate
    )
  }

  func eventInput(
    draft: EventCreationDraft,
    catalog: DemoCatalog,
    creatorID: UUID,
    candidate: RankedCandidate
  ) throws -> EventCreationInput {
    try validateDraft(draft, catalog: catalog, creatorID: creatorID)
    try validateSelectedCandidate(candidate)
    return EventCreationInput(
      groupID: draft.groupID,
      creatorID: creatorID,
      title: draft.title.trimmingCharacters(in: .whitespacesAndNewlines),
      location: nil,
      start: candidate.candidate.interval.start,
      end: candidate.candidate.interval.end,
      capacity: draft.capacity
    )
  }

  func localStartMinute(for date: Date) -> Int {
    let components = calendar.dateComponents([.hour, .minute], from: date)
    guard let hour = components.hour, let minute = components.minute else {
      preconditionFailure("A Seoul date must have hour and minute components")
    }
    return hour * 60 + minute
  }

  func avoidanceIntervals(
    for draft: EventCreationDraft,
    materialization: EventSchedulingMaterialization
  ) -> [SchedulingInterval] {
    let days = Set(
      materialization.candidateRanges.map {
        calendar.startOfDay(for: $0.interval.start)
      }
    ).sorted()

    return days.flatMap { day in
      EventAvoidancePreset.allCases.compactMap { preset in
        guard draft.avoidancePresets.contains(preset) else { return nil }
        if preset.isCommute && isWeekend(day) {
          return nil
        }
        let hours = preset.hours
        guard
          let start = calendar.date(
            bySettingHour: hours.startHour,
            minute: hours.startMinute,
            second: 0,
            of: day
          ),
          let end = calendar.date(
            bySettingHour: hours.endHour,
            minute: hours.endMinute,
            second: 0,
            of: day
          )
        else {
          preconditionFailure("A Seoul preference interval must be constructible")
        }
        return SchedulingInterval(start: start, end: end)
      }
    }
  }

  @discardableResult
  private func validate(
    draft: EventCreationDraft,
    catalog: DemoCatalog,
    creatorID: UUID,
    requiresCreatorInTargetSet: Bool
  ) throws -> Set<UUID> {
    guard let group = catalog.groups.first(where: { $0.id == draft.groupID })
    else {
      throw EventCreationInputError.unknownGroup(draft.groupID)
    }
    return try validate(draft: draft, group: group, creatorID: creatorID,
      requiresCreatorInTargetSet: requiresCreatorInTargetSet)
  }

  private func validate(
    draft: EventCreationDraft, group: Group, creatorID: UUID, requiresCreatorInTargetSet: Bool
  ) throws -> Set<UUID> {
    guard group.id == draft.groupID else { throw EventCreationInputError.unknownGroup(draft.groupID) }
    guard !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw EventCreationInputError.emptyTitle
    }
    guard group.memberIDs.contains(creatorID) else {
      throw EventCreationInputError.creatorNotInGroup
    }
    guard !draft.participantIDs.isEmpty else {
      throw EventCreationInputError.noParticipants
    }

    let groupMemberIDs = Set(group.memberIDs)
    var selectedParticipantIDs: Set<UUID> = []
    for participantID in draft.participantIDs {
      guard selectedParticipantIDs.insert(participantID).inserted else {
        throw EventCreationInputError.duplicateParticipant(participantID)
      }
      guard groupMemberIDs.contains(participantID) else {
        throw EventCreationInputError.participantNotInGroup(participantID)
      }
    }
    guard
      !requiresCreatorInTargetSet
        || selectedParticipantIDs.contains(creatorID)
    else {
      throw EventCreationInputError.creatorNotSelected
    }
    let requiredParticipantIDs = try requiredParticipantIDs(
      for: draft,
      group: group
    )
    if let capacity = draft.capacity, capacity <= 0 {
      throw EventCreationInputError.invalidCapacity(capacity)
    }
    return requiredParticipantIDs
  }

  private func validateSeoulInterval(
    start: Date,
    end: Date,
    invalidError: EventCreationInputError,
    crossingError: EventCreationInputError
  ) throws {
    guard start.timeIntervalSinceReferenceDate.isFinite,
      end.timeIntervalSinceReferenceDate.isFinite,
      start < end
    else {
      throw invalidError
    }
    guard calendar.isDate(start, inSameDayAs: end) else {
      throw crossingError
    }
  }

  private func orderedParticipantIDs(
    for draft: EventCreationDraft,
    catalog: DemoCatalog,
    creatorID: UUID,
    requiresCreatorInTargetSet: Bool
  ) -> [UUID] {
    guard let group = catalog.groups.first(where: { $0.id == draft.groupID })
    else {
      return draft.participantIDs
    }
    let selectedIDs = Set(draft.participantIDs)
    return group.memberIDs.filter { participantID in
      selectedIDs.contains(participantID)
        || (requiresCreatorInTargetSet && participantID == creatorID)
    }
  }

  private func isWeekend(_ date: Date) -> Bool {
    let weekday = calendar.component(.weekday, from: date)
    return weekday == 1 || weekday == 7
  }

  private static func identifier(_ id: UUID) -> String {
    id.uuidString.lowercased()
  }
}

extension EventAvoidancePreset {
  fileprivate var isCommute: Bool {
    switch self {
    case .weekdayMorningCommute, .weekdayEveningCommute:
      true
    case .lunch, .dinner:
      false
    }
  }

  fileprivate var hours:
    (
      startHour: Int,
      startMinute: Int,
      endHour: Int,
      endMinute: Int
    )
  {
    switch self {
    case .lunch:
      (12, 0, 13, 30)
    case .dinner:
      (18, 0, 19, 30)
    case .weekdayMorningCommute:
      (8, 0, 9, 30)
    case .weekdayEveningCommute:
      (17, 30, 19, 30)
    }
  }
}

@MainActor
@Observable
final class EventCreationModel {
  @ObservationIgnored
  private let operation: EventSchedulingOperation
  @ObservationIgnored
  private let catalog: DemoCatalog
  @ObservationIgnored
  private let scheduleRepository: any ScheduleRepository
  @ObservationIgnored
  private let eventRepository: any EventRepository
  @ObservationIgnored
  private let schedulingSessionRepository: (any SchedulingSessionRepository)?
  @ObservationIgnored
  private let appleCalendarBusyProvider: any AppleCalendarBusyProviding
  @ObservationIgnored
  private let engine: SchedulingEngine
  @ObservationIgnored
  private let adapter: EventSchedulingAdapter
  @ObservationIgnored
  private let scopeMaterializer: EventSchedulingScopeMaterializer
  @ObservationIgnored
  private let clock: AppClock
  @ObservationIgnored
  private let fixedRescheduleParticipantIDs: [UUID]?
  @ObservationIgnored
  private var draftRevision = 0
  @ObservationIgnored
  private var recommendationClockTask: Task<Void, Never>?
  @ObservationIgnored
  private var calendarAuthorizationRevision = 0
  @ObservationIgnored
  private var calendarChangedDuringSave = false

  private var storedDraft: EventCreationDraft

  var draft: EventCreationDraft {
    get { storedDraft }
    set {
      let canonicalDraft = Self.canonicalDraft(
        newValue,
        for: operation,
        fixedRescheduleParticipantIDs: fixedRescheduleParticipantIDs
      )
      guard canonicalDraft != storedDraft else { return }
      guard phase != .saving, !isCreated else { return }
      storedDraft = canonicalDraft
      draftRevision += 1
      recommendationResult = nil
      timelineEvaluations = []
      evaluationMaterialization = nil
      selectedCandidate = nil
      isBaselineSelected = false
      markCalendarResultsStale()
      phase = .editing
    }
  }

  private(set) var phase: EventCreationPhase = .editing
  private(set) var recommendationResult: RecommendationResult?
  private(set) var timelineEvaluations: [CandidateEvaluation] = []
  private(set) var evaluationMaterialization: EventSchedulingMaterialization?
  private(set) var selectedCandidate: RankedCandidate?
  private(set) var isBaselineSelected = false
  private(set) var includesAppleCalendar = false
  private(set) var appleCalendarSourceState: AppleCalendarSourceState =
    .notIncluded
  private(set) var schedulingSessionID: UUID?

  init(
    draft: EventCreationDraft,
    operation: EventSchedulingOperation = .create,
    catalog: DemoCatalog,
    scheduleRepository: any ScheduleRepository,
    eventRepository: any EventRepository,
    schedulingSessionRepository: (any SchedulingSessionRepository)? = nil,
    schedulingSessionID: UUID? = nil,
    appleCalendarBusyProvider: any AppleCalendarBusyProviding =
      DisconnectedAppleCalendarBusyProvider(),
    engine: SchedulingEngine = SchedulingEngine(),
    adapter: EventSchedulingAdapter = EventSchedulingAdapter(),
    scopeMaterializer: EventSchedulingScopeMaterializer =
      EventSchedulingScopeMaterializer(),
    clock: AppClock = .system()
  ) {
    let fixedRescheduleParticipantIDs =
      schedulingSessionID == nil ? nil : draft.participantIDs
    storedDraft = Self.canonicalDraft(
      draft,
      for: operation,
      fixedRescheduleParticipantIDs: fixedRescheduleParticipantIDs
    )
    self.operation = operation
    self.catalog = catalog
    self.scheduleRepository = scheduleRepository
    self.eventRepository = eventRepository
    self.schedulingSessionRepository = schedulingSessionRepository
    self.schedulingSessionID = schedulingSessionID
    self.appleCalendarBusyProvider = appleCalendarBusyProvider
    self.engine = engine
    self.adapter = adapter
    self.scopeMaterializer = scopeMaterializer
    self.clock = clock
    self.fixedRescheduleParticipantIDs = fixedRescheduleParticipantIDs
  }

  var topCandidates: [RankedCandidate] {
    recommendationResult?.topCandidates ?? []
  }

  var allCandidates: [RankedCandidate] {
    recommendationResult?.rankedCandidates ?? []
  }

  var isCreated: Bool {
    if case .created = phase { return true }
    return false
  }

  var isRescheduling: Bool {
    if case .reschedule = operation { return true }
    return false
  }

  var baselineEvent: Event? {
    guard case .reschedule(let event) = operation else { return nil }
    return event
  }

  // 생성 중에는 참가자를 바꿔 어떤 policy든 만족시킬 수 있지만, reschedule은
  // 참가자가 동결되므로 compile이 성공할 수 없는 policy를 선택지에서 제외한다.
  var selectableAttendancePolicies: [AttendancePolicy] {
    guard isRescheduling else { return AttendancePolicy.allCases }
    return AttendancePolicy.allCases.filter { policy in
      var candidateDraft = draft
      candidateDraft.attendancePolicy = policy
      return
        (try? adapter.requiredParticipantIDs(
          for: candidateDraft,
          catalog: catalog
        )) != nil
    }
  }

  var isCompleted: Bool { isCreated }

  var isRequestingAppleCalendarAccess: Bool {
    appleCalendarSourceState == .requestingAccess
  }

  var accessibilityPrefix: String {
    isRescheduling ? "event.reschedule" : "event.creation"
  }

  func accessibilityID(_ component: String) -> String {
    "\(accessibilityPrefix).\(component)"
  }

  var isSearchStartDayStale: Bool {
    let today = scopeMaterializer.calendar.startOfDay(for: clock.now())
    return draft.schedulingScope.searchStartDay != today
  }

  var availabilityOverrideCellStarts: [Date] {
    let materialization = try? scopeMaterializer.materialize(
      draft.schedulingScope,
      evaluationNow: clock.now()
    )
    return materialization?.candidateRanges.flatMap { range in
      var starts: [Date] = []
      var start = range.interval.start
      while start < range.interval.end,
        start < draft.schedulingScope.latestCandidateEnd
      {
        starts.append(start)
        start = start.addingTimeInterval(
          TimeInterval(SchedulingEngine.slotMinutes * 60)
        )
      }
      return starts
    } ?? []
  }

  var searchHorizonDays: [Date] {
    scopeMaterializer.horizonDays(for: draft.schedulingScope)
  }

  var maximumCustomLatestCandidateEnd: Date {
    scopeMaterializer.maximumCustomLatestCandidateEnd(
      searchStartDay: draft.schedulingScope.searchStartDay
    )
  }

  func applySearchPreset(_ preset: EventSearchHorizonPreset) {
    guard phase != .saving, !isCreated else { return }
    var updatedDraft = draft
    updatedDraft.schedulingScope = scopeMaterializer.applying(
      preset: preset,
      to: updatedDraft.schedulingScope
    )
    updatedDraft.schedulingScope = scopeMaterializer.pruningOutOfScopeValues(
      updatedDraft.schedulingScope,
      evaluationNow: clock.now()
    )
    draft = updatedDraft
  }

  func setCustomLatestCandidateEnd(_ latestCandidateEnd: Date) {
    guard phase != .saving, !isCreated else { return }
    var updatedDraft = draft
    updatedDraft.schedulingScope.preset = .custom
    updatedDraft.schedulingScope.latestCandidateEnd = min(
      max(latestCandidateEnd, updatedDraft.schedulingScope.searchStartDay),
      maximumCustomLatestCandidateEnd
    )
    updatedDraft.schedulingScope = scopeMaterializer.applying(
      preset: .custom,
      to: updatedDraft.schedulingScope
    )
    updatedDraft.schedulingScope = scopeMaterializer.pruningOutOfScopeValues(
      updatedDraft.schedulingScope,
      evaluationNow: clock.now()
    )
    draft = updatedDraft
  }

  func rangeOverride(on day: Date) -> EventCandidateDayOverride? {
    draft.schedulingScope.rangeOverrides.first(where: { $0.day == day })
  }

  func setRangeOverride(
    _ ranges: [EventCandidateRangeDraft]?,
    on day: Date
  ) {
    guard phase != .saving, !isCreated else { return }
    var updatedDraft = draft
    updatedDraft.schedulingScope.rangeOverrides.removeAll { $0.day == day }
    if let ranges {
      updatedDraft.schedulingScope.rangeOverrides.append(
        EventCandidateDayOverride(day: day, ranges: ranges)
      )
      updatedDraft.schedulingScope.rangeOverrides.sort { $0.day < $1.day }
    }
    updatedDraft.schedulingScope = scopeMaterializer.pruningOutOfScopeValues(
      updatedDraft.schedulingScope,
      evaluationNow: clock.now()
    )
    draft = updatedDraft
  }

  func continueWithToday() {
    guard phase != .saving, !isCreated else { return }
    var updatedDraft = draft
    updatedDraft.schedulingScope = scopeMaterializer.refreshingForToday(
      updatedDraft.schedulingScope,
      now: clock.now()
    )
    draft = updatedDraft
  }

  func availabilityOverrideStatus(
    at cellStart: Date
  ) -> EventAvailabilityOverrideStatus {
    draft.schedulingScope.availabilityOverrides.first(where: {
      $0.cellStart == cellStart
    })?.status ?? .automatic
  }

  func setAvailabilityOverride(
    _ status: EventAvailabilityOverrideStatus,
    at cellStart: Date
  ) {
    guard phase != .saving, !isCreated else { return }
    var updatedDraft = draft
    updatedDraft.schedulingScope.availabilityOverrides.removeAll {
      $0.cellStart == cellStart
    }
    if status != .automatic {
      updatedDraft.schedulingScope.availabilityOverrides.append(
        EventAvailabilityOverride(cellStart: cellStart, status: status)
      )
      updatedDraft.schedulingScope.availabilityOverrides.sort {
        $0.cellStart < $1.cellStart
      }
    }
    draft = updatedDraft
  }

  func setAppleCalendarIncluded(_ isIncluded: Bool) async {
    guard phase != .saving, !isCreated else { return }
    calendarAuthorizationRevision += 1
    let revision = calendarAuthorizationRevision
    includesAppleCalendar = isIncluded
    invalidateRecommendationsForCalendarChange()

    guard isIncluded else {
      appleCalendarSourceState = .notIncluded
      return
    }

    var authorization = appleCalendarBusyProvider.authorizationStatus()
    if authorization == .notDetermined {
      appleCalendarSourceState = .requestingAccess
      do {
        authorization = try await appleCalendarBusyProvider.requestFullAccess()
      } catch is CancellationError {
        guard revision == calendarAuthorizationRevision else { return }
        appleCalendarSourceState = .notIncluded
        includesAppleCalendar = false
        return
      } catch {
        guard revision == calendarAuthorizationRevision else { return }
        authorization = appleCalendarBusyProvider.authorizationStatus()
      }
    }

    guard revision == calendarAuthorizationRevision,
      includesAppleCalendar
    else { return }
    appleCalendarSourceState =
      authorization == .fullAccess
      ? .ready : .unavailable(authorization)
  }

  func appleCalendarDidChange() {
    guard includesAppleCalendar, !isCreated else { return }
    if phase == .saving {
      calendarChangedDuringSave = true
      return
    }
    let authorization = appleCalendarBusyProvider.authorizationStatus()
    appleCalendarSourceState =
      authorization == .fullAccess
      ? .ready : .unavailable(authorization)
    invalidateRecommendationsForCalendarChange()
  }

  func refreshAppleCalendarAuthorization() {
    guard includesAppleCalendar,
      appleCalendarSourceState != .requestingAccess,
      phase != .saving,
      !isCreated
    else { return }
    let authorization = appleCalendarBusyProvider.authorizationStatus()
    if authorization == .fullAccess {
      guard case .unavailable = appleCalendarSourceState else { return }
      appleCalendarSourceState = .ready
      invalidateRecommendationsForCalendarChange()
      return
    }
    let unavailableState = AppleCalendarSourceState.unavailable(authorization)
    guard appleCalendarSourceState != unavailableState else { return }
    appleCalendarSourceState = unavailableState
    invalidateRecommendationsForCalendarChange()
  }

  func findCandidates() async {
    await findCandidates(usingManualCalendarFallback: false)
  }

  func retryAppleCalendarFetch() async {
    guard case .fetchFailed = appleCalendarSourceState else { return }
    await findCandidates(usingManualCalendarFallback: false)
  }

  func continueWithoutAppleCalendarAfterFetchFailure() async {
    guard case .fetchFailed = appleCalendarSourceState else { return }
    await findCandidates(usingManualCalendarFallback: true)
  }

  private func findCandidates(
    usingManualCalendarFallback: Bool
  ) async {
    guard phase != .calculating,
      phase != .saving,
      !isCreated,
      !isRequestingAppleCalendarAccess
    else { return }

    let requestedDraft = draft
    let requestedRevision = draftRevision
    recommendationResult = nil
    timelineEvaluations = []
    evaluationMaterialization = nil
    selectedCandidate = nil
    isBaselineSelected = false
    phase = .calculating

    do {
      try adapter.validateDraft(
        requestedDraft,
        catalog: catalog,
        creatorID: catalog.currentUser.id,
        requiresCreatorInTargetSet: !isRescheduling
      )
      let evaluationNow = clock.now()
      let materialization = try scopeMaterializer.materialize(
        requestedDraft.schedulingScope,
        evaluationNow: evaluationNow
      )
      do {
        try await persistSchedulingSession(for: requestedDraft)
      } catch is CancellationError {
        throw CancellationError()
      } catch {
        guard requestedRevision == draftRevision else { return }
        phase = .failed(.creationUnavailable)
        return
      }
      guard requestedRevision == draftRevision else { return }
      var snapshot = try await scheduleRepository.snapshot(
        includingBusyIntervalsFor: Set(requestedDraft.participantIDs)
      )
      let events = try await eventRepository.snapshot()
      snapshot = snapshot.includingEvents(events.events, excluding: baselineEvent?.id)
      guard requestedRevision == draftRevision else { return }
      if includesAppleCalendar {
        let authorization = appleCalendarBusyProvider.authorizationStatus()
        if authorization == .fullAccess {
          if usingManualCalendarFallback {
            appleCalendarSourceState = .fetchFailed(
              usingManualFallback: true
            )
          } else {
            appleCalendarSourceState = .fetching
            let queryRanges = AppleCalendarQueryPlanner.queryRanges(
              for: materialization.candidateRanges.map(\.interval)
            )
            do {
              let calendarBusyIntervals =
                try await appleCalendarBusyProvider
                .busyIntervals(in: queryRanges)
              guard requestedRevision == draftRevision else { return }
              snapshot = AppleCalendarAvailabilityMerger.merging(
                calendarBusyIntervals,
                into: snapshot,
                currentUserID: catalog.currentUser.id
              )
              appleCalendarSourceState = .included
            } catch is CancellationError {
              throw CancellationError()
            } catch AppleCalendarBusyProviderError.authorizationChanged {
              guard requestedRevision == draftRevision else { return }
              let currentAuthorization =
                appleCalendarBusyProvider
                .authorizationStatus()
              appleCalendarSourceState = .unavailable(currentAuthorization)
            } catch {
              guard requestedRevision == draftRevision else { return }
              appleCalendarSourceState = .fetchFailed(
                usingManualFallback: false
              )
              phase = .calendarFetchFailed
              return
            }
          }
        } else {
          appleCalendarSourceState = .unavailable(authorization)
        }
      } else {
        appleCalendarSourceState = .notIncluded
      }
      let feasibilityRequest = try adapter.feasibilityRequest(
        draft: requestedDraft,
        catalog: catalog,
        creatorID: catalog.currentUser.id,
        requiresCreatorInTargetSet: !isRescheduling,
        scheduleSnapshot: snapshot,
        materialization: materialization
      )
      let feasibilityResult = try engine.feasibleCandidates(
        for: feasibilityRequest
      )
      guard requestedRevision == draftRevision else { return }

      guard isCurrent(materialization) else {
        invalidateRecommendationsForClockChange()
        return
      }
      timelineEvaluations = feasibilityResult.evaluations.filter {
        !matchesBaseline($0.interval)
      }
      evaluationMaterialization = materialization

      let selectableCandidates = feasibilityResult.selectableCandidates.filter {
        !matchesBaseline($0.interval)
      }
      if selectableCandidates.isEmpty {
        phase = .noCandidates(feasibilityResult.noCandidateReasons)
      } else {
        let request = adapter.recommendationRequest(
          candidates: selectableCandidates,
          draft: requestedDraft,
          materialization: materialization
        )
        recommendationResult = try engine.recommendations(for: request)
        phase = .recommendations
      }
    } catch let error as EventCreationInputError {
      guard requestedRevision == draftRevision else { return }
      phase = .failed(.input(error))
    } catch let error as EventSchedulingScopeError {
      guard requestedRevision == draftRevision else { return }
      phase = .failed(.schedulingScope(error))
    } catch let error as SchedulingInputError {
      guard requestedRevision == draftRevision else { return }
      phase = .failed(.scheduling(error))
    } catch is CancellationError {
      guard requestedRevision == draftRevision else { return }
      phase = .editing
    } catch {
      guard requestedRevision == draftRevision else { return }
      phase = .failed(.availabilityUnavailable)
    }
  }

  func selectCandidate(_ candidate: RankedCandidate) {
    guard phase == .recommendations,
      allCandidates.contains(candidate)
    else {
      return
    }
    isBaselineSelected = false
    selectedCandidate = candidate
  }

  func selectBaseline() {
    guard baselineEvent != nil else { return }
    switch phase {
    case .calendarFetchFailed, .recommendations, .noCandidates,
      .failed(.creationUnavailable):
      selectedCandidate = nil
      isBaselineSelected = true
    default:
      return
    }
  }

  func selectEvaluation(_ evaluation: CandidateEvaluation) {
    guard evaluation.isSelectable,
      let candidate = allCandidates.first(where: {
        $0.candidate.interval == evaluation.interval
          && $0.candidate.sourceRangeID == evaluation.sourceRangeID
      })
    else { return }
    selectCandidate(candidate)
  }

  func returnToEditing() {
    guard phase != .saving, !isCreated else { return }
    draftRevision += 1
    recommendationResult = nil
    timelineEvaluations = []
    evaluationMaterialization = nil
    selectedCandidate = nil
    isBaselineSelected = false
    markCalendarResultsStale()
    phase = .editing
  }

  @discardableResult
  func createSelectedEvent() async -> Event? {
    await saveSelectedEvent()
  }

  @discardableResult
  func saveSelectedEvent() async -> Event? {
    if isBaselineSelected {
      return await saveBaselineSelection()
    }

    guard canCreateFromCurrentRecommendations,
      let selectedCandidate,
      allCandidates.contains(selectedCandidate)
    else { return nil }
    guard !Task.isCancelled else { return nil }
    guard let evaluationMaterialization,
      isCurrent(evaluationMaterialization),
      selectedCandidate.candidate.interval.start
        >= scopeMaterializer.ceilTo30Minutes(clock.now())
    else {
      invalidateRecommendationsForClockChange()
      return nil
    }

    cancelRecommendationClockCheck()
    calendarChangedDuringSave = false
    phase = .saving
    do {
      let event: Event
      let confirmation = SchedulingSessionConfirmation(
        start: selectedCandidate.candidate.interval.start,
        end: selectedCandidate.candidate.interval.end
      )
      switch operation {
      case .create:
        try adapter.validateDraft(
          draft,
          catalog: catalog,
          creatorID: catalog.currentUser.id
        )
        try adapter.validateSelectedCandidate(selectedCandidate)
      case .reschedule:
        try adapter.validateDraft(
          draft,
          catalog: catalog,
          creatorID: catalog.currentUser.id,
          requiresCreatorInTargetSet: false
        )
        try adapter.validateSelectedCandidate(selectedCandidate)
      }
      if let schedulingSessionRepository,
        let schedulingSessionID
      {
        event = try await schedulingSessionRepository.confirm(
          sessionID: schedulingSessionID,
          confirmation: confirmation,
          actingUserID: catalog.currentUser.id
        )
      } else {
        switch operation {
        case .create:
          let input = try adapter.eventInput(
            draft: draft,
            catalog: catalog,
            creatorID: catalog.currentUser.id,
            candidate: selectedCandidate
          )
          event = try await eventRepository.create(
            input,
            actingUserID: catalog.currentUser.id
          )
        case .reschedule(let existingEvent):
          event = try await eventRepository.reschedule(
            eventID: existingEvent.id,
            to: EventRescheduleInput(
              start: selectedCandidate.candidate.interval.start,
              end: selectedCandidate.candidate.interval.end
            ),
            actingUserID: catalog.currentUser.id
          )
        }
      }
      calendarChangedDuringSave = false
      phase = .created(event)
      return event
    } catch let error as EventCreationInputError {
      phase = .failed(.input(error))
      resumeRecommendationClockCheckAfterSaveFailure()
      return nil
    } catch is CancellationError {
      phase = .failed(.creationUnavailable)
      resumeRecommendationClockCheckAfterSaveFailure()
      return nil
    } catch {
      phase = .failed(.creationUnavailable)
      resumeRecommendationClockCheckAfterSaveFailure()
      return nil
    }
  }

  private var canCreateFromCurrentRecommendations: Bool {
    switch phase {
    case .recommendations, .failed(.creationUnavailable):
      recommendationResult != nil
    default:
      false
    }
  }

  private var canSaveBaseline: Bool {
    switch phase {
    case .calendarFetchFailed, .recommendations, .noCandidates,
      .failed(.creationUnavailable):
      return true
    default:
      return false
    }
  }

  private func matchesBaseline(_ interval: SchedulingInterval) -> Bool {
    guard let baselineEvent else { return false }
    return interval.start == baselineEvent.start && interval.end == baselineEvent.end
  }

  private static func canonicalDraft(
    _ draft: EventCreationDraft,
    for operation: EventSchedulingOperation,
    fixedRescheduleParticipantIDs: [UUID]? = nil
  ) -> EventCreationDraft {
    guard case .reschedule(let event) = operation else { return draft }
    var canonicalDraft = draft
    canonicalDraft.title = event.title
    canonicalDraft.groupID = event.groupID
    canonicalDraft.participantIDs =
      fixedRescheduleParticipantIDs
      ?? event.participants.compactMap { participant in
        participant.status == .attending ? participant.userID : nil
      }
    canonicalDraft.capacity = event.capacity
    return canonicalDraft
  }

  private func persistSchedulingSession(
    for draft: EventCreationDraft
  ) async throws {
    guard let schedulingSessionRepository else { return }
    let input = SchedulingSessionInput(
      groupID: draft.groupID,
      creatorID: catalog.currentUser.id,
      title: draft.title,
      rescheduleOf: baselineEvent?.id,
      durationMinutes: draft.durationMinutes,
      attendancePolicy: draft.attendancePolicy,
      targetParticipantIDs: draft.participantIDs,
      schedulingScope: draft.schedulingScope,
      avoidancePresets: draft.avoidancePresets,
      timeOrdering: draft.timeOrdering,
      capacity: draft.capacity
    )
    let session: SchedulingSession
    if let schedulingSessionID {
      session = try await schedulingSessionRepository.update(
        sessionID: schedulingSessionID,
        input: input,
        actingUserID: catalog.currentUser.id
      )
    } else {
      session = try await schedulingSessionRepository.create(
        input,
        actingUserID: catalog.currentUser.id
      )
    }
    schedulingSessionID = session.id
  }

  private func saveBaselineSelection() async -> Event? {
    guard let baselineEvent, canSaveBaseline else { return nil }
    if let schedulingSessionRepository,
      let schedulingSessionID
    {
      cancelRecommendationClockCheck()
      phase = .saving
      do {
        _ = try await schedulingSessionRepository.cancel(
          sessionID: schedulingSessionID,
          actingUserID: catalog.currentUser.id
        )
      } catch {
        phase = .failed(.creationUnavailable)
        resumeRecommendationClockCheckAfterSaveFailure()
        return nil
      }
    }
    selectedCandidate = nil
    isBaselineSelected = true
    phase = .created(baselineEvent)
    return baselineEvent
  }

  func recommendationScreenDidAppear() {
    refreshClockState()
    scheduleRecommendationClockCheck()
  }

  func recommendationScreenDidDisappear() {
    recommendationClockTask?.cancel()
    recommendationClockTask = nil
  }

  func refreshClockState() {
    guard phase != .saving, !isCreated else { return }
    guard let evaluationMaterialization else { return }
    guard isCurrent(evaluationMaterialization) else {
      invalidateRecommendationsForClockChange()
      return
    }
  }

  private func isCurrent(
    _ materialization: EventSchedulingMaterialization
  ) -> Bool {
    let now = clock.now()
    return scopeMaterializer.calendar.startOfDay(for: now)
      == scopeMaterializer.calendar.startOfDay(
        for: materialization.evaluationNow
      )
      && scopeMaterializer.ceilTo30Minutes(now) == materialization.notBefore
  }

  private func invalidateRecommendationsForClockChange() {
    guard phase != .saving, !isCreated else { return }
    cancelRecommendationClockCheck()
    draftRevision += 1
    recommendationResult = nil
    timelineEvaluations = []
    evaluationMaterialization = nil
    selectedCandidate = nil
    isBaselineSelected = false
    phase = .editing
  }

  private func invalidateRecommendationsForCalendarChange() {
    guard phase != .saving, !isCreated else { return }
    cancelRecommendationClockCheck()
    draftRevision += 1
    recommendationResult = nil
    timelineEvaluations = []
    evaluationMaterialization = nil
    selectedCandidate = nil
    isBaselineSelected = false
    phase = .editing
  }

  private func markCalendarResultsStale() {
    guard includesAppleCalendar else { return }
    switch appleCalendarSourceState {
    case .included, .fetching:
      appleCalendarSourceState = .ready
    case .notIncluded, .requestingAccess, .ready, .unavailable, .fetchFailed:
      break
    }
  }

  private func cancelRecommendationClockCheck() {
    recommendationClockTask?.cancel()
    recommendationClockTask = nil
  }

  private func resumeRecommendationClockCheckAfterSaveFailure() {
    if calendarChangedDuringSave {
      calendarChangedDuringSave = false
      let authorization = appleCalendarBusyProvider.authorizationStatus()
      appleCalendarSourceState =
        authorization == .fullAccess
        ? .ready : .unavailable(authorization)
      invalidateRecommendationsForCalendarChange()
      return
    }
    refreshClockState()
    guard evaluationMaterialization != nil, phase != .editing else { return }
    scheduleRecommendationClockCheck()
  }

  private func scheduleRecommendationClockCheck() {
    recommendationClockTask?.cancel()
    guard evaluationMaterialization != nil else { return }
    let now = clock.now()
    let currentBoundary = scopeMaterializer.ceilTo30Minutes(now)
    let nextSlotBoundary: Date
    if currentBoundary > now {
      nextSlotBoundary = currentBoundary
    } else {
      nextSlotBoundary = currentBoundary.addingTimeInterval(
        TimeInterval(SchedulingEngine.slotMinutes * 60)
      )
    }
    let today = scopeMaterializer.calendar.startOfDay(for: now)
    guard
      let nextMidnight = scopeMaterializer.calendar.date(
        byAdding: .day,
        value: 1,
        to: today
      )
    else { return }
    let wakeDate = min(nextSlotBoundary, nextMidnight)
    let clock = clock
    recommendationClockTask = Task { [weak self] in
      do {
        try await clock.sleep(until: wakeDate)
      } catch {
        return
      }
      guard !Task.isCancelled else { return }
      self?.refreshClockState()
    }
  }

  static func defaultDraft(
    catalog: DemoCatalog,
    clock: AppClock = .system(),
    rangeID _: UUID = UUID()
  ) -> EventCreationDraft {
    guard let group = catalog.groups.first else {
      preconditionFailure("The demo catalog must provide an initial event range")
    }
    let schedulingScope = EventSchedulingScopeMaterializer().defaultScope(
      capturedNow: clock.now()
    )
    let participantIDs = group.memberIDs
    return EventCreationDraft(
      title: "",
      groupID: group.id,
      participantIDs: participantIDs,
      attendancePolicy: .everyone,
      schedulingScope: schedulingScope,
      durationMinutes: 60,
      capacity: nil,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  static func rescheduleDraft(
    for event: Event,
    catalog: DemoCatalog,
    clock: AppClock = .system()
  ) -> EventCreationDraft {
    let attendingIDs = Set(
      event.participants.compactMap { participant in
        participant.status == .attending ? participant.userID : nil
      }
    )
    let participantIDs =
      catalog.groups.first(where: { $0.id == event.groupID })?.memberIDs.filter {
        attendingIDs.contains($0)
      }
      ?? Array(attendingIDs).sorted {
        $0.uuidString < $1.uuidString
      }
    let durationMinutes = max(
      SchedulingEngine.slotMinutes,
      Int(event.end.timeIntervalSince(event.start) / 60)
    )
    return EventCreationDraft(
      title: event.title,
      groupID: event.groupID,
      participantIDs: participantIDs,
      attendancePolicy: .everyone,
      schedulingScope: EventSchedulingScopeMaterializer().defaultScope(
        capturedNow: clock.now()
      ),
      durationMinutes: durationMinutes,
      capacity: event.capacity,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  static func resumedDraft(for session: SchedulingSession) -> EventCreationDraft {
    EventCreationDraft(
      title: session.title,
      groupID: session.groupID,
      participantIDs: session.targetParticipantIDs,
      attendancePolicy: session.attendancePolicy,
      schedulingScope: session.schedulingScope,
      durationMinutes: session.durationMinutes,
      capacity: session.capacity,
      avoidancePresets: session.avoidancePresets,
      timeOrdering: session.timeOrdering
    )
  }
}
