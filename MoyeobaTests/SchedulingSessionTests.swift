import Foundation
import XCTest

@testable import Moyeoba

final class SchedulingSessionTests: XCTestCase {
  @MainActor
  func testV2RoundTripPreservesEveryDurableSchedulingInput() throws {
    let base = try baseSnapshot()
    let input = sessionInput(
      scope: detailedScope(),
      avoidancePresets: [.lunch, .weekdayEveningCommute],
      timeOrdering: .later,
      capacity: 3
    )
    let session = try SchedulingSession(
      id: uuid(901),
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      durationMinutes: input.durationMinutes,
      attendancePolicy: input.attendancePolicy,
      targetParticipantIDs: input.targetParticipantIDs,
      schedulingScope: input.schedulingScope,
      avoidancePresets: input.avoidancePresets,
      timeOrdering: input.timeOrdering,
      capacity: input.capacity
    )
    let snapshot = try AppDomainSnapshot(
      catalog: base.catalog,
      schedules: base.schedules,
      participantBusyIntervals: base.participantBusyIntervals,
      events: base.events,
      schedulingSessions: [session]
    )
    let codec = AppSnapshotV2Codec()

    let first = try codec.encode(snapshot)
    let second = try codec.encode(snapshot)

    XCTAssertEqual(first, second)
    guard case .loaded(let reopenedSnapshot) = codec.decode(first) else {
      return XCTFail("Expected the V2 snapshot to reopen")
    }
    XCTAssertEqual(reopenedSnapshot, snapshot)
    let reopenedSession = try XCTUnwrap(
      reopenedSnapshot.schedulingSessions.first
    )
    let resumedDraft = EventCreationModel.resumedDraft(for: reopenedSession)
    XCTAssertEqual(resumedDraft.title, input.title)
    XCTAssertEqual(
      resumedDraft.participantIDs,
      reopenedSession.targetParticipantIDs
    )
    XCTAssertEqual(resumedDraft.schedulingScope, input.schedulingScope)
    XCTAssertEqual(resumedDraft.avoidancePresets, input.avoidancePresets)
    XCTAssertEqual(resumedDraft.timeOrdering, input.timeOrdering)
    XCTAssertEqual(resumedDraft.capacity, input.capacity)
    let payload = String(decoding: first, as: UTF8.self)
    XCTAssertTrue(payload.contains("\"sessions\":["))
    XCTAssertTrue(payload.contains("\"attendancePolicy\":\"everyone\""))
    XCTAssertTrue(payload.contains("\"timeOrdering\":\"later\""))
    XCTAssertFalse(payload.contains("evaluationNow"))
    XCTAssertFalse(payload.contains("notBefore"))
    XCTAssertFalse(payload.contains("candidateRanges"))
    XCTAssertFalse(payload.contains("recommendation"))
    XCTAssertFalse(payload.contains("selectedCandidate"))
  }

  func testV2SessionWireFailuresAreClassified() throws {
    let base = try baseSnapshot()
    let input = sessionInput()
    let session = try SchedulingSession(
      id: uuid(912),
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      durationMinutes: input.durationMinutes,
      attendancePolicy: input.attendancePolicy,
      targetParticipantIDs: input.targetParticipantIDs,
      schedulingScope: input.schedulingScope,
      avoidancePresets: input.avoidancePresets,
      timeOrdering: input.timeOrdering,
      capacity: input.capacity
    )
    let snapshot = try AppDomainSnapshot(
      catalog: base.catalog,
      schedules: base.schedules,
      participantBusyIntervals: base.participantBusyIntervals,
      events: base.events,
      schedulingSessions: [session]
    )
    let codec = AppSnapshotV2Codec()
    let data = try codec.encode(snapshot)
    let canonicalRoot = try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )

    var missingSessions = canonicalRoot
    missingSessions.removeValue(forKey: "sessions")
    XCTAssertEqual(
      codec.decode(try jsonData(missingSessions)),
      .corrupt(.malformedRecord)
    )

    var unknownPolicy = canonicalRoot
    var sessions = try XCTUnwrap(
      unknownPolicy["sessions"] as? [[String: Any]]
    )
    sessions[0]["attendancePolicy"] = "requiredPeople"
    unknownPolicy["sessions"] = sessions
    XCTAssertEqual(
      codec.decode(try jsonData(unknownPolicy)),
      .corrupt(.malformedRecord)
    )

    var incompleteConfirmation = canonicalRoot
    sessions = try XCTUnwrap(
      incompleteConfirmation["sessions"] as? [[String: Any]]
    )
    sessions[0]["status"] = "confirmed"
    incompleteConfirmation["sessions"] = sessions
    XCTAssertEqual(
      codec.decode(try jsonData(incompleteConfirmation)),
      .corrupt(.malformedRecord)
    )

    var foreignTarget = canonicalRoot
    sessions = try XCTUnwrap(
      foreignTarget["sessions"] as? [[String: Any]]
    )
    sessions[0]["targetParticipantIDs"] = [
      "ffffffff-ffff-4fff-8fff-ffffffffffff"
    ]
    foreignTarget["sessions"] = sessions
    XCTAssertEqual(
      codec.decode(try jsonData(foreignTarget)),
      .corrupt(.domainInvalid)
    )
  }

  func testResumeKeepsAbsoluteDeadlineAndClipsPastSeoulDays() throws {
    let materializer = EventSchedulingScopeMaterializer()
    let createdAt = seoulDate(day: 13, hour: 10)
    let resumedAt = seoulDate(day: 14, hour: 9, minute: 10)
    var scope = materializer.defaultScope(capturedNow: createdAt)
    scope.availabilityOverrides = [
      EventAvailabilityOverride(
        cellStart: seoulDate(day: 13, hour: 11),
        status: .unavailable
      ),
      EventAvailabilityOverride(
        cellStart: seoulDate(day: 14, hour: 10),
        status: .available
      ),
    ]

    let result = try materializer.materialize(
      scope,
      evaluationNow: resumedAt
    )

    XCTAssertEqual(scope.searchStartDay, seoulDate(day: 13, hour: 0))
    XCTAssertEqual(scope.latestCandidateEnd, seoulDate(day: 15, hour: 18))
    XCTAssertEqual(result.searchStartDay, scope.searchStartDay)
    XCTAssertEqual(
      result.candidateRanges.map {
        MoyeobaTime.seoulCalendar().startOfDay(for: $0.interval.start)
      },
      [seoulDate(day: 14, hour: 0), seoulDate(day: 15, hour: 0)]
    )
    XCTAssertEqual(
      result.candidateRanges.first?.interval.start,
      seoulDate(day: 14, hour: 9, minute: 30)
    )
    XCTAssertEqual(
      result.availabilityOverrides.map(\.start),
      [seoulDate(day: 14, hour: 10)]
    )
    XCTAssertEqual(scope.availabilityOverrides.count, 2)
  }

  func testExpiredDeadlineIsTypedAndRefreshIsExplicit() throws {
    let materializer = EventSchedulingScopeMaterializer()
    let createdAt = seoulDate(day: 13, hour: 10)
    let scope = materializer.defaultScope(capturedNow: createdAt)
    let expiredAt = seoulDate(day: 15, hour: 18)

    XCTAssertThrowsError(
      try materializer.materialize(scope, evaluationNow: expiredAt)
    ) {
      XCTAssertEqual($0 as? EventSchedulingScopeError, .deadlineExpired)
    }

    let refreshed = materializer.refreshingForToday(scope, now: expiredAt)
    XCTAssertEqual(refreshed.searchStartDay, seoulDate(day: 15, hour: 0))
    XCTAssertEqual(refreshed.latestCandidateEnd, seoulDate(day: 17, hour: 18))
  }

  @MainActor
  func testSameDayExpiredCustomDeadlineRequiresExplicitNewDeadline() throws {
    let initial = try baseSnapshot()
    let createdAt = seoulDate(day: 13, hour: 10)
    let expiredAt = seoulDate(day: 13, hour: 18)
    let createdClock = AppClock.fixed(createdAt)
    let store = LocalAppStore(snapshot: initial)
    var draft = EventCreationModel.defaultDraft(
      catalog: initial.catalog,
      clock: createdClock
    )
    draft.title = "같은 날 만료되는 일정"
    draft.schedulingScope.preset = .custom
    draft.schedulingScope.latestCandidateEnd = expiredAt
    let model = EventCreationModel(
      draft: draft,
      catalog: initial.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store),
      clock: .fixed(expiredAt)
    )

    XCTAssertFalse(model.isSearchStartDayStale)
    XCTAssertThrowsError(
      try EventSchedulingScopeMaterializer().materialize(
        model.draft.schedulingScope,
        evaluationNow: expiredAt
      )
    ) {
      XCTAssertEqual($0 as? EventSchedulingScopeError, .deadlineExpired)
    }

    model.setCustomLatestCandidateEnd(seoulDate(day: 14, hour: 18))

    XCTAssertNoThrow(
      try EventSchedulingScopeMaterializer().materialize(
        model.draft.schedulingScope,
        evaluationNow: expiredAt
      )
    )
  }

  @MainActor
  func testCreateAndConfirmCommitsEventAndSessionAtomically() async throws {
    let initial = try baseSnapshot()
    let persistence = SessionPersistenceSpy()
    let sessionID = uuid(902)
    let eventID = uuid(903)
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      eventUUIDGenerator: .deterministic([eventID]),
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let repository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let session = try await repository.create(
      sessionInput(),
      actingUserID: initial.catalog.currentUser.id
    )

    let event = try await repository.confirm(
      sessionID: session.id,
      confirmation: SchedulingSessionConfirmation(
        start: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400),
        end: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400 + 3_600)
      ),
      actingUserID: initial.catalog.currentUser.id
    )

    XCTAssertEqual(event.id, eventID)
    XCTAssertEqual(
      event.participants,
      [
        EventParticipant(
          userID: initial.catalog.currentUser.id,
          status: .attending
        )
      ]
    )
    XCTAssertEqual(store.revision, 2)
    XCTAssertEqual(persistence.replacements.count, 2)
    XCTAssertEqual(store.committedSnapshot.events.last, event)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .confirmed(eventID: eventID)
    )

    let groupModel = GroupDetailModel(
      groupID: initial.catalog.groups[0].id,
      eventRepository: PersistentEventRepository(
        store: store,
        clock: .fixed(MoyeobaTime.testReferenceDate)
      ),
      schedulingSessionRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await groupModel.reload()
    guard case .loaded(let groupSnapshot) = groupModel.phase else {
      return XCTFail("Expected the confirmed group snapshot")
    }
    XCTAssertTrue(groupSnapshot.coordinatingSessions.isEmpty)
    XCTAssertTrue(groupSnapshot.events.contains(where: { $0.id == eventID }))
  }

  @MainActor
  func testSchedulingFlowPersistsBeforeRecommendationAndConfirmsThroughSession()
    async throws
  {
    let initial = try baseSnapshot()
    let sessionID = uuid(909)
    let eventID = uuid(910)
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let store = LocalAppStore(
      snapshot: initial,
      eventUUIDGenerator: .deterministic([eventID]),
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let scheduleRepository = PersistentScheduleRepository(store: store)
    let eventRepository = PersistentEventRepository(store: store, clock: clock)
    let sessionRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: clock
    )
    var draft = EventCreationModel.defaultDraft(
      catalog: initial.catalog,
      clock: clock
    )
    draft.title = "앱 재실행 후 이어갈 일정"
    let model = EventCreationModel(
      draft: draft,
      catalog: initial.catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      schedulingSessionRepository: sessionRepository,
      clock: clock
    )

    await model.findCandidates()

    XCTAssertEqual(model.schedulingSessionID, sessionID)
    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(store.committedSnapshot.events, initial.events)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .coordinating
    )

    model.returnToEditing()
    var updatedDraft = model.draft
    updatedDraft.title = "수정해 이어갈 일정"
    updatedDraft.avoidancePresets = [.lunch]
    updatedDraft.timeOrdering = .later
    model.draft = updatedDraft
    await model.findCandidates()

    XCTAssertEqual(store.committedSnapshot.schedulingSessions.count, 1)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.id,
      sessionID
    )
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.title,
      "수정해 이어갈 일정"
    )
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.avoidancePresets,
      [.lunch]
    )
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.timeOrdering,
      .later
    )

    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    let savedEvent = await model.saveSelectedEvent()
    let event = try XCTUnwrap(savedEvent)

    XCTAssertEqual(event.id, eventID)
    XCTAssertEqual(event.title, "수정해 이어갈 일정")
    XCTAssertEqual(store.committedSnapshot.events.count, initial.events.count + 1)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .confirmed(eventID: eventID)
    )
  }

  @MainActor
  func testSchedulingFlowReportsSessionPersistenceFailureBeforeRecommendation()
    async throws
  {
    let initial = try baseSnapshot()
    let persistence = SessionPersistenceSpy()
    persistence.replaceError = AppSnapshotCommitError.atomicReplace
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      schedulingSessionUUIDGenerator: .deterministic([uuid(914)])
    )
    var draft = EventCreationModel.defaultDraft(
      catalog: initial.catalog,
      clock: clock
    )
    draft.title = "저장 실패 일정"
    let model = EventCreationModel(
      draft: draft,
      catalog: initial.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      schedulingSessionRepository: PersistentSchedulingSessionRepository(
        store: store,
        clock: clock
      ),
      clock: clock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.creationUnavailable))
    XCTAssertNil(model.recommendationResult)
    XCTAssertEqual(store.committedSnapshot, initial)
    XCTAssertEqual(store.revision, 0)

    persistence.replaceError = nil
    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(model.schedulingSessionID, uuid(914))
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.map(\.id),
      [
        uuid(914)
      ])
    XCTAssertEqual(store.revision, 1)
  }

  @MainActor
  func testConfirmPersistenceFailurePreservesRootRevisionAndEventID()
    async throws
  {
    let initial = try baseSnapshot()
    let persistence = SessionPersistenceSpy()
    let sessionID = uuid(904)
    let eventID = uuid(905)
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      eventUUIDGenerator: .deterministic([eventID]),
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let repository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    _ = try await repository.create(
      sessionInput(),
      actingUserID: initial.catalog.currentUser.id
    )
    let before = store.committedSnapshot
    let beforeRevision = store.revision
    persistence.replaceError = AppSnapshotCommitError.atomicReplace
    let confirmation = SchedulingSessionConfirmation(
      start: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400),
      end: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400 + 3_600)
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.confirm(
        sessionID: sessionID,
        confirmation: confirmation,
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .atomicReplace)
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)

    persistence.replaceError = nil
    let event = try await repository.confirm(
      sessionID: sessionID,
      confirmation: confirmation,
      actingUserID: initial.catalog.currentUser.id
    )
    XCTAssertEqual(event.id, eventID)
  }

  @MainActor
  func testRescheduleConfirmationUpdatesExistingEventAndSessionTogether()
    async throws
  {
    let initial = try baseSnapshot()
    let event = try XCTUnwrap(initial.events.first)
    let sessionID = uuid(906)
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let repository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let targetIDs = event.participants.compactMap {
      $0.status == .attending ? $0.userID : nil
    }
    let input = sessionInput(
      rescheduleOf: event.id,
      targetParticipantIDs: targetIDs,
      capacity: event.capacity
    )
    _ = try await repository.create(
      input,
      actingUserID: initial.catalog.currentUser.id
    )
    let newStart = MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400)
    let newEnd = newStart.addingTimeInterval(3_600)

    let updated = try await repository.confirm(
      sessionID: sessionID,
      confirmation: SchedulingSessionConfirmation(
        start: newStart,
        end: newEnd
      ),
      actingUserID: initial.catalog.currentUser.id
    )

    XCTAssertEqual(updated.id, event.id)
    XCTAssertEqual(updated.start, newStart)
    XCTAssertEqual(updated.end, newEnd)
    XCTAssertEqual(store.committedSnapshot.events.count, initial.events.count)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .confirmed(eventID: event.id)
    )
  }

  @MainActor
  func testRepositoryGuardsPolicyAndCrossDateBeforeChangingRoot()
    async throws
  {
    let initial = try baseSnapshot()
    let memberID = initial.catalog.groups[0].members.first(where: {
      $0.role == .member
    })!.userID
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([uuid(911)])
    )
    let repository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    var invalidPolicyInput = sessionInput(targetParticipantIDs: [memberID])
    invalidPolicyInput = SchedulingSessionInput(
      groupID: invalidPolicyInput.groupID,
      creatorID: invalidPolicyInput.creatorID,
      title: invalidPolicyInput.title,
      rescheduleOf: invalidPolicyInput.rescheduleOf,
      durationMinutes: invalidPolicyInput.durationMinutes,
      attendancePolicy: .allOrganizers,
      targetParticipantIDs: invalidPolicyInput.targetParticipantIDs,
      schedulingScope: invalidPolicyInput.schedulingScope,
      avoidancePresets: invalidPolicyInput.avoidancePresets,
      timeOrdering: invalidPolicyInput.timeOrdering,
      capacity: invalidPolicyInput.capacity
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        invalidPolicyInput,
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .noTargetOrganizer
      )
    }
    XCTAssertEqual(store.revision, 0)

    _ = try await repository.create(
      sessionInput(),
      actingUserID: initial.catalog.currentUser.id
    )
    let before = store.committedSnapshot
    let beforeRevision = store.revision
    await XCTAssertThrowsErrorAsync(
      try await repository.confirm(
        sessionID: uuid(911),
        confirmation: SchedulingSessionConfirmation(
          start: seoulDate(day: 14, hour: 23, minute: 30),
          end: seoulDate(day: 15, hour: 0)
        ),
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .confirmationCrossesSeoulDate
      )
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)

    await XCTAssertThrowsErrorAsync(
      try await repository.confirm(
        sessionID: uuid(911),
        confirmation: SchedulingSessionConfirmation(
          start: MoyeobaTime.testReferenceDate.addingTimeInterval(86_400),
          end: MoyeobaTime.testReferenceDate.addingTimeInterval(
            86_400 + 1_800
          )
        ),
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .confirmationDurationMismatch(expectedMinutes: 60)
      )
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)

    await XCTAssertThrowsErrorAsync(
      try await repository.confirm(
        sessionID: uuid(911),
        confirmation: SchedulingSessionConfirmation(
          start: MoyeobaTime.testReferenceDate.addingTimeInterval(-3_600),
          end: MoyeobaTime.testReferenceDate
        ),
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .confirmationOutsideSchedulingScope
      )
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)

    let expiredRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(
        store.committedSnapshot.schedulingSessions[0]
          .schedulingScope.latestCandidateEnd
      )
    )
    await XCTAssertThrowsErrorAsync(
      try await expiredRepository.confirm(
        sessionID: uuid(911),
        confirmation: SchedulingSessionConfirmation(
          start: MoyeobaTime.testReferenceDate.addingTimeInterval(86_400),
          end: MoyeobaTime.testReferenceDate.addingTimeInterval(
            86_400 + 3_600
          )
        ),
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .sessionDeadlineExpired(uuid(911))
      )
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)
  }

  @MainActor
  func testNoCandidatesBaselineCancelsDurableRescheduleSession() async throws {
    let initial = try baseSnapshot()
    let event = try XCTUnwrap(initial.events.first)
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let sessionID = uuid(915)
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let sessionRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: clock
    )
    var draft = EventCreationModel.rescheduleDraft(
      for: event,
      catalog: initial.catalog,
      clock: clock
    )
    let eventDay = MoyeobaTime.seoulCalendar().startOfDay(for: event.start)
    draft.schedulingScope = EventSchedulingScope(
      searchStartDay: eventDay,
      preset: .custom,
      latestCandidateEnd: event.end,
      rangeOverrides: [
        EventCandidateDayOverride(day: eventDay, ranges: [])
      ],
      availabilityOverrides: []
    )
    let model = EventCreationModel(
      draft: draft,
      operation: .reschedule(event),
      catalog: initial.catalog,
      scheduleRepository: PersistentScheduleRepository(store: store),
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      schedulingSessionRepository: sessionRepository,
      clock: clock
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .noCandidates([.noCandidateRanges]))
    XCTAssertEqual(model.schedulingSessionID, sessionID)
    model.selectBaseline()
    let completed = await model.saveSelectedEvent()

    XCTAssertEqual(completed, event)
    XCTAssertEqual(model.phase, .created(event))
    XCTAssertEqual(store.committedSnapshot.events, initial.events)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .cancelled
    )
  }

  @MainActor
  func testRescheduleSessionIsUniqueAndEventCancellationTerminatesItAtomically()
    async throws
  {
    let initial = try baseSnapshot()
    let event = try XCTUnwrap(initial.events.first)
    let persistence = SessionPersistenceSpy()
    let firstSessionID = uuid(916)
    let secondSessionID = uuid(917)
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      schedulingSessionUUIDGenerator: .deterministic([
        firstSessionID, secondSessionID,
      ])
    )
    let sessionRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: clock
    )
    let input = sessionInput(rescheduleOf: event.id)
    let first = try await sessionRepository.create(
      input,
      actingUserID: initial.catalog.currentUser.id
    )
    let afterCreate = store.committedSnapshot
    let afterCreateRevision = store.revision

    await XCTAssertThrowsErrorAsync(
      try await sessionRepository.create(
        input,
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .coordinatingRescheduleSessionAlreadyExists(
          eventID: event.id,
          sessionID: first.id
        )
      )
    }
    XCTAssertEqual(store.committedSnapshot, afterCreate)
    XCTAssertEqual(store.revision, afterCreateRevision)

    let duplicate = try SchedulingSession(
      id: secondSessionID,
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
    XCTAssertThrowsError(
      try AppDomainSnapshot(
        catalog: initial.catalog,
        schedules: initial.schedules,
        participantBusyIntervals: initial.participantBusyIntervals,
        events: initial.events,
        schedulingSessions: [first, duplicate]
      )
    ) {
      XCTAssertEqual(
        $0 as? AppDomainSnapshotValidationError,
        .duplicateCoordinatingRescheduleSession(event.id)
      )
    }

    let eventRepository = PersistentEventRepository(store: store, clock: clock)
    persistence.replaceError = AppSnapshotCommitError.atomicReplace
    await XCTAssertThrowsErrorAsync(
      try await eventRepository.cancel(
        eventID: event.id,
        actingUserID: initial.catalog.currentUser.id
      )
    )
    XCTAssertEqual(store.committedSnapshot, afterCreate)
    XCTAssertEqual(store.revision, afterCreateRevision)

    persistence.replaceError = nil
    let cancelledEvent = try await eventRepository.cancel(
      eventID: event.id,
      actingUserID: initial.catalog.currentUser.id
    )

    XCTAssertEqual(cancelledEvent.lifecycle, .cancelled)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .cancelled
    )
    XCTAssertEqual(store.revision, afterCreateRevision + 1)
  }

  @MainActor
  func testPastRescheduleTargetIsTypedAndGroupDetailDisablesResume()
    async throws
  {
    let initial = try baseSnapshot()
    let event = try XCTUnwrap(initial.events.first)
    let sessionID = uuid(918)
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let activeRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    _ = try await activeRepository.create(
      sessionInput(rescheduleOf: event.id),
      actingUserID: initial.catalog.currentUser.id
    )
    let later = event.start.addingTimeInterval(1)
    let expiredRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(later)
    )
    let before = store.committedSnapshot
    let beforeRevision = store.revision

    await XCTAssertThrowsErrorAsync(
      try await expiredRepository.confirm(
        sessionID: sessionID,
        confirmation: SchedulingSessionConfirmation(
          start: event.start.addingTimeInterval(1_800),
          end: event.end.addingTimeInterval(1_800)
        ),
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .rescheduleEventNotUpcoming(event.id)
      )
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, beforeRevision)

    let groupModel = GroupDetailModel(
      groupID: event.groupID,
      eventRepository: PersistentEventRepository(
        store: store,
        clock: .fixed(later)
      ),
      schedulingSessionRepository: expiredRepository,
      clock: .fixed(later)
    )
    await groupModel.reload()
    guard case .loaded(let snapshot) = groupModel.phase else {
      return XCTFail("Expected the group snapshot")
    }
    XCTAssertEqual(
      snapshot.coordinatingSessions.first?.state,
      .rescheduleTargetUnavailable
    )
  }

  @MainActor
  func testSessionOwnerCannotActThroughAnotherCurrentUserContext()
    async throws
  {
    let initial = try baseSnapshot()
    let group = initial.catalog.groups[0]
    let otherMemberID = try XCTUnwrap(
      group.memberIDs.first(where: { $0 != initial.catalog.currentUser.id })
    )
    let sessionID = uuid(913)
    let session = try SchedulingSession(
      id: sessionID,
      groupID: group.id,
      creatorID: otherMemberID,
      title: "다른 구성원의 세션",
      durationMinutes: 60,
      attendancePolicy: .everyone,
      targetParticipantIDs: [otherMemberID],
      schedulingScope: EventSchedulingScopeMaterializer().defaultScope(
        capturedNow: MoyeobaTime.testReferenceDate
      ),
      avoidancePresets: [],
      timeOrdering: .standard,
      capacity: nil
    )
    let snapshot = try AppDomainSnapshot(
      catalog: initial.catalog,
      schedules: initial.schedules,
      participantBusyIntervals: initial.participantBusyIntervals,
      events: initial.events,
      schedulingSessions: [session]
    )
    let store = LocalAppStore(snapshot: snapshot)
    let repository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.cancel(
        sessionID: sessionID,
        actingUserID: otherMemberID
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingSessionRepositoryError,
        .permissionDenied
      )
    }
    XCTAssertEqual(store.committedSnapshot, snapshot)
    XCTAssertEqual(store.revision, 0)
  }

  @MainActor
  func testGroupDetailShowsOnlyCoordinatingSessionsAndCancellationHidesIt()
    async throws
  {
    let initial = try baseSnapshot()
    let sessionID = uuid(907)
    let store = LocalAppStore(
      snapshot: initial,
      schedulingSessionUUIDGenerator: .deterministic([sessionID])
    )
    let sessionRepository = PersistentSchedulingSessionRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let eventRepository = PersistentEventRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    _ = try await sessionRepository.create(
      sessionInput(),
      actingUserID: initial.catalog.currentUser.id
    )
    let model = GroupDetailModel(
      groupID: initial.catalog.groups[0].id,
      eventRepository: eventRepository,
      schedulingSessionRepository: sessionRepository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    guard case .loaded(let before) = model.phase else {
      return XCTFail("Expected a loaded group snapshot")
    }
    XCTAssertEqual(before.coordinatingSessions.map(\.id), [sessionID])

    let cancelled = await model.cancel(
      sessionID: sessionID,
      actingUserID: initial.catalog.currentUser.id
    )
    XCTAssertTrue(cancelled)
    guard case .loaded(let after) = model.phase else {
      return XCTFail("Expected a reloaded group snapshot")
    }
    XCTAssertTrue(after.coordinatingSessions.isEmpty)
    XCTAssertEqual(
      store.committedSnapshot.schedulingSessions.first?.status,
      .cancelled
    )
  }

  @MainActor
  func testGroupDetailOrdersUpcomingActiveEventsBeforeHistory() async throws {
    let initial = try baseSnapshot()
    let upcoming = try XCTUnwrap(initial.events.first)
    let currentUserID = initial.catalog.currentUser.id
    let past = try Event(
      id: uuid(919),
      groupID: upcoming.groupID,
      creatorID: currentUserID,
      title: "지난 활동",
      start: MoyeobaTime.testReferenceDate.addingTimeInterval(-7_200),
      end: MoyeobaTime.testReferenceDate.addingTimeInterval(-3_600),
      participants: [
        EventParticipant(userID: currentUserID, status: .attending)
      ]
    )
    let cancelledFuture = try Event(
      id: uuid(920),
      groupID: upcoming.groupID,
      creatorID: currentUserID,
      lifecycle: .cancelled,
      title: "취소된 미래 활동",
      start: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400),
      end: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86_400 + 3_600),
      participants: [
        EventParticipant(userID: currentUserID, status: .attending)
      ]
    )
    let snapshot = try AppDomainSnapshot(
      catalog: initial.catalog,
      schedules: initial.schedules,
      participantBusyIntervals: initial.participantBusyIntervals,
      events: [past, cancelledFuture, upcoming]
    )
    let store = LocalAppStore(snapshot: snapshot)
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let model = GroupDetailModel(
      groupID: upcoming.groupID,
      eventRepository: PersistentEventRepository(store: store, clock: clock),
      schedulingSessionRepository: PersistentSchedulingSessionRepository(
        store: store,
        clock: clock
      ),
      clock: clock
    )

    await model.reload()

    guard case .loaded(let loaded) = model.phase else {
      return XCTFail("Expected a loaded group snapshot")
    }
    XCTAssertEqual(
      loaded.events.map(\.id),
      [upcoming.id, cancelledFuture.id, past.id]
    )
  }

  @MainActor
  func testConfirmationRejectsNewBusyAtomicallyAndCanRecover() async throws {
    let initial = try baseSnapshot()
    let actor = initial.catalog.currentUser.id
    let store = LocalAppStore(snapshot: initial,
      scheduleUUIDGenerator: .deterministic([uuid(980)]),
      eventUUIDGenerator: .deterministic([uuid(981)]),
      schedulingSessionUUIDGenerator: .deterministic([uuid(982)]))
    let sessions = PersistentSchedulingSessionRepository(store: store, clock: .fixed(MoyeobaTime.testReferenceDate))
    let schedules = PersistentScheduleRepository(store: store)
    let session = try await sessions.create(sessionInput(), actingUserID: actor)
    let start = MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 86400)
    let end = start.addingTimeInterval(3600)
    let busy = try await schedules.create(.init(title: "새 일정", start: start, end: end), actingUserID: actor)
    let before = store.committedSnapshot
    let revision = store.revision
    do {
      _ = try await sessions.confirm(sessionID: session.id, confirmation: .init(start: start, end: end), actingUserID: actor)
      XCTFail("A candidate overlapping freshly saved busy must be rejected")
    } catch {
      XCTAssertEqual(error as? SchedulingSessionRepositoryError, .availabilityChanged)
    }
    XCTAssertEqual(store.committedSnapshot, before)
    XCTAssertEqual(store.revision, revision)
    try await schedules.delete(id: busy.id, actingUserID: actor)
    let event = try await sessions.confirm(sessionID: session.id, confirmation: .init(start: start, end: end), actingUserID: actor)
    let availability = try await schedules.snapshot(includingBusyIntervalsFor: [actor])
    let derived = availability.includingEvents([event])
    XCTAssertTrue(derived.participantBusyIntervals[0].intervals.contains(try BusyInterval(start: start, end: end)))
    XCTAssertEqual(availability.includingEvents([event], excluding: event.id), availability)
    let events = PersistentEventRepository(store: store, clock: .fixed(MoyeobaTime.testReferenceDate))
    _ = try await events.cancel(eventID: event.id, actingUserID: actor)
    XCTAssertEqual(availability.includingEvents(store.committedSnapshot.events.filter { $0.id == event.id }), availability)
  }

  private func baseSnapshot() throws -> AppDomainSnapshot {
    let scenario = DemoScenarios.standard
    return try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events
    )
  }

  private func sessionInput(
    rescheduleOf: UUID? = nil,
    targetParticipantIDs: [UUID]? = nil,
    scope: EventSchedulingScope? = nil,
    avoidancePresets: Set<EventAvoidancePreset> = [],
    timeOrdering: EventTimeOrdering = .standard,
    capacity: Int? = nil
  ) -> SchedulingSessionInput {
    let catalog = DemoCatalog.standard
    return SchedulingSessionInput(
      groupID: catalog.groups[0].id,
      creatorID: catalog.currentUser.id,
      title: "재개할 일정",
      rescheduleOf: rescheduleOf,
      durationMinutes: 60,
      attendancePolicy: .everyone,
      targetParticipantIDs:
        targetParticipantIDs ?? catalog.groups[0].memberIDs,
      schedulingScope: scope
        ?? EventSchedulingScopeMaterializer().defaultScope(
          capturedNow: MoyeobaTime.testReferenceDate
        ),
      avoidancePresets: avoidancePresets,
      timeOrdering: timeOrdering,
      capacity: capacity
    )
  }

  private func detailedScope() -> EventSchedulingScope {
    let calendar = MoyeobaTime.seoulCalendar()
    let startDay = calendar.startOfDay(for: MoyeobaTime.testReferenceDate)
    let rangeStart = startDay.addingTimeInterval(10 * 3_600)
    let rangeEnd = startDay.addingTimeInterval(16 * 3_600)
    return EventSchedulingScope(
      searchStartDay: startDay,
      preset: .custom,
      latestCandidateEnd: rangeEnd,
      rangeOverrides: [
        EventCandidateDayOverride(
          day: startDay,
          ranges: [
            EventCandidateRangeDraft(
              id: uuid(908),
              start: rangeStart,
              end: rangeEnd
            )
          ]
        )
      ],
      availabilityOverrides: [
        EventAvailabilityOverride(
          cellStart: rangeStart,
          status: .available
        ),
        EventAvailabilityOverride(
          cellStart: rangeStart.addingTimeInterval(1_800),
          status: .unavailable
        ),
      ]
    )
  }

  private func seoulDate(
    year: Int = 2026,
    month: Int = 8,
    day: Int,
    hour: Int,
    minute: Int = 0
  ) -> Date {
    MoyeobaTime.seoulCalendar().date(
      from: DateComponents(
        year: year,
        month: month,
        day: day,
        hour: hour,
        minute: minute
      )
    )!
  }

  private func uuid(_ suffix: Int) -> UUID {
    UUID(
      uuidString: String(
        format: "00000000-0000-4000-8000-%012d",
        suffix
      )
    )!
  }

  private func jsonData(_ object: [String: Any]) throws -> Data {
    try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
  }
}

private final class SessionPersistenceSpy: AppSnapshotPersistence {
  var replacements: [AppDomainSnapshot] = []
  var replaceError: (any Error)?

  func load() -> AppSnapshotLoadOutcome { .missing }

  func replace(with snapshot: AppDomainSnapshot) throws {
    if let replaceError { throw replaceError }
    replacements.append(snapshot)
  }
}
