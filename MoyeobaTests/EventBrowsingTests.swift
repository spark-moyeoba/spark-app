import Foundation
import XCTest

@testable import Moyeoba

final class EventBrowsingTests: XCTestCase {
  @MainActor
  func testHomeBuildsMondayFirstWeekAndFiltersAtSeoulMidnight()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let beforeSelectedDate = try event(
      id: uuid(700),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 1, hour: 23, minute: 59),
      end: date(year: 2026, month: 3, day: 2, hour: 0, minute: 30)
    )
    let atSelectedDateStart = try event(
      id: uuid(701),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 0),
      end: date(year: 2026, month: 3, day: 2, hour: 1)
    )
    let beforeSelectedDateEnd = try event(
      id: uuid(702),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 23, minute: 58),
      end: date(year: 2026, month: 3, day: 3, hour: 0, minute: 30)
    )
    let atNextDateStart = try event(
      id: uuid(703),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 3, hour: 0),
      end: date(year: 2026, month: 3, day: 3, hour: 1)
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(
          EventSnapshot(
            events: [
              atNextDateStart,
              beforeSelectedDateEnd,
              beforeSelectedDate,
              atSelectedDateStart,
            ]
          )
        ),
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()

    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-03-02"
    )
    XCTAssertEqual(
      model.weekDates.map(MoyeobaDateText.dateIdentifier),
      [
        "2026-03-02",
        "2026-03-03",
        "2026-03-04",
        "2026-03-05",
        "2026-03-06",
        "2026-03-07",
        "2026-03-08",
      ]
    )
    XCTAssertEqual(
      model.eventsForSelectedDate.map(\.id),
      [atSelectedDateStart.id, beforeSelectedDateEnd.id]
    )

    model.selectDate(atNextDateStart.start)

    XCTAssertEqual(model.eventsForSelectedDate.map(\.id), [atNextDateStart.id])
    XCTAssertEqual(repository.snapshotCallCount, 1)
  }

  @MainActor
  func testWeekAndMonthFollowSelectionAcrossMonthBoundary() {
    let repository = BrowsingEventRepositorySpy(responses: [])
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(date(year: 2026, month: 4, day: 1, hour: 9))
    )

    XCTAssertEqual(
      model.weekDates.map(MoyeobaDateText.dateIdentifier),
      [
        "2026-03-30",
        "2026-03-31",
        "2026-04-01",
        "2026-04-02",
        "2026-04-03",
        "2026-04-04",
        "2026-04-05",
      ]
    )
    XCTAssertEqual(MoyeobaDateText.monthYear(model.selectedDate), "2026년 4월")

    model.selectDate(date(year: 2026, month: 3, day: 31, hour: 18))
    XCTAssertEqual(MoyeobaDateText.monthYear(model.selectedDate), "2026년 3월")

    model.selectDate(date(year: 2026, month: 4, day: 1, hour: 18))
    XCTAssertEqual(MoyeobaDateText.monthYear(model.selectedDate), "2026년 4월")
    XCTAssertEqual(repository.snapshotCallCount, 0)
  }

  @MainActor
  func testUpcomingEventsExcludeStartedEventsAndUseStableOrder()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let past = try event(
      id: uuid(710),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 7),
      end: date(year: 2026, month: 3, day: 2, hour: 8)
    )
    let ongoing = try event(
      id: uuid(711),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 8),
      end: date(year: 2026, month: 3, day: 2, hour: 10)
    )
    let laterEndingAtNow = try event(
      id: uuid(712),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 9),
      end: date(year: 2026, month: 3, day: 2, hour: 10)
    )
    let earlierEndingAtNow = try event(
      id: uuid(713),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 2, hour: 9),
      end: date(year: 2026, month: 3, day: 2, hour: 9, minute: 30)
    )
    let sameTimesHigherID = try event(
      id: uuid(715),
      creatorID: currentUserID,
      start: laterEndingAtNow.start,
      end: laterEndingAtNow.end
    )
    let future = try event(
      id: uuid(714),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 3, hour: 12),
      end: date(year: 2026, month: 3, day: 3, hour: 13)
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(
          EventSnapshot(
            events: [
              future,
              sameTimesHigherID,
              laterEndingAtNow,
              ongoing,
              earlierEndingAtNow,
              past,
            ]
          )
        ),
      ]
    )
    let model = EventsTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()

    XCTAssertEqual(
      model.upcomingEvents.map(\.id),
      [
        earlierEndingAtNow.id,
        laterEndingAtNow.id,
        sameTimesHigherID.id,
        future.id,
      ]
    )
  }

  @MainActor
  func testReloadFailureRecoversWithoutChangingSelectedDate() async throws {
    let event = try XCTUnwrap(DemoScenarios.standard.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .failure(EventBrowsingTestError.loadFailed),
        .success(EventSnapshot(events: [event])),
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    model.selectDate(event.start)
    let selectedDate = model.selectedDate

    await model.reload()
    XCTAssertEqual(model.phase, .failed)
    XCTAssertEqual(model.selectedDate, selectedDate)

    await model.reload()
    XCTAssertEqual(model.phase, .loaded([event]))
    XCTAssertEqual(model.selectedDate, selectedDate)
    XCTAssertEqual(model.eventsForSelectedDate, [event])
    XCTAssertEqual(repository.snapshotCallCount, 2)
  }

  @MainActor
  func testDetailReloadFindsLatestEventAndThenMissingState() async throws {
    let original = try XCTUnwrap(DemoScenarios.standard.events.first)
    let decoy = try event(
      id: uuid(719),
      creatorID: DemoCatalog.standard.currentUser.id,
      start: date(year: 2026, month: 3, day: 3, hour: 10),
      end: date(year: 2026, month: 3, day: 3, hour: 11)
    )
    let updated = try Event(
      id: original.id,
      groupID: original.groupID,
      creatorID: original.creatorID,
      title: "업데이트된 모임",
      start: original.start,
      end: original.end,
      capacity: original.capacity,
      participants: original.participants,
      waitlist: original.waitlist
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(EventSnapshot(events: [decoy, original])),
        .success(EventSnapshot(events: [decoy, updated])),
        .success(EventSnapshot(events: [decoy])),
      ]
    )
    let model = EventDetailModel(
      eventID: original.id,
      eventRepository: repository
    )

    await model.reload()
    XCTAssertEqual(model.phase, .loaded(original))

    await model.reload()
    XCTAssertEqual(model.phase, .loaded(updated))

    await model.reload()
    XCTAssertEqual(model.phase, .loaded(nil))
    XCTAssertEqual(repository.snapshotCallCount, 3)
  }

  @MainActor
  func testOverlappingReloadsKeepLatestSnapshot() async throws {
    let initial = try XCTUnwrap(DemoScenarios.standard.events.first)
    let stale = try event(
      id: uuid(750),
      creatorID: DemoCatalog.standard.currentUser.id,
      start: date(year: 2026, month: 3, day: 2, hour: 12),
      end: date(year: 2026, month: 3, day: 2, hour: 13)
    )
    let latest = try event(
      id: uuid(751),
      creatorID: DemoCatalog.standard.currentUser.id,
      start: date(year: 2026, month: 3, day: 2, hour: 14),
      end: date(year: 2026, month: 3, day: 2, hour: 15)
    )
    let repository = ControlledBrowsingEventRepository(
      immediateResponses: [
        .success(EventSnapshot(events: [initial])),
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await model.reload()

    let staleReload = Task { @MainActor in await model.reload() }
    await repository.waitUntilPendingCount(1)
    let latestReload = Task { @MainActor in await model.reload() }
    await repository.waitUntilPendingCount(2)

    repository.resumePending(
      at: 1,
      with: .success(EventSnapshot(events: [latest]))
    )
    await latestReload.value
    XCTAssertEqual(model.phase, .loaded([latest]))

    repository.resumePending(
      at: 0,
      with: .success(EventSnapshot(events: [stale]))
    )
    await staleReload.value
    XCTAssertEqual(model.phase, .loaded([latest]))
  }

  @MainActor
  func testCancelledLatestOverlappingReloadRestoresSettledPhase()
    async throws
  {
    let initial = try XCTUnwrap(DemoScenarios.standard.events.first)
    let stale = try event(
      id: uuid(752),
      creatorID: DemoCatalog.standard.currentUser.id,
      start: date(year: 2026, month: 3, day: 2, hour: 12),
      end: date(year: 2026, month: 3, day: 2, hour: 13)
    )
    let repository = ControlledBrowsingEventRepository(
      immediateResponses: [
        .success(EventSnapshot(events: [initial])),
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await model.reload()

    let staleReload = Task { @MainActor in await model.reload() }
    await repository.waitUntilPendingCount(1)
    let latestReload = Task { @MainActor in await model.reload() }
    await repository.waitUntilPendingCount(2)

    latestReload.cancel()
    repository.resumePending(at: 1, with: .failure(CancellationError()))
    await latestReload.value
    XCTAssertEqual(model.phase, .loaded([initial]))

    repository.resumePending(
      at: 0,
      with: .success(EventSnapshot(events: [stale]))
    )
    await staleReload.value
    XCTAssertEqual(model.phase, .loaded([initial]))
  }

  @MainActor
  func testEventsAndDetailRecoverFromLoadFailures() async throws {
    let event = try XCTUnwrap(DemoScenarios.standard.events.first)
    let eventsRepository = BrowsingEventRepositorySpy(
      responses: [
        .failure(EventBrowsingTestError.loadFailed),
        .success(EventSnapshot(events: [event])),
      ]
    )
    let eventsModel = EventsTabModel(
      eventRepository: eventsRepository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await eventsModel.reload()
    XCTAssertEqual(eventsModel.phase, .failed)
    await eventsModel.reload()
    XCTAssertEqual(eventsModel.phase, .loaded([event]))
    XCTAssertEqual(eventsModel.upcomingEvents, [event])

    let detailRepository = BrowsingEventRepositorySpy(
      responses: [
        .failure(EventBrowsingTestError.loadFailed),
        .success(EventSnapshot(events: [event])),
      ]
    )
    let detailModel = EventDetailModel(
      eventID: event.id,
      eventRepository: detailRepository
    )

    await detailModel.reload()
    XCTAssertEqual(detailModel.phase, .failed)
    await detailModel.reload()
    XCTAssertEqual(detailModel.phase, .loaded(event))
  }

  func testPresentationMapsAttendanceCreatorAndFallbacks() throws {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let otherUserID = try XCTUnwrap(
      catalog.users.first(where: { $0.id != currentUserID })?.id
    )
    let statusCases: [(AttendanceStatus, String)] = [
      (.pending, "응답 대기"),
      (.attending, "참석"),
      (.declined, "불참"),
      (.maybe, "미정"),
      (.waitlisted, "대기 중"),
    ]

    for (offset, statusCase) in statusCases.enumerated() {
      let event = try event(
        id: uuid(720 + offset),
        creatorID: otherUserID,
        currentUserStatus: statusCase.0,
        start: date(year: 2026, month: 3, day: 3, hour: 12),
        end: date(year: 2026, month: 3, day: 3, hour: 13)
      )
      XCTAssertEqual(
        EventPresentation.attendanceText(
          for: event,
          currentUserID: currentUserID
        ),
        statusCase.1
      )
      XCTAssertEqual(
        EventPresentation.creatorText(
          for: event,
          catalog: catalog,
          currentUserID: currentUserID
        ),
        "주최자 \(catalog.user(withID: otherUserID)!.displayName)"
      )
    }

    let ownedEvent = try event(
      id: uuid(730),
      creatorID: currentUserID,
      start: date(year: 2026, month: 3, day: 3, hour: 14),
      end: date(year: 2026, month: 3, day: 3, hour: 15)
    )
    XCTAssertEqual(
      EventPresentation.creatorText(
        for: ownedEvent,
        catalog: catalog,
        currentUserID: currentUserID
      ),
      "내가 만든 모임"
    )

    let unrelatedEvent = try event(
      id: uuid(731),
      creatorID: otherUserID,
      currentUserStatus: nil,
      start: date(year: 2026, month: 3, day: 3, hour: 16),
      end: date(year: 2026, month: 3, day: 3, hour: 17)
    )
    XCTAssertEqual(
      EventPresentation.attendanceText(
        for: unrelatedEvent,
        currentUserID: currentUserID
      ),
      "참여 대상 아님"
    )

    let unknownCreatorID = uuid(732)
    let unknownEvent = try Event(
      id: uuid(733),
      groupID: uuid(734),
      creatorID: unknownCreatorID,
      title: "알 수 없는 정보",
      start: date(year: 2026, month: 3, day: 3, hour: 18),
      end: date(year: 2026, month: 3, day: 3, hour: 19),
      capacity: 1,
      participants: [
        EventParticipant(userID: unknownCreatorID, status: .attending),
      ]
    )
    XCTAssertEqual(
      EventPresentation.creatorName(for: unknownEvent, catalog: catalog),
      "알 수 없음"
    )
    XCTAssertEqual(
      EventPresentation.groupName(for: unknownEvent, catalog: catalog),
      "알 수 없는 그룹"
    )
  }

  func testRuntimeStandardScenarioShiftsDatesAndPreservesIdentity()
    throws
  {
    let referenceDate = date(
      year: 2026,
      month: 8,
      day: 6,
      hour: 15
    )
    let baseline = DemoScenarios.standard
    let shifted = DemoScenarios.standard(relativeTo: referenceDate)
    let baselineSchedule = try XCTUnwrap(baseline.schedules.first)
    let shiftedSchedule = try XCTUnwrap(shifted.schedules.first)
    let baselineEvent = try XCTUnwrap(baseline.events.first)
    let shiftedEvent = try XCTUnwrap(shifted.events.first)

    XCTAssertEqual(shifted.catalog, baseline.catalog)
    XCTAssertEqual(shiftedSchedule.id, baselineSchedule.id)
    XCTAssertEqual(shiftedSchedule.title, baselineSchedule.title)
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(shiftedSchedule.start),
      "2026-08-06"
    )
    XCTAssertEqual(
      MoyeobaTime.seoulCalendar().component(.hour, from: shiftedSchedule.start),
      10
    )
    XCTAssertEqual(shiftedEvent.id, baselineEvent.id)
    XCTAssertEqual(shiftedEvent.participants, baselineEvent.participants)
    XCTAssertEqual(shiftedEvent.waitlist, baselineEvent.waitlist)
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(shiftedEvent.start),
      "2026-08-07"
    )
    let shiftedBusyIntervals = shifted.participantBusyIntervals
      .flatMap(\.intervals)
    XCTAssertFalse(shiftedBusyIntervals.isEmpty)
    XCTAssertTrue(
      shiftedBusyIntervals.allSatisfy {
        MoyeobaDateText.dateIdentifier($0.start) == "2026-08-06"
      }
    )
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(baselineSchedule.start),
      "2026-03-02"
    )
    XCTAssertEqual(
      DemoScenarios.standard(relativeTo: MoyeobaTime.testReferenceDate),
      baseline
    )
  }

  @MainActor
  func testHomeAndEventsReloadTheSameRepositoryAfterCreation() async throws {
    let eventID = uuid(740)
    let environment = try AppEnvironment.demo(
      scenario: DemoScenarios.empty,
      eventUUIDGenerator: .deterministic([eventID]),
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let homeModel = HomeTabModel(
      eventRepository: environment.eventRepository,
      clock: environment.clock
    )
    let eventsModel = EventsTabModel(
      eventRepository: environment.eventRepository,
      clock: environment.clock
    )

    await homeModel.reload()
    await eventsModel.reload()
    XCTAssertEqual(homeModel.phase, .loaded([]))
    XCTAssertTrue(eventsModel.upcomingEvents.isEmpty)

    let catalog = environment.catalog
    let eventStart = date(year: 2026, month: 3, day: 3, hour: 18)
    _ = try await environment.eventRepository.create(
      EventCreationInput(
        groupID: try XCTUnwrap(catalog.groups.first?.id),
        creatorID: catalog.currentUser.id,
        title: "공유 저장소 모임",
        start: eventStart,
        end: date(year: 2026, month: 3, day: 3, hour: 19),
        capacity: 4,
        participantIDs: [catalog.currentUser.id]
      ),
      actingUserID: catalog.currentUser.id
    )

    await homeModel.reload()
    await eventsModel.reload()
    homeModel.selectDate(eventStart)

    XCTAssertEqual(homeModel.eventsForSelectedDate.map(\.id), [eventID])
    XCTAssertEqual(eventsModel.upcomingEvents.map(\.id), [eventID])
  }

  private func event(
    id: UUID,
    creatorID: UUID,
    currentUserStatus: AttendanceStatus? = .attending,
    start: Date,
    end: Date
  ) throws -> Event {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    var participants = [
      EventParticipant(userID: creatorID, status: .attending),
    ]
    if creatorID == currentUserID {
      participants = [
        EventParticipant(
          userID: currentUserID,
          status: currentUserStatus ?? .attending
        ),
      ]
    } else if let currentUserStatus {
      participants.append(
        EventParticipant(userID: currentUserID, status: currentUserStatus)
      )
    }
    let waitlist = currentUserStatus == .waitlisted
      ? [WaitlistEntry(participantID: currentUserID)]
      : []

    return try Event(
      id: id,
      groupID: catalog.groups[0].id,
      creatorID: creatorID,
      title: "모임 \(id.uuidString.suffix(4))",
      start: start,
      end: end,
      capacity: 4,
      participants: participants,
      waitlist: waitlist
    )
  }

  private func date(
    year: Int,
    month: Int,
    day: Int,
    hour: Int,
    minute: Int = 0
  ) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(
      from: DateComponents(
        timeZone: calendar.timeZone,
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

}

private enum EventBrowsingTestError: Error {
  case loadFailed
  case unsupportedMutation
}

@MainActor
private final class BrowsingEventRepositorySpy: EventRepository {
  private var responses: [Result<EventSnapshot, Error>]
  private(set) var snapshotCallCount = 0

  init(responses: [Result<EventSnapshot, Error>]) {
    self.responses = responses
  }

  func snapshot() async throws -> EventSnapshot {
    snapshotCallCount += 1
    guard !responses.isEmpty else {
      throw EventBrowsingTestError.loadFailed
    }
    return try responses.removeFirst().get()
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventBrowsingTestError.unsupportedMutation
  }
}

@MainActor
private final class ControlledBrowsingEventRepository: EventRepository {
  private var immediateResponses: [Result<EventSnapshot, Error>]
  private var pending: [CheckedContinuation<EventSnapshot, any Error>] = []
  private var pendingCountWaiters: [
    (count: Int, continuation: CheckedContinuation<Void, Never>)
  ] = []

  init(immediateResponses: [Result<EventSnapshot, Error>]) {
    self.immediateResponses = immediateResponses
  }

  func snapshot() async throws -> EventSnapshot {
    if !immediateResponses.isEmpty {
      return try immediateResponses.removeFirst().get()
    }
    return try await withCheckedThrowingContinuation { continuation in
      pending.append(continuation)
      resumePendingCountWaiters()
    }
  }

  func waitUntilPendingCount(_ count: Int) async {
    guard pending.count < count else { return }
    await withCheckedContinuation { continuation in
      pendingCountWaiters.append((count, continuation))
    }
  }

  func resumePending(
    at index: Int,
    with result: Result<EventSnapshot, Error>
  ) {
    pending.remove(at: index).resume(with: result)
  }

  private func resumePendingCountWaiters() {
    let currentCount = pending.count
    let readyWaiters = pendingCountWaiters.filter {
      currentCount >= $0.count
    }
    pendingCountWaiters.removeAll {
      currentCount >= $0.count
    }
    for waiter in readyWaiters {
      waiter.continuation.resume()
    }
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    throw EventBrowsingTestError.unsupportedMutation
  }
}
