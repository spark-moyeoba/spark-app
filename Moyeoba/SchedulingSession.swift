import Foundation
import SchedulingEngine

enum AttendancePolicy: String, CaseIterable, Hashable, Sendable {
  case everyone
  case allOrganizers
  case maximizeAttendance
}

enum EventAvoidancePreset: String, CaseIterable, Hashable, Sendable {
  case lunch
  case dinner
  case weekdayMorningCommute
  case weekdayEveningCommute
}

enum EventTimeOrdering: String, CaseIterable, Hashable, Sendable {
  case standard
  case earlier
  case later

  var schedulingValue: TimeOrdering {
    switch self {
    case .standard:
      .standard
    case .earlier:
      .earlier
    case .later:
      .later
    }
  }
}

enum SchedulingSessionStatus: Hashable, Sendable {
  case coordinating
  case confirmed(eventID: UUID)
  case cancelled
}

enum SchedulingSessionFreshness: Hashable, Sendable {
  case active
  case expired
}

enum SchedulingSessionValidationError: Error, Equatable, Sendable {
  case emptyTitle
  case invalidDurationMinutes
  case invalidCapacity
  case noTargetParticipants
  case duplicateTargetParticipant(UUID)
  case creatorMustBeTargetedForCreation
  case invalidSchedulingScope
}

struct SchedulingSession: Identifiable, Hashable, Sendable {
  let id: UUID
  let groupID: UUID
  let creatorID: UUID
  let title: String
  let status: SchedulingSessionStatus
  let rescheduleOf: UUID?
  let durationMinutes: Int
  let attendancePolicy: AttendancePolicy
  let targetParticipantIDs: [UUID]
  let schedulingScope: EventSchedulingScope
  let avoidancePresets: Set<EventAvoidancePreset>
  let timeOrdering: EventTimeOrdering
  let capacity: Int?

  init(
    id: UUID,
    groupID: UUID,
    creatorID: UUID,
    title: String,
    status: SchedulingSessionStatus = .coordinating,
    rescheduleOf: UUID? = nil,
    durationMinutes: Int,
    attendancePolicy: AttendancePolicy,
    targetParticipantIDs: [UUID],
    schedulingScope: EventSchedulingScope,
    avoidancePresets: Set<EventAvoidancePreset>,
    timeOrdering: EventTimeOrdering,
    capacity: Int?
  ) throws {
    let normalizedTitle = title.trimmingCharacters(
      in: .whitespacesAndNewlines
    )
    guard !normalizedTitle.isEmpty else {
      throw SchedulingSessionValidationError.emptyTitle
    }
    guard durationMinutes > 0,
      durationMinutes.isMultiple(of: SchedulingEngine.slotMinutes)
    else {
      throw SchedulingSessionValidationError.invalidDurationMinutes
    }
    if let capacity, capacity <= 0 {
      throw SchedulingSessionValidationError.invalidCapacity
    }
    guard !targetParticipantIDs.isEmpty else {
      throw SchedulingSessionValidationError.noTargetParticipants
    }

    var uniqueParticipantIDs: Set<UUID> = []
    for participantID in targetParticipantIDs {
      guard uniqueParticipantIDs.insert(participantID).inserted else {
        throw SchedulingSessionValidationError.duplicateTargetParticipant(
          participantID
        )
      }
    }
    if rescheduleOf == nil,
      !uniqueParticipantIDs.contains(creatorID)
    {
      throw SchedulingSessionValidationError.creatorMustBeTargetedForCreation
    }

    var canonicalScope = schedulingScope
    canonicalScope.rangeOverrides.sort { lhs, rhs in
      if lhs.day != rhs.day { return lhs.day < rhs.day }
      return lhs.id < rhs.id
    }
    for index in canonicalScope.rangeOverrides.indices {
      canonicalScope.rangeOverrides[index].ranges.sort { lhs, rhs in
        if lhs.start != rhs.start { return lhs.start < rhs.start }
        if lhs.end != rhs.end { return lhs.end < rhs.end }
        return lhs.id.uuidString < rhs.id.uuidString
      }
    }
    canonicalScope.availabilityOverrides.sort {
      $0.cellStart < $1.cellStart
    }
    guard
      canonicalScope.rangeOverrides.allSatisfy({ dayOverride in
        Set(dayOverride.ranges.map(\.id)).count == dayOverride.ranges.count
      }),
      canonicalScope.availabilityOverrides.allSatisfy({
        $0.status != .automatic
      })
    else {
      throw SchedulingSessionValidationError.invalidSchedulingScope
    }
    let materializer = EventSchedulingScopeMaterializer()
    let materialization: EventSchedulingMaterialization
    do {
      materialization = try materializer.materialize(
        canonicalScope,
        evaluationNow: canonicalScope.searchStartDay
      )
    } catch {
      throw SchedulingSessionValidationError.invalidSchedulingScope
    }
    guard
      materializer.pruningOutOfScopeValues(
        canonicalScope,
        using: materialization
      ) == canonicalScope
    else {
      throw SchedulingSessionValidationError.invalidSchedulingScope
    }

    self.id = id
    self.groupID = groupID
    self.creatorID = creatorID
    self.title = normalizedTitle
    self.status = status
    self.rescheduleOf = rescheduleOf
    self.durationMinutes = durationMinutes
    self.attendancePolicy = attendancePolicy
    self.targetParticipantIDs = targetParticipantIDs.sorted {
      $0.uuidString.lowercased() < $1.uuidString.lowercased()
    }
    self.schedulingScope = canonicalScope
    self.avoidancePresets = avoidancePresets
    self.timeOrdering = timeOrdering
    self.capacity = capacity
  }

  func freshness(
    at now: Date,
    materializer: EventSchedulingScopeMaterializer =
      EventSchedulingScopeMaterializer()
  ) -> SchedulingSessionFreshness {
    schedulingScope.latestCandidateEnd <= materializer.ceilTo30Minutes(now)
      ? .expired : .active
  }

  fileprivate func replacing(
    input: SchedulingSessionInput
  ) throws -> SchedulingSession {
    try SchedulingSession(
      id: id,
      groupID: input.groupID,
      creatorID: creatorID,
      title: input.title,
      status: status,
      rescheduleOf: rescheduleOf,
      durationMinutes: input.durationMinutes,
      attendancePolicy: input.attendancePolicy,
      targetParticipantIDs: input.targetParticipantIDs,
      schedulingScope: input.schedulingScope,
      avoidancePresets: input.avoidancePresets,
      timeOrdering: input.timeOrdering,
      capacity: input.capacity
    )
  }

  func replacing(
    status: SchedulingSessionStatus
  ) -> SchedulingSession {
    SchedulingSession(validated: self, status: status)
  }

  private init(
    validated session: SchedulingSession,
    status: SchedulingSessionStatus
  ) {
    id = session.id
    groupID = session.groupID
    creatorID = session.creatorID
    title = session.title
    self.status = status
    rescheduleOf = session.rescheduleOf
    durationMinutes = session.durationMinutes
    attendancePolicy = session.attendancePolicy
    targetParticipantIDs = session.targetParticipantIDs
    schedulingScope = session.schedulingScope
    avoidancePresets = session.avoidancePresets
    timeOrdering = session.timeOrdering
    capacity = session.capacity
  }
}

struct SchedulingSessionInput: Hashable, Sendable {
  let groupID: UUID
  let creatorID: UUID
  let title: String
  let rescheduleOf: UUID?
  let durationMinutes: Int
  let attendancePolicy: AttendancePolicy
  let targetParticipantIDs: [UUID]
  let schedulingScope: EventSchedulingScope
  let avoidancePresets: Set<EventAvoidancePreset>
  let timeOrdering: EventTimeOrdering
  let capacity: Int?
}

struct SchedulingSessionConfirmation: Hashable, Sendable {
  let start: Date
  let end: Date
}

struct SchedulingSessionSnapshot: Hashable, Sendable {
  let sessions: [SchedulingSession]

  var coordinatingSessions: [SchedulingSession] {
    sessions.filter { $0.status == .coordinating }
  }
}

enum SchedulingSessionRepositoryError: Error, Equatable, Sendable {
  case permissionDenied
  case groupNotFound(UUID)
  case creatorNotGroupMember(UUID)
  case targetParticipantNotGroupMember(UUID)
  case noTargetOrganizer
  case rescheduleEventNotFound(UUID)
  case rescheduleEventMismatch(UUID)
  case rescheduleEventNotActive(UUID)
  case rescheduleEventNotUpcoming(UUID)
  case coordinatingRescheduleSessionAlreadyExists(
    eventID: UUID,
    sessionID: UUID
  )
  case sessionNotFound(UUID)
  case sessionNotCoordinating(UUID)
  case immutableIdentityMismatch(UUID)
  case generatedSessionIDCollision(UUID)
  case invalidSession
  case invalidConfirmationInterval
  case confirmationCrossesSeoulDate
  case confirmationDurationMismatch(expectedMinutes: Int)
  case confirmationOutsideSchedulingScope
  case availabilityChanged
  case sessionDeadlineExpired(UUID)
}

@MainActor
protocol SchedulingSessionRepository: AnyObject {
  func snapshot() async throws -> SchedulingSessionSnapshot

  @discardableResult
  func create(
    _ input: SchedulingSessionInput,
    actingUserID: UUID
  ) async throws -> SchedulingSession

  @discardableResult
  func update(
    sessionID: UUID,
    input: SchedulingSessionInput,
    actingUserID: UUID
  ) async throws -> SchedulingSession

  @discardableResult
  func cancel(
    sessionID: UUID,
    actingUserID: UUID
  ) async throws -> SchedulingSession

  func confirm(
    sessionID: UUID,
    confirmation: SchedulingSessionConfirmation,
    actingUserID: UUID
  ) async throws -> Event
}

@MainActor
final class PersistentSchedulingSessionRepository:
  SchedulingSessionRepository
{
  private let store: LocalAppStore
  private let clock: AppClock
  private let calendar: Calendar

  init(
    store: LocalAppStore,
    clock: AppClock = .system(),
    calendar: Calendar = MoyeobaTime.seoulCalendar()
  ) {
    self.store = store
    self.clock = clock
    self.calendar = calendar
  }

  func snapshot() async throws -> SchedulingSessionSnapshot {
    store.read { snapshot in
      SchedulingSessionSnapshot(sessions: snapshot.schedulingSessions)
    }
  }

  @discardableResult
  func create(
    _ input: SchedulingSessionInput,
    actingUserID: UUID
  ) async throws -> SchedulingSession {
    try store.transaction { candidate in
      try authorize(
        input: input,
        actingUserID: actingUserID,
        snapshot: candidate.snapshot
      )
      if let eventID = input.rescheduleOf,
        let existing = candidate.snapshot.schedulingSessions.first(where: {
          $0.status == .coordinating && $0.rescheduleOf == eventID
        })
      {
        throw
          SchedulingSessionRepositoryError
          .coordinatingRescheduleSessionAlreadyExists(
            eventID: eventID,
            sessionID: existing.id
          )
      }
      let id = try candidate.schedulingSessionUUIDGenerator.next()
      guard
        !candidate.snapshot.schedulingSessions.contains(where: {
          $0.id == id
        })
      else {
        throw SchedulingSessionRepositoryError.generatedSessionIDCollision(id)
      }
      let session = try makeSession(id: id, input: input)
      candidate.snapshot = try replacingSessions(
        candidate.snapshot.schedulingSessions + [session],
        in: candidate.snapshot
      )
      return session
    }
  }

  @discardableResult
  func update(
    sessionID: UUID,
    input: SchedulingSessionInput,
    actingUserID: UUID
  ) async throws -> SchedulingSession {
    try store.transaction { candidate in
      var sessions = candidate.snapshot.schedulingSessions
      let index = try coordinatingSessionIndex(
        sessionID,
        actingUserID: actingUserID,
        currentUserID: candidate.snapshot.catalog.currentUser.id,
        sessions: sessions
      )
      let existing = sessions[index]
      guard existing.creatorID == input.creatorID,
        existing.rescheduleOf == input.rescheduleOf
      else {
        throw SchedulingSessionRepositoryError.immutableIdentityMismatch(
          sessionID
        )
      }
      try authorize(
        input: input,
        actingUserID: actingUserID,
        snapshot: candidate.snapshot
      )
      let updated: SchedulingSession
      do {
        updated = try existing.replacing(input: input)
      } catch {
        throw SchedulingSessionRepositoryError.invalidSession
      }
      sessions[index] = updated
      candidate.snapshot = try replacingSessions(
        sessions,
        in: candidate.snapshot
      )
      return updated
    }
  }

  @discardableResult
  func cancel(
    sessionID: UUID,
    actingUserID: UUID
  ) async throws -> SchedulingSession {
    try store.transaction { candidate in
      var sessions = candidate.snapshot.schedulingSessions
      let index = try coordinatingSessionIndex(
        sessionID,
        actingUserID: actingUserID,
        currentUserID: candidate.snapshot.catalog.currentUser.id,
        sessions: sessions
      )
      let cancelled = sessions[index].replacing(status: .cancelled)
      sessions[index] = cancelled
      candidate.snapshot = try replacingSessions(
        sessions,
        in: candidate.snapshot
      )
      return cancelled
    }
  }

  func confirm(
    sessionID: UUID,
    confirmation: SchedulingSessionConfirmation,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      var sessions = candidate.snapshot.schedulingSessions
      let index = try coordinatingSessionIndex(
        sessionID,
        actingUserID: actingUserID,
        currentUserID: candidate.snapshot.catalog.currentUser.id,
        sessions: sessions
      )
      let session = sessions[index]
      let now = clock.now()
      try validateRescheduleTarget(
        for: session,
        in: candidate.snapshot,
        now: now
      )
      try validate(confirmation, for: session, now: now)
      try validateAvailability(confirmation, session: session, snapshot: candidate.snapshot, now: now)
      let eventRepository = try InMemoryEventRepository(
        currentUserID: candidate.snapshot.catalog.currentUser.id,
        groups: candidate.snapshot.catalog.groups,
        events: candidate.snapshot.events,
        uuidGenerator: candidate.eventUUIDGenerator,
        clock: clock
      )

      let event: Event
      if let eventID = session.rescheduleOf {
        event = try eventRepository.rescheduleSynchronously(
          eventID: eventID,
          to: EventRescheduleInput(
            start: confirmation.start,
            end: confirmation.end
          ),
          actingUserID: actingUserID
        )
      } else {
        event = try eventRepository.createSynchronously(
          EventCreationInput(
            groupID: session.groupID,
            creatorID: session.creatorID,
            title: session.title,
            location: nil,
            start: confirmation.start,
            end: confirmation.end,
            capacity: session.capacity
          ),
          actingUserID: actingUserID
        )
      }

      let eventState = eventRepository.persistentState()
      candidate.eventUUIDGenerator = eventState.uuidGenerator
      sessions[index] = session.replacing(
        status: .confirmed(eventID: event.id)
      )
      candidate.snapshot = try AppDomainSnapshot(
        catalog: candidate.snapshot.catalog,
        schedules: candidate.snapshot.schedules,
        participantBusyIntervals:
          candidate.snapshot.participantBusyIntervals,
        events: eventState.events,
        schedulingSessions: sessions
      )
      return event
    }
  }

  private func authorize(
    input: SchedulingSessionInput,
    actingUserID: UUID,
    snapshot: AppDomainSnapshot
  ) throws {
    guard actingUserID == snapshot.catalog.currentUser.id,
      input.creatorID == actingUserID
    else {
      throw SchedulingSessionRepositoryError.permissionDenied
    }
    guard
      let group = snapshot.catalog.groups.first(where: {
        $0.id == input.groupID
      })
    else {
      throw SchedulingSessionRepositoryError.groupNotFound(input.groupID)
    }
    guard group.memberIDs.contains(input.creatorID) else {
      throw SchedulingSessionRepositoryError.creatorNotGroupMember(
        input.creatorID
      )
    }
    let memberIDs = Set(group.memberIDs)
    if let participantID = input.targetParticipantIDs.first(where: {
      !memberIDs.contains($0)
    }) {
      throw SchedulingSessionRepositoryError.targetParticipantNotGroupMember(
        participantID
      )
    }
    if input.attendancePolicy == .allOrganizers {
      let organizerIDs = Set(
        group.members.compactMap { member in
          member.role == .organizer ? member.userID : nil
        })
      guard
        !organizerIDs.isDisjoint(
          with: Set(input.targetParticipantIDs)
        )
      else {
        throw SchedulingSessionRepositoryError.noTargetOrganizer
      }
    }
    if let eventID = input.rescheduleOf {
      guard
        let event = snapshot.events.first(where: { $0.id == eventID })
      else {
        throw SchedulingSessionRepositoryError.rescheduleEventNotFound(eventID)
      }
      guard event.groupID == input.groupID,
        event.creatorID == input.creatorID
      else {
        throw SchedulingSessionRepositoryError.rescheduleEventMismatch(eventID)
      }
      guard event.lifecycle == .active else {
        throw SchedulingSessionRepositoryError.rescheduleEventNotActive(eventID)
      }
      guard event.start >= clock.now() else {
        throw SchedulingSessionRepositoryError.rescheduleEventNotUpcoming(eventID)
      }
    }
  }

  private func validateRescheduleTarget(
    for session: SchedulingSession,
    in snapshot: AppDomainSnapshot,
    now: Date
  ) throws {
    guard let eventID = session.rescheduleOf else { return }
    guard let event = snapshot.events.first(where: { $0.id == eventID }) else {
      throw SchedulingSessionRepositoryError.rescheduleEventNotFound(eventID)
    }
    guard event.lifecycle == .active else {
      throw SchedulingSessionRepositoryError.rescheduleEventNotActive(eventID)
    }
    guard event.start >= now else {
      throw SchedulingSessionRepositoryError.rescheduleEventNotUpcoming(eventID)
    }
  }

  private func makeSession(
    id: UUID,
    input: SchedulingSessionInput
  ) throws -> SchedulingSession {
    do {
      return try SchedulingSession(
        id: id,
        groupID: input.groupID,
        creatorID: input.creatorID,
        title: input.title,
        rescheduleOf: input.rescheduleOf,
        durationMinutes: input.durationMinutes,
        attendancePolicy: input.attendancePolicy,
        targetParticipantIDs: input.targetParticipantIDs,
        schedulingScope: input.schedulingScope,
        avoidancePresets: input.avoidancePresets,
        timeOrdering: input.timeOrdering,
        capacity: input.capacity
      )
    } catch {
      throw SchedulingSessionRepositoryError.invalidSession
    }
  }

  private func coordinatingSessionIndex(
    _ sessionID: UUID,
    actingUserID: UUID,
    currentUserID: UUID,
    sessions: [SchedulingSession]
  ) throws -> Int {
    guard actingUserID == currentUserID else {
      throw SchedulingSessionRepositoryError.permissionDenied
    }
    guard let index = sessions.firstIndex(where: { $0.id == sessionID }) else {
      throw SchedulingSessionRepositoryError.sessionNotFound(sessionID)
    }
    let session = sessions[index]
    guard session.creatorID == actingUserID else {
      throw SchedulingSessionRepositoryError.permissionDenied
    }
    guard session.status == .coordinating else {
      throw SchedulingSessionRepositoryError.sessionNotCoordinating(sessionID)
    }
    return index
  }

  private func validate(
    _ confirmation: SchedulingSessionConfirmation,
    for session: SchedulingSession,
    now: Date
  ) throws {
    guard confirmation.start.timeIntervalSinceReferenceDate.isFinite,
      confirmation.end.timeIntervalSinceReferenceDate.isFinite,
      confirmation.start < confirmation.end
    else {
      throw SchedulingSessionRepositoryError.invalidConfirmationInterval
    }
    guard
      calendar.isDate(
        confirmation.start,
        inSameDayAs: confirmation.end
      )
    else {
      throw SchedulingSessionRepositoryError.confirmationCrossesSeoulDate
    }
    let expectedDuration = TimeInterval(session.durationMinutes) * 60
    guard expectedDuration.isFinite else {
      throw SchedulingSessionRepositoryError.invalidSession
    }
    guard
      confirmation.end.timeIntervalSince(confirmation.start)
        == expectedDuration
    else {
      throw SchedulingSessionRepositoryError.confirmationDurationMismatch(
        expectedMinutes: session.durationMinutes
      )
    }

    let materializer = EventSchedulingScopeMaterializer(calendar: calendar)
    let materialization: EventSchedulingMaterialization
    do {
      materialization = try materializer.materialize(
        session.schedulingScope,
        evaluationNow: now
      )
    } catch EventSchedulingScopeError.deadlineExpired {
      throw SchedulingSessionRepositoryError.sessionDeadlineExpired(
        session.id
      )
    } catch {
      throw SchedulingSessionRepositoryError.invalidSession
    }
    guard confirmation.start == materializer.ceilTo30Minutes(confirmation.start),
      confirmation.end == materializer.ceilTo30Minutes(confirmation.end),
      confirmation.end <= session.schedulingScope.latestCandidateEnd,
      materialization.candidateRanges.contains(where: { range in
        range.interval.start <= confirmation.start
          && confirmation.end <= range.interval.end
      })
    else {
      throw SchedulingSessionRepositoryError.confirmationOutsideSchedulingScope
    }
  }

  private func validateAvailability(
    _ confirmation: SchedulingSessionConfirmation,
    session: SchedulingSession,
    snapshot: AppDomainSnapshot,
    now: Date
  ) throws {
    let schedules = try InMemoryScheduleRepository(
      currentUserID: snapshot.catalog.currentUser.id,
      schedules: snapshot.schedules,
      participantBusyIntervals: snapshot.participantBusyIntervals
    )
    let availability = try schedules.snapshotSynchronously(
      includingBusyIntervalsFor: Set(session.targetParticipantIDs)
    ).includingEvents(snapshot.events, excluding: session.rescheduleOf)
    let materialization = try EventSchedulingScopeMaterializer(calendar: calendar).materialize(
      session.schedulingScope, evaluationNow: now
    )
    let request = try EventSchedulingAdapter(calendar: calendar).feasibilityRequest(
      draft: EventCreationModel.resumedDraft(for: session),
      catalog: snapshot.catalog,
      creatorID: session.creatorID,
      requiresCreatorInTargetSet: session.rescheduleOf == nil,
      scheduleSnapshot: availability,
      materialization: materialization
    )
    let result = try SchedulingEngine().feasibleCandidates(for: request)
    guard result.selectableCandidates.contains(where: {
      $0.interval.start == confirmation.start && $0.interval.end == confirmation.end
    }) else {
      throw SchedulingSessionRepositoryError.availabilityChanged
    }
  }

  private func replacingSessions(
    _ sessions: [SchedulingSession],
    in snapshot: AppDomainSnapshot
  ) throws -> AppDomainSnapshot {
    try AppDomainSnapshot(
      catalog: snapshot.catalog,
      schedules: snapshot.schedules,
      participantBusyIntervals: snapshot.participantBusyIntervals,
      events: snapshot.events,
      schedulingSessions: sessions
    )
  }
}
