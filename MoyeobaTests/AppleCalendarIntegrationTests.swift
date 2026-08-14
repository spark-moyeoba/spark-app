import Foundation
import SchedulingEngine
import XCTest

@testable import Moyeoba

final class AppleCalendarIntegrationTests: XCTestCase {
  func testQueryPlannerExpandsSortsAndMergesOverlappingOrTouchingRanges() {
    let input = [
      interval(hour: 14, endHour: 15),
      interval(hour: 11, endHour: 12),
      interval(hour: 9, endHour: 10),
      interval(hour: 10, minute: 30, endHour: 11),
    ]

    let ranges = AppleCalendarQueryPlanner.queryRanges(for: input)

    XCTAssertEqual(ranges.count, 2)
    XCTAssertEqual(ranges[0].start, date(hour: 8, minute: 30))
    XCTAssertEqual(ranges[0].end, date(hour: 12, minute: 30))
    XCTAssertEqual(ranges[1].start, date(hour: 13, minute: 30))
    XCTAssertEqual(ranges[1].end, date(hour: 15, minute: 30))
  }

  func testProjectionExcludesFreeAndCancelledButKeepsEveryOtherAvailability()
    throws
  {
    let query = try XCTUnwrap(
      AppleCalendarQueryRange(
        start: date(hour: 8),
        end: date(hour: 18)
      )
    )
    let events = [
      projection(hour: 8, availability: .free),
      projection(hour: 9, isCancelled: true, availability: .busy),
      projection(hour: 10, availability: .tentative),
      projection(hour: 12, availability: .busy),
      projection(hour: 14, availability: .unavailable),
      projection(hour: 16, availability: .notSupported),
    ]

    let busy = AppleCalendarBusyProjectionAdapter.busyIntervals(
      from: events,
      clippedTo: query
    )

    XCTAssertEqual(
      busy.map(\.start),
      [
        date(hour: 10), date(hour: 12), date(hour: 14), date(hour: 16),
      ])
    XCTAssertEqual(
      busy.map(\.end),
      [
        date(hour: 11), date(hour: 13), date(hour: 15), date(hour: 17),
      ])
  }

  func testProjectionClipsAllDayRecurringAndCrossMidnightInstancesWithoutBuffer()
    throws
  {
    let query = try XCTUnwrap(
      AppleCalendarQueryRange(
        start: date(hour: 8, minute: 30),
        end: date(hour: 18, minute: 30)
      )
    )
    let allDayInstance = AppleCalendarEventProjection(
      start: date(day: 1, hour: 0),
      end: date(day: 3, hour: 0),
      isCancelled: false,
      availability: .busy
    )
    let allDayBusy = AppleCalendarBusyProjectionAdapter.busyIntervals(
      from: [allDayInstance],
      clippedTo: query
    )
    XCTAssertEqual(
      allDayBusy,
      [try BusyInterval(start: query.start, end: query.end)]
    )

    let recurringInstance = AppleCalendarEventProjection(
      start: date(hour: 9),
      end: date(hour: 10),
      isCancelled: false,
      availability: .tentative
    )
    let crossingMidnightInstance = AppleCalendarEventProjection(
      start: date(day: 1, hour: 23, minute: 30),
      end: date(hour: 9, minute: 30),
      isCancelled: false,
      availability: .unavailable
    )
    let projected = AppleCalendarBusyProjectionAdapter.busyIntervals(
      from: [recurringInstance, crossingMidnightInstance],
      clippedTo: query
    )

    XCTAssertEqual(
      projected,
      [
        try BusyInterval(start: query.start, end: date(hour: 10))
      ])
  }

  func testProjectionDoesNotApplyEngineBufferAgain() throws {
    let query = try XCTUnwrap(
      AppleCalendarQueryRange(
        start: date(hour: 8, minute: 30),
        end: date(hour: 10, minute: 30)
      )
    )
    let calendarEvent = AppleCalendarEventProjection(
      start: date(hour: 8, minute: 45),
      end: date(hour: 9),
      isCancelled: false,
      availability: .busy
    )

    let busy = AppleCalendarBusyProjectionAdapter.busyIntervals(
      from: [calendarEvent],
      clippedTo: query
    )

    XCTAssertEqual(
      busy,
      [
        try BusyInterval(
          start: date(hour: 8, minute: 45),
          end: date(hour: 9)
        )
      ])
    XCTAssertEqual(
      Set(Mirror(reflecting: calendarEvent).children.compactMap(\.label)),
      ["availability", "end", "isCancelled", "start"]
    )
  }

  func testAvailabilityMergerCombinesManualAndCalendarBusyDeterministically()
    throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUserID = DemoCatalog.standard.groups[0].memberIDs[1]
    let snapshot = ScheduleSnapshot(
      currentUserID: currentUserID,
      currentUserSchedules: [],
      participantBusyIntervals: [
        ParticipantBusyIntervals(
          participantID: otherUserID,
          intervals: []
        ),
        ParticipantBusyIntervals(
          participantID: currentUserID,
          intervals: [
            try BusyInterval(
              start: date(hour: 10),
              end: date(hour: 11)
            )
          ]
        ),
      ]
    )

    let merged = AppleCalendarAvailabilityMerger.merging(
      [
        try BusyInterval(start: date(hour: 11), end: date(hour: 12)),
        try BusyInterval(start: date(hour: 9), end: date(hour: 9, minute: 30)),
      ],
      into: snapshot,
      currentUserID: currentUserID
    )

    XCTAssertEqual(
      merged.participantBusyIntervals.map(\.participantID),
      [currentUserID, otherUserID].sorted {
        $0.uuidString < $1.uuidString
      }
    )
    XCTAssertEqual(
      merged.participantBusyIntervals.first(where: {
        $0.participantID == currentUserID
      })?.intervals,
      [
        try BusyInterval(
          start: date(hour: 9),
          end: date(hour: 9, minute: 30)
        ),
        try BusyInterval(start: date(hour: 10), end: date(hour: 12)),
      ]
    )
  }

  @MainActor
  func testSchedulingDoesNotPromptOrFetchWithoutExplicitOptIn() async throws {
    let provider = AppleCalendarBusyProviderSpy(status: .notDetermined)
    let model = try makeModel(provider: provider)

    await model.findCandidates()

    XCTAssertEqual(provider.requestCallCount, 0)
    XCTAssertEqual(provider.fetchCallCount, 0)
    XCTAssertEqual(model.appleCalendarSourceState, .notIncluded)
    XCTAssertEqual(model.phase, .recommendations)
  }

  @MainActor
  func testEnvironmentPreservesTransientCalendarProviderIdentity() throws {
    let provider = AppleCalendarBusyProviderSpy(status: .fullAccess)
    let currentUserID = DemoCatalog.standard.currentUser.id
    let environment = AppEnvironment(
      catalog: .standard,
      scheduleRepository: try InMemoryScheduleRepository(
        currentUserID: currentUserID
      ),
      eventRepository: try InMemoryEventRepository(
        currentUserID: currentUserID,
        groups: DemoCatalog.standard.groups
      ),
      appleCalendarBusyProvider: provider,
      clock: .fixed(date(hour: 8))
    )

    XCTAssertTrue(environment.appleCalendarBusyProvider === provider)
  }

  @MainActor
  func testDeniedPermissionUsesManualAvailabilityAfterExplicitOptIn()
    async throws
  {
    let provider = AppleCalendarBusyProviderSpy(
      status: .notDetermined,
      requestedStatus: .denied
    )
    let model = try makeModel(provider: provider)

    await model.setAppleCalendarIncluded(true)
    await model.findCandidates()

    XCTAssertTrue(model.includesAppleCalendar)
    XCTAssertEqual(provider.requestCallCount, 1)
    XCTAssertEqual(provider.fetchCallCount, 0)
    XCTAssertEqual(model.appleCalendarSourceState, .unavailable(.denied))
    XCTAssertEqual(model.phase, .recommendations)
  }

  @MainActor
  func testAuthorizationRefreshAfterSettingsMakesCalendarReadyWithoutPrompt()
    async throws
  {
    let provider = AppleCalendarBusyProviderSpy(status: .denied)
    let model = try makeModel(provider: provider)
    await model.setAppleCalendarIncluded(true)
    await model.findCandidates()
    XCTAssertEqual(model.phase, .recommendations)

    provider.setStatus(.fullAccess)
    model.refreshAppleCalendarAuthorization()

    XCTAssertEqual(model.phase, .editing)
    XCTAssertEqual(model.appleCalendarSourceState, .ready)
    XCTAssertEqual(provider.requestCallCount, 0)

    await model.findCandidates()
    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(provider.fetchCallCount, 1)
  }

  @MainActor
  func testFetchFailureRequiresExplicitFallbackAndPreservesDraft() async throws {
    let provider = AppleCalendarBusyProviderSpy(
      status: .fullAccess,
      fetchResults: [
        .failure(AppleCalendarTestError.fetchFailed),
        .success([]),
      ]
    )
    let model = try makeModel(provider: provider)
    let originalDraft = model.draft

    await model.setAppleCalendarIncluded(true)
    await model.findCandidates()

    XCTAssertEqual(model.phase, .calendarFetchFailed)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    XCTAssertEqual(
      model.appleCalendarSourceState,
      .fetchFailed(usingManualFallback: false)
    )
    XCTAssertEqual(model.draft, originalDraft)
    XCTAssertEqual(provider.fetchCallCount, 1)
    XCTAssertEqual(
      provider.queryCalls,
      [
        [
          try XCTUnwrap(
            AppleCalendarQueryRange(
              start: date(hour: 8, minute: 30),
              end: date(hour: 12, minute: 30)
            )
          )
        ]
      ])

    await model.continueWithoutAppleCalendarAfterFetchFailure()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(
      model.appleCalendarSourceState,
      .fetchFailed(usingManualFallback: true)
    )
    XCTAssertEqual(model.draft, originalDraft)
    XCTAssertEqual(provider.fetchCallCount, 1)

    await model.retryAppleCalendarFetch()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(model.appleCalendarSourceState, .included)
    XCTAssertEqual(model.draft, originalDraft)
    XCTAssertEqual(provider.fetchCallCount, 2)
  }

  @MainActor
  func testAuthorizationChangeDuringFetchIgnoresStaleTaskAfterDraftEdit()
    async throws
  {
    let provider = SuspendedCalendarFetchProvider(status: .fullAccess)
    let model = try makeModel(provider: provider)
    await model.setAppleCalendarIncluded(true)

    let findTask = Task { @MainActor in
      await model.findCandidates()
    }
    await provider.waitUntilFetchIsPending()
    XCTAssertEqual(model.phase, .calculating)

    var editedDraft = model.draft
    editedDraft.title = "수정된 제목"
    model.draft = editedDraft
    XCTAssertEqual(model.phase, .editing)

    provider.setStatus(.denied)
    provider.failPendingFetch(
      with: AppleCalendarBusyProviderError.authorizationChanged
    )
    await findTask.value

    XCTAssertEqual(model.phase, .editing)
    XCTAssertEqual(model.appleCalendarSourceState, .ready)
    XCTAssertNil(model.recommendationResult)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(model.appleCalendarSourceState, .unavailable(.denied))
  }

  @MainActor
  func testCalendarChangeInvalidatesRecommendationsAndRefetchesOnDemand()
    async throws
  {
    let provider = AppleCalendarBusyProviderSpy(status: .fullAccess)
    let model = try makeModel(provider: provider)
    await model.setAppleCalendarIncluded(true)
    await model.findCandidates()
    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(provider.fetchCallCount, 1)

    model.appleCalendarDidChange()

    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertEqual(model.appleCalendarSourceState, .ready)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertEqual(provider.fetchCallCount, 2)
    XCTAssertEqual(model.appleCalendarSourceState, .included)
  }

  @MainActor
  func testCalendarChangeDuringFailedSaveInvalidatesStaleRecommendations()
    async throws
  {
    let provider = AppleCalendarBusyProviderSpy(status: .fullAccess)
    let eventRepository = SuspendedCalendarSaveEventRepository()
    let model = try makeModel(
      provider: provider,
      eventRepository: eventRepository
    )
    await model.setAppleCalendarIncluded(true)
    await model.findCandidates()
    model.selectCandidate(try XCTUnwrap(model.allCandidates.first))

    let saveTask = Task { @MainActor in
      await model.saveSelectedEvent()
    }
    await eventRepository.waitUntilCreateIsPending()
    XCTAssertEqual(model.phase, .saving)

    model.appleCalendarDidChange()
    XCTAssertEqual(model.phase, .saving)
    eventRepository.failPendingCreate()
    let created = await saveTask.value

    XCTAssertNil(created)
    XCTAssertEqual(model.phase, .editing)
    XCTAssertNil(model.recommendationResult)
    XCTAssertTrue(model.timelineEvaluations.isEmpty)
    XCTAssertNil(model.selectedCandidate)
    XCTAssertEqual(model.appleCalendarSourceState, .ready)
  }

  @MainActor
  func testCalendarBusyMergesIntoCurrentUsersAutomaticAvailability()
    async throws
  {
    let provider = AppleCalendarBusyProviderSpy(
      status: .fullAccess,
      fetchResults: [
        .success([
          try BusyInterval(start: date(hour: 9), end: date(hour: 10))
        ])
      ]
    )
    let model = try makeModel(provider: provider)
    await model.setAppleCalendarIncluded(true)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .recommendations)
    XCTAssertFalse(model.allCandidates.isEmpty)
    XCTAssertTrue(
      model.allCandidates.allSatisfy {
        $0.candidate.interval.start >= date(hour: 10, minute: 30)
      })
  }

  @MainActor
  func testRescheduleBaselineSurvivesCalendarConflictWithoutAvailabilityClaim()
    async throws
  {
    let event = try makeEvent()
    let provider = AppleCalendarBusyProviderSpy(
      status: .fullAccess,
      fetchResults: [
        .success([
          try BusyInterval(
            start: date(hour: 8, minute: 30),
            end: date(hour: 12, minute: 30)
          )
        ])
      ]
    )
    let model = try makeModel(provider: provider, rescheduling: event)
    await model.setAppleCalendarIncluded(true)

    await model.findCandidates()

    XCTAssertEqual(model.phase, .noCandidates([.requiredParticipantUnavailable]))
    XCTAssertEqual(model.baselineEvent, event)
    XCTAssertFalse(
      model.timelineEvaluations.contains(where: {
        $0.interval.start == event.start && $0.interval.end == event.end
      }))

    model.selectBaseline()
    let completed = await model.saveSelectedEvent()
    XCTAssertEqual(completed, event)
  }

  func testExportDraftAndSharePayloadContainOnlyApprovedFields() throws {
    let event = try makeEvent()
    let exportDraft = CalendarExportDraft(event: event)
    XCTAssertEqual(exportDraft.title, event.title)
    XCTAssertEqual(exportDraft.start, event.start)
    XCTAssertEqual(exportDraft.end, event.end)

    let payload = EventSharePayload.text(for: event, catalog: .standard)
    XCTAssertTrue(payload.contains(event.title))
    XCTAssertTrue(
      payload.contains("그룹: \(DemoCatalog.standard.groups[0].name)")
    )
    XCTAssertTrue(
      payload.contains(
        MoyeobaDateText.interval(start: event.start, end: event.end)
      )
    )
    for user in DemoCatalog.standard.users {
      XCTAssertFalse(payload.contains(user.emailAddress))
      XCTAssertFalse(payload.contains(user.displayName))
    }
    XCTAssertFalse(payload.contains("availability"))
    XCTAssertFalse(payload.contains("waitlist"))
    XCTAssertFalse(payload.contains("http"))
    XCTAssertFalse(payload.contains(event.id.uuidString))
  }

  @MainActor
  private func makeModel(
    provider: any AppleCalendarBusyProviding,
    rescheduling event: Event? = nil,
    eventRepository suppliedEventRepository: (any EventRepository)? = nil
  ) throws -> EventCreationModel {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let otherParticipantBusy = catalog.groups[0].memberIDs.compactMap {
      participantID -> ParticipantBusyIntervals? in
      guard participantID != currentUserID else { return nil }
      return ParticipantBusyIntervals(
        participantID: participantID,
        intervals: []
      )
    }
    let scheduleRepository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      participantBusyIntervals: otherParticipantBusy
    )
    let eventRepository: any EventRepository
    if let suppliedEventRepository {
      eventRepository = suppliedEventRepository
    } else {
      eventRepository = try InMemoryEventRepository(
        currentUserID: currentUserID,
        groups: catalog.groups,
        events: event.map { [$0] } ?? [],
        clock: .fixed(date(hour: 8))
      )
    }
    let draft = event.map { rescheduleDraft(for: $0) } ?? creationDraft()
    return EventCreationModel(
      draft: draft,
      operation: event.map(EventSchedulingOperation.reschedule) ?? .create,
      catalog: catalog,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      appleCalendarBusyProvider: provider,
      clock: .fixed(date(hour: 8))
    )
  }

  private func creationDraft() -> EventCreationDraft {
    let catalog = DemoCatalog.standard
    let group = catalog.groups[0]
    return EventCreationDraft(
      title: "Calendar 검증 모임",
      groupID: group.id,
      participantIDs: group.memberIDs,
      attendancePolicy: .everyone,
      schedulingScope: schedulingScope(),
      durationMinutes: 60,
      capacity: group.memberIDs.count,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  private func rescheduleDraft(for event: Event) -> EventCreationDraft {
    var draft = creationDraft()
    draft.title = event.title
    draft.groupID = event.groupID
    draft.participantIDs = event.participants.map(\.userID)
    draft.capacity = event.capacity
    return draft
  }

  private func schedulingScope() -> EventSchedulingScope {
    EventSchedulingScope(
      searchStartDay: date(hour: 0),
      preset: .custom,
      latestCandidateEnd: date(hour: 12),
      rangeOverrides: [
        EventCandidateDayOverride(
          day: date(hour: 0),
          ranges: [
            EventCandidateRangeDraft(
              id: uuid(901),
              start: date(hour: 9),
              end: date(hour: 12)
            )
          ]
        )
      ],
      availabilityOverrides: []
    )
  }

  private func makeEvent() throws -> Event {
    let catalog = DemoCatalog.standard
    let group = catalog.groups[0]
    return try Event(
      id: uuid(902),
      groupID: group.id,
      creatorID: catalog.currentUser.id,
      title: "확정 모임",
      start: date(hour: 9),
      end: date(hour: 10),
      capacity: group.memberIDs.count,
      participants: group.memberIDs.map {
        EventParticipant(userID: $0, status: .attending)
      },
      waitlist: []
    )
  }

  private func projection(
    hour: Int,
    isCancelled: Bool = false,
    availability: AppleCalendarEventAvailability
  ) -> AppleCalendarEventProjection {
    AppleCalendarEventProjection(
      start: date(hour: hour),
      end: date(hour: hour + 1),
      isCancelled: isCancelled,
      availability: availability
    )
  }

  private func interval(
    hour: Int,
    minute: Int = 0,
    endHour: Int
  ) -> SchedulingInterval {
    SchedulingInterval(
      start: date(hour: hour, minute: minute),
      end: date(hour: endHour)
    )
  }

  private func date(
    day: Int = 2,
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

private enum AppleCalendarTestError: Error {
  case fetchFailed
}

@MainActor
private final class AppleCalendarBusyProviderSpy:
  AppleCalendarBusyProviding
{
  private(set) var status: AppleCalendarAuthorization
  private let requestedStatus: AppleCalendarAuthorization
  private var fetchResults: [Result<[BusyInterval], Error>]
  private(set) var requestCallCount = 0
  private(set) var queryCalls: [[AppleCalendarQueryRange]] = []

  init(
    status: AppleCalendarAuthorization,
    requestedStatus: AppleCalendarAuthorization? = nil,
    fetchResults: [Result<[BusyInterval], Error>] = []
  ) {
    self.status = status
    self.requestedStatus = requestedStatus ?? status
    self.fetchResults = fetchResults
  }

  var fetchCallCount: Int { queryCalls.count }

  func authorizationStatus() -> AppleCalendarAuthorization {
    status
  }

  func setStatus(_ status: AppleCalendarAuthorization) {
    self.status = status
  }

  func requestFullAccess() async throws -> AppleCalendarAuthorization {
    requestCallCount += 1
    status = requestedStatus
    return status
  }

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval] {
    queryCalls.append(queryRanges)
    guard !fetchResults.isEmpty else { return [] }
    return try fetchResults.removeFirst().get()
  }
}

@MainActor
private final class SuspendedCalendarFetchProvider:
  AppleCalendarBusyProviding
{
  private var pendingFetch: CheckedContinuation<[BusyInterval], any Error>?
  private var pendingWaiters: [CheckedContinuation<Void, Never>] = []
  private var status: AppleCalendarAuthorization

  init(status: AppleCalendarAuthorization) {
    self.status = status
  }

  func waitUntilFetchIsPending() async {
    guard pendingFetch == nil else { return }
    await withCheckedContinuation { continuation in
      pendingWaiters.append(continuation)
    }
  }

  func failPendingFetch(with error: any Error) {
    guard let pendingFetch else { return }
    self.pendingFetch = nil
    pendingFetch.resume(throwing: error)
  }

  func setStatus(_ status: AppleCalendarAuthorization) {
    self.status = status
  }

  func authorizationStatus() -> AppleCalendarAuthorization {
    status
  }

  func requestFullAccess() async throws -> AppleCalendarAuthorization {
    status
  }

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval] {
    try await withCheckedThrowingContinuation { continuation in
      pendingFetch = continuation
      let waiters = pendingWaiters
      pendingWaiters.removeAll()
      waiters.forEach { $0.resume() }
    }
  }
}

@MainActor
private final class SuspendedCalendarSaveEventRepository: EventRepository {
  private var pendingCreate: CheckedContinuation<Event, any Error>?
  private var pendingWaiters: [CheckedContinuation<Void, Never>] = []

  func waitUntilCreateIsPending() async {
    guard pendingCreate == nil else { return }
    await withCheckedContinuation { continuation in
      pendingWaiters.append(continuation)
    }
  }

  func failPendingCreate() {
    guard let pendingCreate else { return }
    self.pendingCreate = nil
    pendingCreate.resume(throwing: AppleCalendarTestError.fetchFailed)
  }

  func snapshot() async throws -> EventSnapshot {
    throw AppleCalendarTestError.fetchFailed
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    try await withCheckedThrowingContinuation { continuation in
      pendingCreate = continuation
      let waiters = pendingWaiters
      pendingWaiters.removeAll()
      waiters.forEach { $0.resume() }
    }
  }

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    throw AppleCalendarTestError.fetchFailed
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    throw AppleCalendarTestError.fetchFailed
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    throw AppleCalendarTestError.fetchFailed
  }
}
