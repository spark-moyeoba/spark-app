import Foundation
import XCTest

@testable import Moyeoba

final class EventCreationTests: XCTestCase {
  @MainActor
  func testInvalidDraftFailsBeforeAvailabilitySnapshot() async {
    var draft = validDraft()
    draft.title = " \n "
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.input(.emptyTitle)))
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testAvailabilityFailureCanRetryWithoutCreatingEvent() async throws {
    let draft = validDraft()
    let missingParticipantID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs),
      snapshotErrors: [
        ScheduleRepositoryError.participantNotFound(missingParticipantID),
      ]
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .failed(.availabilityUnavailable))
    XCTAssertNil(model.recommendationResult)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(eventRepository.createCallCount, 0)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertNotNil(model.recommendationResult)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 2)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testSeoulDateValidationAcceptsSameDateAndRejectsCrossMidnight()
    async throws
  {
    let adapter = EventSchedulingAdapter()
    let rangeID = uuid(801)
    let sameDateDraft = validDraft(
      rangeID: rangeID,
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 10)
    )
    let scheduleSnapshot = snapshot(for: sameDateDraft.participantIDs)

    let request = try adapter.feasibilityRequest(
      draft: sameDateDraft,
      catalog: .standard,
      creatorID: DemoCatalog.standard.currentUser.id,
      scheduleSnapshot: scheduleSnapshot
    )

    XCTAssertEqual(request.candidateRanges.count, 1)
    XCTAssertEqual(
      request.candidateRanges[0].interval.start,
      sameDateDraft.candidateRanges[0].start
    )
    XCTAssertEqual(
      request.candidateRanges[0].interval.end,
      sameDateDraft.candidateRanges[0].end
    )

    var crossingDraft = sameDateDraft
    crossingDraft.candidateRanges = [
      EventCandidateRangeDraft(
        id: rangeID,
        start: seoulDate(day: 2, hour: 23, minute: 30),
        end: seoulDate(day: 3, hour: 0, minute: 30)
      )
    ]
    XCTAssertThrowsError(
      try adapter.feasibilityRequest(
        draft: crossingDraft,
        catalog: .standard,
        creatorID: DemoCatalog.standard.currentUser.id,
        scheduleSnapshot: scheduleSnapshot
      )
    ) { error in
      XCTAssertEqual(
        error as? EventCreationInputError,
        .candidateRangeCrossesSeoulDate(rangeID)
      )
    }

    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: scheduleSnapshot
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: crossingDraft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()

    XCTAssertEqual(
      model.phase,
      .failed(.input(.candidateRangeCrossesSeoulDate(rangeID)))
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 0)
  }

  func testWeekdayAndWeekendAvoidancePresetsUseExactSeoulWindows()
    throws
  {
    let adapter = EventSchedulingAdapter()
    let weekdayDraft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 20)
    )
    let weekdayCases: [(EventAvoidancePreset, Date, Date)] = [
      (
        .lunch,
        seoulDate(day: 2, hour: 12),
        seoulDate(day: 2, hour: 13, minute: 30)
      ),
      (
        .dinner,
        seoulDate(day: 2, hour: 18),
        seoulDate(day: 2, hour: 19, minute: 30)
      ),
      (
        .weekdayMorningCommute,
        seoulDate(day: 2, hour: 8),
        seoulDate(day: 2, hour: 9, minute: 30)
      ),
      (
        .weekdayEveningCommute,
        seoulDate(day: 2, hour: 17, minute: 30),
        seoulDate(day: 2, hour: 19, minute: 30)
      ),
    ]

    for (preset, expectedStart, expectedEnd) in weekdayCases {
      var draft = weekdayDraft
      draft.avoidancePresets = [preset]
      let interval = try XCTUnwrap(
        adapter.avoidanceIntervals(for: draft).onlyElement
      )
      XCTAssertEqual(interval.start, expectedStart, "Unexpected \(preset) start")
      XCTAssertEqual(interval.end, expectedEnd, "Unexpected \(preset) end")
    }

    var weekendDraft = validDraft(
      start: seoulDate(day: 7, hour: 9),
      end: seoulDate(day: 7, hour: 20)
    )
    weekendDraft.avoidancePresets = Set(EventAvoidancePreset.allCases)
    let weekendIntervals = adapter.avoidanceIntervals(for: weekendDraft)

    XCTAssertEqual(
      weekendIntervals.map(\.start),
      [
        seoulDate(day: 7, hour: 12),
        seoulDate(day: 7, hour: 18),
      ]
    )
    XCTAssertEqual(
      weekendIntervals.map(\.end),
      [
        seoulDate(day: 7, hour: 13, minute: 30),
        seoulDate(day: 7, hour: 19, minute: 30),
      ]
    )
  }

  func testLocalStartMinuteUsesSeoulTimeZone() {
    let utcCalendar = Calendar(identifier: .gregorian)
    let utcDate = utcCalendar.date(
      from: DateComponents(
        timeZone: TimeZone(secondsFromGMT: 0),
        year: 2026,
        month: 3,
        day: 2,
        hour: 15,
        minute: 40
      )
    )!

    XCTAssertEqual(EventSchedulingAdapter().localStartMinute(for: utcDate), 40)
  }

  @MainActor
  func testSchedulingEngineReportsDurationAndAlignmentBoundaries()
    async
  {
    var durationDraft = validDraft()
    durationDraft.durationMinutes = 45
    let durationScheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: durationDraft.participantIDs)
    )
    let durationEventRepository = EventCreationEventRepositorySpy()
    let durationModel = EventCreationModel(
      draft: durationDraft,
      catalog: .standard,
      scheduleRepository: durationScheduleRepository,
      eventRepository: durationEventRepository
    )

    await durationModel.findCandidates()

    XCTAssertEqual(
      durationModel.phase,
      .failed(.scheduling(.invalidDuration(minutes: 45)))
    )
    XCTAssertEqual(durationScheduleRepository.snapshotCallCount, 1)

    let rangeID = uuid(802)
    let alignmentDraft = validDraft(
      rangeID: rangeID,
      start: seoulDate(day: 2, hour: 9, minute: 10),
      end: seoulDate(day: 2, hour: 10, minute: 10)
    )
    let alignmentScheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: alignmentDraft.participantIDs)
    )
    let alignmentEventRepository = EventCreationEventRepositorySpy()
    let alignmentModel = EventCreationModel(
      draft: alignmentDraft,
      catalog: .standard,
      scheduleRepository: alignmentScheduleRepository,
      eventRepository: alignmentEventRepository
    )

    await alignmentModel.findCandidates()

    XCTAssertEqual(
      alignmentModel.phase,
      .failed(
        .scheduling(
          .unalignedCandidateRange(id: rangeID.uuidString.lowercased())
        )
      )
    )
    XCTAssertEqual(alignmentScheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(durationEventRepository.createCallCount, 0)
    XCTAssertEqual(alignmentEventRepository.createCallCount, 0)
  }

  @MainActor
  func testTopAndAllRecommendationsArePreservedAndPreferencesDoNotFilter()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 11),
      end: seoulDate(day: 2, hour: 14),
      durationMinutes: 30
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()

    let initialResult = try XCTUnwrap(model.recommendationResult)
    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(model.topCandidates, initialResult.topCandidates)
    XCTAssertEqual(model.allCandidates, initialResult.rankedCandidates)
    XCTAssertEqual(model.topCandidates.count, 3)
    XCTAssertEqual(model.allCandidates.count, 6)
    let initialIntervals = Set(
      model.allCandidates.map(\.candidate.interval)
    )

    draft.avoidancePresets = [.lunch]
    draft.timeOrdering = .later
    model.draft = draft
    await model.findCandidates()

    let preferredResult = try XCTUnwrap(model.recommendationResult)
    XCTAssertEqual(model.topCandidates, preferredResult.topCandidates)
    XCTAssertEqual(model.allCandidates, preferredResult.rankedCandidates)
    XCTAssertEqual(
      Set(model.allCandidates.map(\.candidate.interval)),
      initialIntervals
    )
    XCTAssertTrue(
      model.allCandidates.contains(where: { $0.avoidanceOverlapMinutes > 0 })
    )
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 2)
  }

  @MainActor
  func testMinimumParticipantsDoesNotRemoveFeasibleCandidates()
    async throws
  {
    var draft = validDraft(
      start: seoulDate(day: 2, hour: 10),
      end: seoulDate(day: 2, hour: 12),
      durationMinutes: 30
    )
    draft.minimumParticipants = draft.participantIDs.count
    let unavailableParticipantID = try XCTUnwrap(
      draft.participantIDs.first(where: {
        $0 != DemoCatalog.standard.currentUser.id
      })
    )
    let busyInterval = try BusyInterval(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 13)
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(
        for: draft.participantIDs,
        busyIntervalsByParticipantID: [unavailableParticipantID: [busyInterval]]
      )
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertTrue(
      model.allCandidates.allSatisfy {
        $0.candidate.availableParticipantCount < draft.minimumParticipants
      }
    )
  }

  @MainActor
  func testAbandonedRecommendationNeverCreatesEvent() async throws {
    let draft = validDraft()
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy()
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))
    model.draft.title = "다시 작성하는 모임"

    let created = await model.createSelectedEvent()

    XCTAssertNil(created)
    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.selectedCandidate)
    XCTAssertEqual(eventRepository.createCallCount, 0)
  }

  @MainActor
  func testFinalSelectionCreatesExactlyOnceAndSavesAllFields()
    async throws
  {
    let catalog = DemoCatalog.standard
    let draft = validDraft(
      start: seoulDate(day: 2, hour: 9),
      end: seoulDate(day: 2, hour: 11),
      durationMinutes: 60
    )
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventID = uuid(803)
    let eventRepository = EventCreationEventRepositorySpy(
      eventID: eventID,
      suspendsCreate: true
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()
    let selectedCandidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(selectedCandidate)

    let firstCreate = Task { @MainActor in
      await model.createSelectedEvent()
    }
    await eventRepository.waitUntilCreateIsPending()
    XCTAssertEqual(model.phase, .saving)

    var changedDraft = model.draft
    changedDraft.title = "저장 중 변경"
    model.draft = changedDraft

    XCTAssertEqual(model.draft, draft)

    let duplicateCreate = await model.createSelectedEvent()

    XCTAssertNil(duplicateCreate)
    XCTAssertEqual(eventRepository.createCallCount, 1)
    eventRepository.resumePendingCreate()
    let firstCreated = await firstCreate.value
    let created = try XCTUnwrap(firstCreated)

    XCTAssertEqual(eventRepository.createCallCount, 1)
    XCTAssertEqual(eventRepository.actingUserIDs, [catalog.currentUser.id])
    let input = try XCTUnwrap(eventRepository.inputs.onlyElement)
    XCTAssertEqual(input.groupID, draft.groupID)
    XCTAssertEqual(input.creatorID, catalog.currentUser.id)
    XCTAssertEqual(input.title, "새 모임")
    XCTAssertEqual(input.start, selectedCandidate.candidate.interval.start)
    XCTAssertEqual(input.end, selectedCandidate.candidate.interval.end)
    XCTAssertEqual(input.capacity, draft.capacity)
    XCTAssertEqual(input.participantIDs, draft.participantIDs)
    XCTAssertEqual(created.id, eventID)
    XCTAssertEqual(created.groupID, input.groupID)
    XCTAssertEqual(created.creatorID, input.creatorID)
    XCTAssertEqual(created.title, input.title)
    XCTAssertEqual(created.start, input.start)
    XCTAssertEqual(created.end, input.end)
    XCTAssertEqual(created.capacity, input.capacity)
    XCTAssertEqual(created.participants.map(\.userID), input.participantIDs)
    XCTAssertEqual(model.phase, .created(created))
  }

  @MainActor
  func testSaveFailureRetainsSelectionAndCanRetry() async throws {
    let draft = validDraft()
    let scheduleRepository = EventCreationScheduleRepositorySpy(
      snapshot: snapshot(for: draft.participantIDs)
    )
    let eventRepository = EventCreationEventRepositorySpy(
      createErrors: [EventCreationTestError.saveFailed]
    )
    let model = EventCreationModel(
      draft: draft,
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository
    )

    await model.findCandidates()
    let selectedCandidate = try XCTUnwrap(model.allCandidates.first)
    model.selectCandidate(selectedCandidate)

    let failedCreation = await model.createSelectedEvent()

    XCTAssertNil(failedCreation)
    XCTAssertEqual(model.phase, .failed(.creationUnavailable))
    XCTAssertEqual(model.selectedCandidate, selectedCandidate)
    XCTAssertNotNil(model.recommendationResult)
    XCTAssertEqual(eventRepository.createCallCount, 1)

    let retriedCreation = await model.createSelectedEvent()
    let created = try XCTUnwrap(retriedCreation)

    XCTAssertEqual(eventRepository.createCallCount, 2)
    XCTAssertEqual(eventRepository.inputs.count, 2)
    XCTAssertEqual(eventRepository.inputs.first, eventRepository.inputs.last)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
    XCTAssertEqual(model.phase, .created(created))
  }

  private func validDraft(
    rangeID: UUID? = nil,
    start: Date? = nil,
    end: Date? = nil,
    durationMinutes: Int = 60
  ) -> EventCreationDraft {
    let catalog = DemoCatalog.standard
    let participantIDs = catalog.groups[0].memberIDs
    return EventCreationDraft(
      title: "  새 모임  ",
      groupID: catalog.groups[0].id,
      participantIDs: participantIDs,
      requiredParticipantIDs: [catalog.currentUser.id],
      candidateRanges: [
        EventCandidateRangeDraft(
          id: rangeID ?? uuid(800),
          start: start ?? seoulDate(day: 2, hour: 9),
          end: end ?? seoulDate(day: 2, hour: 12)
        )
      ],
      durationMinutes: durationMinutes,
      capacity: participantIDs.count,
      minimumParticipants: 2,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  private func snapshot(
    for participantIDs: [UUID],
    busyIntervalsByParticipantID: [UUID: [BusyInterval]] = [:]
  ) -> ScheduleSnapshot {
    ScheduleSnapshot(
      currentUserID: DemoCatalog.standard.currentUser.id,
      currentUserSchedules: [],
      participantBusyIntervals: participantIDs.map { participantID in
        ParticipantBusyIntervals(
          participantID: participantID,
          intervals: busyIntervalsByParticipantID[participantID] ?? []
        )
      }
    )
  }

  private func seoulDate(
    day: Int,
    hour: Int,
    minute: Int = 0
  ) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(
      from: DateComponents(
        timeZone: calendar.timeZone,
        year: 2026,
        month: 3,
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
}

extension Collection {
  fileprivate var onlyElement: Element? {
    count == 1 ? first : nil
  }
}

private enum EventCreationTestError: Error {
  case saveFailed
  case unsupported
}

@MainActor
private final class EventCreationScheduleRepositorySpy: ScheduleRepository {
  private let snapshotValue: ScheduleSnapshot
  private var snapshotErrors: [Error]
  private(set) var snapshotCallCount = 0

  init(
    snapshot: ScheduleSnapshot,
    snapshotErrors: [Error] = []
  ) {
    snapshotValue = snapshot
    self.snapshotErrors = snapshotErrors
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID>
  ) async throws -> ScheduleSnapshot {
    snapshotCallCount += 1
    if !snapshotErrors.isEmpty {
      throw snapshotErrors.removeFirst()
    }
    return snapshotValue
  }

  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw EventCreationTestError.unsupported
  }

  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw EventCreationTestError.unsupported
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    throw EventCreationTestError.unsupported
  }
}

@MainActor
private final class EventCreationEventRepositorySpy: EventRepository {
  private let eventID: UUID
  private let suspendsCreate: Bool
  private var createErrors: [Error]
  private var pendingCreate: CheckedContinuation<Event, any Error>?
  private var createPendingWaiters: [CheckedContinuation<Void, Never>] = []
  private(set) var inputs: [EventCreationInput] = []
  private(set) var actingUserIDs: [UUID] = []

  init(
    eventID: UUID = UUID(
      uuidString: "00000000-0000-4000-8000-000000000899"
    )!,
    suspendsCreate: Bool = false,
    createErrors: [Error] = []
  ) {
    self.eventID = eventID
    self.suspendsCreate = suspendsCreate
    self.createErrors = createErrors
  }

  var createCallCount: Int {
    inputs.count
  }

  func snapshot() async throws -> EventSnapshot {
    throw EventCreationTestError.unsupported
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    inputs.append(input)
    actingUserIDs.append(actingUserID)
    if !createErrors.isEmpty {
      throw createErrors.removeFirst()
    }
    guard suspendsCreate else {
      return try makeEvent(from: input)
    }

    return try await withCheckedThrowingContinuation { continuation in
      pendingCreate = continuation
      let waiters = createPendingWaiters
      createPendingWaiters.removeAll()
      for waiter in waiters {
        waiter.resume()
      }
    }
  }

  func waitUntilCreateIsPending() async {
    guard pendingCreate == nil else { return }
    await withCheckedContinuation { continuation in
      createPendingWaiters.append(continuation)
    }
  }

  func resumePendingCreate() {
    guard let continuation = pendingCreate,
      let input = inputs.last
    else {
      return
    }
    pendingCreate = nil
    continuation.resume(with: Result { try makeEvent(from: input) })
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    throw EventCreationTestError.unsupported
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventCreationTestError.unsupported
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventCreationTestError.unsupported
  }

  private func makeEvent(from input: EventCreationInput) throws -> Event {
    try Event(
      id: eventID,
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      start: input.start,
      end: input.end,
      capacity: input.capacity,
      participants: input.participantIDs.map { participantID in
        EventParticipant(
          userID: participantID,
          status: participantID == input.creatorID ? .attending : .pending
        )
      }
    )
  }
}
