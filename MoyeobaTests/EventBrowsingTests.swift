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

    model.moveWeek(by: 1)
    XCTAssertEqual(
      model.weekDates.map(MoyeobaDateText.dateIdentifier),
      [
        "2026-04-06",
        "2026-04-07",
        "2026-04-08",
        "2026-04-09",
        "2026-04-10",
        "2026-04-11",
        "2026-04-12",
      ]
    )
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-04-08"
    )

    model.moveWeek(by: -1)
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-04-01"
    )
    XCTAssertEqual(repository.snapshotCallCount, 0)
  }

  @MainActor
  func testRefreshTodayAdvancesTodayAndPreservesExplicitSelection() {
    let manualClock = ManualBrowsingTestClock(
      date(year: 2026, month: 3, day: 2, hour: 9)
    )
    let repository = BrowsingEventRepositorySpy(responses: [])
    let model = HomeTabModel(
      eventRepository: repository,
      clock: manualClock.clock
    )
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-02")

    model.refreshToday()
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-02")
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-03-02"
    )

    manualClock.set(date(year: 2026, month: 3, day: 3, hour: 0, minute: 5))
    model.refreshToday()
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-03")
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-03-03"
    )

    model.selectDate(date(year: 2026, month: 3, day: 6, hour: 0))
    manualClock.set(date(year: 2026, month: 3, day: 4, hour: 0, minute: 5))
    model.refreshToday()
    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-04")
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-03-06"
    )
  }

  @MainActor
  func testMidnightLoopRefiresAcrossConsecutiveSeoulMidnights() async throws {
    let manualClock = ManualBrowsingTestClock(
      date(year: 2026, month: 3, day: 2, hour: 23, minute: 59)
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(EventSnapshot(events: [])),
        .success(EventSnapshot(events: [])),
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: manualClock.clock
    )
    let loop = Task { @MainActor in
      await model.runMidnightRefreshLoop()
    }

    await manualClock.waitUntilSleeping()
    manualClock.set(date(year: 2026, month: 3, day: 3, hour: 0))
    await manualClock.waitUntilSleeping()

    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-03")
    XCTAssertEqual(
      MoyeobaDateText.dateIdentifier(model.selectedDate),
      "2026-03-03"
    )
    XCTAssertEqual(repository.snapshotCallCount, 1)

    manualClock.set(date(year: 2026, month: 3, day: 4, hour: 0))
    await manualClock.waitUntilSleeping()

    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-04")
    XCTAssertEqual(repository.snapshotCallCount, 2)

    loop.cancel()
    manualClock.set(date(year: 2026, month: 3, day: 5, hour: 0))
    await loop.value

    XCTAssertEqual(MoyeobaDateText.dateIdentifier(model.today), "2026-03-04")
    XCTAssertEqual(repository.snapshotCallCount, 2)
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
      lifecycle: original.lifecycle,
      title: "업데이트된 모임",
      start: original.start,
      end: original.end,
      capacity: original.capacity,
      participants: original.participants,
      requiredParticipantIDs: original.requiredParticipantIDs,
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
      currentUserID: DemoCatalog.standard.currentUser.id,
      catalog: DemoCatalog.standard,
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
    XCTAssertEqual(model.phase, .loading)
    let latestReload = Task { @MainActor in await model.reload() }
    await repository.waitUntilPendingCount(2)
    XCTAssertEqual(model.phase, .loading)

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
      currentUserID: DemoCatalog.standard.currentUser.id,
      catalog: DemoCatalog.standard,
      eventRepository: detailRepository
    )

    await detailModel.reload()
    XCTAssertEqual(detailModel.phase, .failed)
    await detailModel.reload()
    XCTAssertEqual(detailModel.phase, .loaded(event))
  }

  @MainActor
  func testDetailCapacityFullWaitlistAndResponseFlowReloadsLatestEvent()
    async throws
  {
    let scenario = DemoScenarios.capacityFull
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let environment = try AppEnvironment.demo(
      scenario: scenario,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    var eventChangeNotificationCount = 0
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: environment.eventRepository,
      onEventChanged: { eventChangeNotificationCount += 1 }
    )

    await model.reload()
    XCTAssertEqual(model.phase, .loaded(event))

    await model.respond(with: .attending)

    XCTAssertEqual(model.actionNotice, .capacityFull)
    XCTAssertEqual(model.currentAttendanceStatus, .pending)
    XCTAssertEqual(model.currentEvent?.waitlist, [])
    XCTAssertTrue(model.canJoinWaitlist)
    XCTAssertEqual(eventChangeNotificationCount, 1)

    await model.joinWaitlist()

    XCTAssertEqual(model.currentAttendanceStatus, .waitlisted)
    XCTAssertEqual(
      model.currentEvent?.waitlist,
      [
        WaitlistEntry(
          participantID: currentUserID,
          requestedAt: MoyeobaTime.testReferenceDate
        ),
      ]
    )
    XCTAssertNil(model.actionNotice)
    XCTAssertEqual(eventChangeNotificationCount, 2)

    await model.leaveWaitlist()

    XCTAssertEqual(model.currentAttendanceStatus, .pending)
    XCTAssertEqual(model.currentEvent?.waitlist, [])
    XCTAssertTrue(model.canJoinWaitlist)
    XCTAssertEqual(eventChangeNotificationCount, 3)

    await model.respond(with: .maybe)

    XCTAssertEqual(model.currentAttendanceStatus, .maybe)
    XCTAssertEqual(model.currentEvent?.waitlist, [])
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertNil(model.actionNotice)
    XCTAssertEqual(eventChangeNotificationCount, 4)
  }

  @MainActor
  func testDetailRejectsDirectResponseWhileCurrentUserIsWaitlisted()
    async throws
  {
    let scenario = DemoScenarios.currentUserWaitlisted
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))]
    )
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository
    )

    await model.reload()
    await model.respond(with: .declined)

    XCTAssertEqual(model.phase, .loaded(event))
    XCTAssertEqual(model.currentAttendanceStatus, .waitlisted)
    XCTAssertEqual(model.actionNotice, .cancelWaitlistFirst)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertTrue(repository.respondCalls.isEmpty)
  }

  @MainActor
  func testCreatorReviewsWaitlistAndAppliesReturnedEvent() async throws {
    let scenario = DemoScenarios.waitlistManagement
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let entry = try XCTUnwrap(event.waitlist.first)
    let approved = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      start: event.start,
      end: event.end,
      capacity: event.capacity,
      participants: event.participants,
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: event.waitlist.map { candidate in
        guard candidate.participantID == entry.participantID else {
          return candidate
        }
        return WaitlistEntry(
          participantID: candidate.participantID,
          requestedAt: candidate.requestedAt,
          status: .approved
        )
      }
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))],
      reviewWaitlistResults: [.success(approved)]
    )
    var changeCount = 0
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate),
      onEventChanged: { changeCount += 1 }
    )

    await model.reload()
    await model.reviewWaitlist(
      participantID: entry.participantID,
      decision: .approve
    )

    XCTAssertEqual(model.currentEvent, approved)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertNil(model.actionNotice)
    XCTAssertEqual(changeCount, 1)
    XCTAssertEqual(
      repository.reviewWaitlistCalls,
      [
        DetailWaitlistReviewCall(
          eventID: event.id,
          participantID: entry.participantID,
          decision: .approve,
          actingUserID: currentUserID
        ),
      ]
    )
  }

  @MainActor
  func testParticipantRespondsToOfferAndAppliesTypedOutcome() async throws {
    let scenario = DemoScenarios.currentUserOffered
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let acceptedEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      start: event.start,
      end: event.end,
      capacity: event.capacity,
      participants: event.participants.map { participant in
        guard participant.userID == currentUserID else { return participant }
        return EventParticipant(
          userID: participant.userID,
          status: .attending
        )
      },
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: event.waitlist.filter {
        $0.participantID != currentUserID
      }
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))],
      waitlistOfferResults: [
        .success(
          WaitlistOfferResponseResult(
            resolution: .accepted,
            event: acceptedEvent
          )
        ),
      ]
    )
    var changeCount = 0
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      onEventChanged: { changeCount += 1 }
    )

    await model.reload()
    await model.respondToWaitlistOffer(with: .accept)

    XCTAssertEqual(model.currentEvent, acceptedEvent)
    XCTAssertEqual(model.currentAttendanceStatus, .attending)
    XCTAssertNil(model.currentWaitlistEntry)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertNil(model.actionNotice)
    XCTAssertEqual(changeCount, 1)
    XCTAssertEqual(
      repository.waitlistOfferCalls,
      [
        DetailWaitlistOfferCall(
          eventID: event.id,
          response: .accept,
          actingUserID: currentUserID
        ),
      ]
    )
  }

  @MainActor
  func testDetailMutationFailurePreservesLoadedEventAndRecordsRequest()
    async throws
  {
    let scenario = DemoScenarios.standard
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))],
      respondResults: [.failure(EventBrowsingTestError.loadFailed)]
    )
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository
    )

    await model.reload()
    await model.respond(with: .declined)

    XCTAssertEqual(model.phase, .loaded(event))
    XCTAssertEqual(model.currentAttendanceStatus, .attending)
    XCTAssertEqual(model.actionNotice, .actionFailed)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertEqual(
      repository.respondCalls,
      [
        DetailRespondCall(
          eventID: event.id,
          response: .declined,
          actingUserID: currentUserID
        ),
      ]
    )
  }

  @MainActor
  func testCreatorUpdatesDetailsThenCancelsFromDetail() async throws {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let original = try XCTUnwrap(DemoScenarios.standard.events.first)
    let updated = try Event(
      id: original.id,
      groupID: original.groupID,
      creatorID: original.creatorID,
      lifecycle: original.lifecycle,
      title: "수정된 모임",
      start: original.start,
      end: original.end,
      capacity: original.capacity + 1,
      participants: original.participants,
      requiredParticipantIDs: original.requiredParticipantIDs,
      waitlist: original.waitlist
    )
    let cancelled = try Event(
      id: updated.id,
      groupID: updated.groupID,
      creatorID: updated.creatorID,
      lifecycle: .cancelled,
      title: updated.title,
      start: updated.start,
      end: updated.end,
      capacity: updated.capacity,
      participants: updated.participants,
      requiredParticipantIDs: updated.requiredParticipantIDs
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [original]))],
      updateDetailsResults: [.success(updated)],
      cancelResults: [.success(cancelled)]
    )
    var changeCount = 0
    let model = EventDetailModel(
      eventID: original.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate),
      onEventChanged: { changeCount += 1 }
    )

    await model.reload()
    XCTAssertTrue(model.canManageEvent)

    let didUpdate = await model.updateDetails(
      title: updated.title,
      capacity: updated.capacity
    )
    XCTAssertTrue(didUpdate)
    XCTAssertEqual(model.currentEvent, updated)
    XCTAssertEqual(
      repository.updateDetailsCalls,
      [
        DetailUpdateCall(
          eventID: original.id,
          input: EventDetailsUpdateInput(
            title: updated.title,
            capacity: updated.capacity
          ),
          actingUserID: currentUserID
        ),
      ]
    )

    let didCancel = await model.cancelEvent()
    XCTAssertTrue(didCancel)
    XCTAssertEqual(model.currentEvent, cancelled)
    XCTAssertFalse(model.canManageEvent)
    XCTAssertFalse(model.canJoinWaitlist)
    XCTAssertFalse(model.hasPendingReminderTargets)
    XCTAssertEqual(
      repository.cancelCalls,
      [DetailActorCall(eventID: original.id, actingUserID: currentUserID)]
    )
    XCTAssertEqual(repository.mutationCallCount, 2)
    XCTAssertEqual(changeCount, 2)
  }

  @MainActor
  func testExternalRescheduleClearsStaleDetailFeedback() async throws {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let original = try XCTUnwrap(DemoScenarios.standard.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [original]))],
      respondResults: [.failure(EventBrowsingTestError.loadFailed)]
    )
    var changeCount = 0
    let model = EventDetailModel(
      eventID: original.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      onEventChanged: { changeCount += 1 }
    )

    await model.reload()
    await model.respond(with: .declined)
    XCTAssertEqual(model.actionNotice, .actionFailed)
    model.beginReminder()
    XCTAssertNotNil(model.reminderFlow)

    let rescheduled = try Event(
      id: original.id,
      groupID: original.groupID,
      creatorID: original.creatorID,
      lifecycle: original.lifecycle,
      title: original.title,
      start: original.start.addingTimeInterval(3_600),
      end: original.end.addingTimeInterval(3_600),
      capacity: original.capacity,
      participants: original.participants.map {
        EventParticipant(
          userID: $0.userID,
          status: $0.userID == original.creatorID ? .attending : .pending
        )
      },
      requiredParticipantIDs: original.requiredParticipantIDs
    )

    model.applyExternalMutation(rescheduled)

    XCTAssertEqual(model.currentEvent, rescheduled)
    XCTAssertNil(model.actionNotice)
    XCTAssertNil(model.reminderFlow)
    XCTAssertEqual(changeCount, 2)
  }

  @MainActor
  func testCancelledDetailBlocksAllParticipantAndOrganizerCommands()
    async throws
  {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let active = try XCTUnwrap(DemoScenarios.standard.events.first)
    let cancelled = try Event(
      id: active.id,
      groupID: active.groupID,
      creatorID: active.creatorID,
      lifecycle: .cancelled,
      title: active.title,
      start: active.start,
      end: active.end,
      capacity: active.capacity,
      participants: active.participants,
      requiredParticipantIDs: active.requiredParticipantIDs
    )
    let otherParticipantID = try XCTUnwrap(
      cancelled.participants.first(where: {
        $0.userID != currentUserID
      })?.userID
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [cancelled]))]
    )
    let model = EventDetailModel(
      eventID: cancelled.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    await model.respond(with: .declined)
    await model.joinWaitlist()
    await model.leaveWaitlist()
    await model.reviewWaitlist(
      participantID: otherParticipantID,
      decision: .approve
    )
    await model.respondToWaitlistOffer(with: .accept)
    model.beginReminder()
    let didUpdate = await model.updateDetails(title: "변경", capacity: 5)
    let didCancel = await model.cancelEvent()

    XCTAssertEqual(model.currentEvent, cancelled)
    XCTAssertFalse(model.canManageEvent)
    XCTAssertFalse(model.canJoinWaitlist)
    XCTAssertFalse(model.hasPendingReminderTargets)
    XCTAssertNil(model.reminderFlow)
    XCTAssertFalse(didUpdate)
    XCTAssertFalse(didCancel)
    XCTAssertEqual(repository.mutationCallCount, 0)
  }

  @MainActor
  func testCreatorReminderFlowFiltersPendingTargetsAndResetsOnDismiss()
    async throws
  {
    let scenario = DemoScenarios.standard
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let pendingParticipant = try XCTUnwrap(
      event.participants.first(where: { $0.status == .pending })
    )
    let pendingUser = try XCTUnwrap(
      catalog.user(withID: pendingParticipant.userID)
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))]
    )
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository
    )

    await model.reload()
    model.beginReminder()

    var flow = try XCTUnwrap(model.reminderFlow)
    XCTAssertEqual(
      flow.targets,
      [ReminderTarget(id: pendingUser.id, displayName: pendingUser.displayName)]
    )
    XCTAssertEqual(flow.selectedTargetIDs, [pendingUser.id])
    XCTAssertEqual(flow.stage, .selecting)

    model.setReminderTarget(pendingUser.id, isSelected: false)
    model.showReminderPreview()
    XCTAssertEqual(model.reminderFlow?.stage, .selecting)

    model.setReminderTarget(pendingUser.id, isSelected: true)
    model.showReminderPreview()

    flow = try XCTUnwrap(model.reminderFlow)
    guard case .preview(let preview) = flow.stage else {
      XCTFail("선택한 대상의 리마인더 미리보기가 필요합니다.")
      return
    }
    XCTAssertEqual(preview.targetIDs, [pendingUser.id])
    XCTAssertEqual(preview.targetNames, [pendingUser.displayName])
    XCTAssertEqual(
      preview.message,
      "‘프로젝트 킥오프’ 모임 참석 여부를 알려 주세요.\n일시: 3월 3일 (화) 18:00–19:00"
    )

    model.showMockReminderSuccess()

    flow = try XCTUnwrap(model.reminderFlow)
    guard case .success(let successPreview) = flow.stage else {
      XCTFail("모의 전송 성공 상태가 필요합니다.")
      return
    }
    XCTAssertEqual(successPreview, preview)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertEqual(repository.mutationCallCount, 0)

    model.resetReminderFlow()
    XCTAssertNil(model.reminderFlow)

    model.beginReminder()
    flow = try XCTUnwrap(model.reminderFlow)
    XCTAssertEqual(flow.stage, .selecting)
    XCTAssertEqual(flow.selectedTargetIDs, [pendingUser.id])
  }

  @MainActor
  func testNonCreatorCannotBeginReminderFlow() async throws {
    let scenario = DemoScenarios.capacityFull
    let catalog = scenario.catalog
    let event = try XCTUnwrap(scenario.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))]
    )
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: catalog.currentUser.id,
      catalog: catalog,
      eventRepository: repository
    )

    await model.reload()
    model.beginReminder()

    XCTAssertNil(model.reminderFlow)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertEqual(repository.mutationCallCount, 0)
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
    XCTAssertEqual(
      EventPresentation.waitlistStateText(.requested),
      "승인 대기"
    )
    XCTAssertEqual(
      EventPresentation.waitlistStateText(.approved),
      "승인됨 · 좌석 대기"
    )
    XCTAssertEqual(
      EventPresentation.waitlistStateText(
        .offered(expiresAt: MoyeobaTime.testReferenceDate)
      ),
      "참석 제안 중, 응답 기한 3월 2일 (월) 09:00"
    )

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
      ],
      requiredParticipantIDs: [unknownCreatorID]
    )
    XCTAssertEqual(
      EventPresentation.creatorName(for: unknownEvent, catalog: catalog),
      "알 수 없음"
    )
    XCTAssertEqual(
      EventPresentation.groupName(for: unknownEvent, catalog: catalog),
      "알 수 없는 그룹"
    )

    let offeredEvent = try XCTUnwrap(
      DemoScenarios.currentUserOffered.events.first
    )
    XCTAssertEqual(
      EventPresentation.capacityText(for: offeredEvent),
      "참석 1명, 제안 예약 1명, 정원 2명"
    )
    XCTAssertTrue(
      EventPresentation.accessibilitySummary(
        for: offeredEvent,
        catalog: catalog,
        currentUserID: currentUserID
      ).contains("대기 상태 참석 제안 중")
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
    let shifted = try DemoScenarios.standard(relativeTo: referenceDate)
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
      try DemoScenarios.standard(relativeTo: MoyeobaTime.testReferenceDate),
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
        participantIDs: [catalog.currentUser.id],
        requiredParticipantIDs: [catalog.currentUser.id]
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
      ? [
        WaitlistEntry(
          participantID: currentUserID,
          requestedAt: start.addingTimeInterval(-3_600)
        ),
      ]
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
      requiredParticipantIDs: [creatorID],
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

private struct DetailRespondCall: Equatable {
  let eventID: UUID
  let response: AttendanceResponse
  let actingUserID: UUID
}

private struct DetailActorCall: Equatable {
  let eventID: UUID
  let actingUserID: UUID
}

private struct DetailWaitlistReviewCall: Equatable {
  let eventID: UUID
  let participantID: UUID
  let decision: WaitlistReviewDecision
  let actingUserID: UUID
}

private struct DetailWaitlistOfferCall: Equatable {
  let eventID: UUID
  let response: WaitlistOfferResponse
  let actingUserID: UUID
}

private struct DetailUpdateCall: Equatable {
  let eventID: UUID
  let input: EventDetailsUpdateInput
  let actingUserID: UUID
}

private struct DetailRescheduleCall: Equatable {
  let eventID: UUID
  let input: EventRescheduleInput
  let actingUserID: UUID
}

@MainActor
private final class BrowsingEventRepositorySpy: EventRepository {
  private var responses: [Result<EventSnapshot, Error>]
  private var respondResults: [Result<AttendanceChangeResult, Error>]
  private var joinWaitlistResults: [Result<Event, Error>]
  private var leaveWaitlistResults: [Result<Event, Error>]
  private var reviewWaitlistResults: [Result<Event, Error>]
  private var waitlistOfferResults: [
    Result<WaitlistOfferResponseResult, Error>
  ]
  private var updateDetailsResults: [Result<Event, Error>]
  private var rescheduleResults: [Result<Event, Error>]
  private var cancelResults: [Result<Event, Error>]
  private(set) var snapshotCallCount = 0
  private(set) var createCallCount = 0
  private(set) var respondCalls: [DetailRespondCall] = []
  private(set) var joinWaitlistCalls: [DetailActorCall] = []
  private(set) var leaveWaitlistCalls: [DetailActorCall] = []
  private(set) var reviewWaitlistCalls: [DetailWaitlistReviewCall] = []
  private(set) var waitlistOfferCalls: [DetailWaitlistOfferCall] = []
  private(set) var updateDetailsCalls: [DetailUpdateCall] = []
  private(set) var rescheduleCalls: [DetailRescheduleCall] = []
  private(set) var cancelCalls: [DetailActorCall] = []

  var mutationCallCount: Int {
    createCallCount
      + respondCalls.count
      + joinWaitlistCalls.count
      + leaveWaitlistCalls.count
      + reviewWaitlistCalls.count
      + waitlistOfferCalls.count
      + updateDetailsCalls.count
      + rescheduleCalls.count
      + cancelCalls.count
  }

  init(
    responses: [Result<EventSnapshot, Error>],
    respondResults: [Result<AttendanceChangeResult, Error>] = [],
    joinWaitlistResults: [Result<Event, Error>] = [],
    leaveWaitlistResults: [Result<Event, Error>] = [],
    reviewWaitlistResults: [Result<Event, Error>] = [],
    waitlistOfferResults: [
      Result<WaitlistOfferResponseResult, Error>
    ] = [],
    updateDetailsResults: [Result<Event, Error>] = [],
    rescheduleResults: [Result<Event, Error>] = [],
    cancelResults: [Result<Event, Error>] = []
  ) {
    self.responses = responses
    self.respondResults = respondResults
    self.joinWaitlistResults = joinWaitlistResults
    self.leaveWaitlistResults = leaveWaitlistResults
    self.reviewWaitlistResults = reviewWaitlistResults
    self.waitlistOfferResults = waitlistOfferResults
    self.updateDetailsResults = updateDetailsResults
    self.rescheduleResults = rescheduleResults
    self.cancelResults = cancelResults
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
    createCallCount += 1
    throw EventBrowsingTestError.unsupportedMutation
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    respondCalls.append(
      DetailRespondCall(
        eventID: eventID,
        response: response,
        actingUserID: actingUserID
      )
    )
    guard !respondResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try respondResults.removeFirst().get()
  }

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    updateDetailsCalls.append(
      DetailUpdateCall(
        eventID: eventID,
        input: input,
        actingUserID: actingUserID
      )
    )
    guard !updateDetailsResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try updateDetailsResults.removeFirst().get()
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    rescheduleCalls.append(
      DetailRescheduleCall(
        eventID: eventID,
        input: input,
        actingUserID: actingUserID
      )
    )
    guard !rescheduleResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try rescheduleResults.removeFirst().get()
  }

  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    cancelCalls.append(
      DetailActorCall(eventID: eventID, actingUserID: actingUserID)
    )
    guard !cancelResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try cancelResults.removeFirst().get()
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    joinWaitlistCalls.append(
      DetailActorCall(eventID: eventID, actingUserID: actingUserID)
    )
    guard !joinWaitlistResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try joinWaitlistResults.removeFirst().get()
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    leaveWaitlistCalls.append(
      DetailActorCall(eventID: eventID, actingUserID: actingUserID)
    )
    guard !leaveWaitlistResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try leaveWaitlistResults.removeFirst().get()
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    reviewWaitlistCalls.append(
      DetailWaitlistReviewCall(
        eventID: eventID,
        participantID: participantID,
        decision: decision,
        actingUserID: actingUserID
      )
    )
    guard !reviewWaitlistResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try reviewWaitlistResults.removeFirst().get()
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    waitlistOfferCalls.append(
      DetailWaitlistOfferCall(
        eventID: eventID,
        response: response,
        actingUserID: actingUserID
      )
    )
    guard !waitlistOfferResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try waitlistOfferResults.removeFirst().get()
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

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func cancel(
    eventID: UUID,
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
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    throw EventBrowsingTestError.unsupportedMutation
  }
}

private final class ManualBrowsingTestClock: @unchecked Sendable {
  private let lock = NSLock()
  private var value: Date
  private var sleepers:
    [(
      deadline: Date,
      continuation: CheckedContinuation<Void, Never>
    )] = []
  private var sleepWaiters: [CheckedContinuation<Void, Never>] = []

  init(_ value: Date) {
    self.value = value
  }

  var clock: AppClock {
    AppClock.custom(
      now: { [self] in current() },
      sleepUntil: { [self] deadline in
        await sleep(until: deadline)
      }
    )
  }

  func set(_ value: Date) {
    let continuations: [CheckedContinuation<Void, Never>] = lock.withLock {
      self.value = value
      let ready = sleepers.filter { $0.deadline <= value }
      sleepers.removeAll { $0.deadline <= value }
      return ready.map(\.continuation)
    }
    for continuation in continuations {
      continuation.resume()
    }
  }

  func waitUntilSleeping() async {
    let alreadySleeping = lock.withLock { !sleepers.isEmpty }
    guard !alreadySleeping else { return }
    await withCheckedContinuation { continuation in
      lock.withLock {
        sleepWaiters.append(continuation)
      }
    }
  }

  private func sleep(until deadline: Date) async {
    await withCheckedContinuation { continuation in
      let waiters: [CheckedContinuation<Void, Never>] = lock.withLock {
        guard value < deadline else {
          continuation.resume()
          return []
        }
        sleepers.append((deadline, continuation))
        let waiters = sleepWaiters
        sleepWaiters.removeAll()
        return waiters
      }
      for waiter in waiters {
        waiter.resume()
      }
    }
  }

  private func current() -> Date {
    lock.withLock { value }
  }
}
