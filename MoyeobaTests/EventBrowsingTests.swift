import Foundation
import XCTest

@testable import Moyeoba

final class EventBrowsingTests: XCTestCase {
  @MainActor
  func testHomeLoadsUpcomingActivitiesAndCoordinatingSessions()
    async throws
  {
    let scenario = DemoScenarios.accessibilityCoordinatingSession
    let environment = try AppEnvironment.demo(
      scenario: scenario,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let model = HomeTabModel(
      eventRepository: environment.eventRepository,
      schedulingSessionRepository:
        environment.schedulingSessionRepository,
      clock: environment.clock
    )

    await model.reload()

    guard case .loaded(let snapshot) = model.phase else {
      return XCTFail("Expected a loaded home snapshot")
    }
    XCTAssertEqual(
      snapshot.coordinatingSessions.map(\.id),
      scenario.schedulingSessions.map(\.id)
    )
    XCTAssertTrue(
      snapshot.upcomingEvents.allSatisfy {
        $0.lifecycle == .active
          && $0.start >= MoyeobaTime.testReferenceDate
      }
    )
    XCTAssertEqual(
      Set(snapshot.coordinatingSessions.map(\.session.groupID)),
      Set(scenario.schedulingSessions.map(\.groupID))
    )
  }

  @MainActor
  func testHomeUpcomingActivitiesExcludeStartedAndCancelledEventsAndUseStableOrder()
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
    let cancelled = try Event(
      id: uuid(716),
      groupID: future.groupID,
      creatorID: future.creatorID,
      lifecycle: .cancelled,
      title: "취소된 활동",
      start: future.start.addingTimeInterval(60),
      end: future.end.addingTimeInterval(60),
      capacity: future.capacity,
      participants: future.participants,
      waitlist: future.waitlist
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(
          EventSnapshot(
            events: [
              future,
              sameTimesHigherID,
              cancelled,
              laterEndingAtNow,
              ongoing,
              earlierEndingAtNow,
              past,
            ]
          )
        )
      ]
    )
    let model = HomeTabModel(
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()

    guard case .loaded(let snapshot) = model.phase else {
      return XCTFail("Expected a loaded home snapshot")
    }
    XCTAssertEqual(
      snapshot.upcomingEvents.map(\.id),
      [
        earlierEndingAtNow.id,
        laterEndingAtNow.id,
        sameTimesHigherID.id,
        future.id,
      ]
    )
    XCTAssertTrue(snapshot.coordinatingSessions.isEmpty)
  }

  @MainActor
  func testHomeReloadFailureRecovers() async throws {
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

    await model.reload()
    XCTAssertEqual(model.phase, .failed)

    await model.reload()
    XCTAssertEqual(
      model.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [event],
          coordinatingSessions: []
        )
      )
    )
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
        .success(EventSnapshot(events: [initial]))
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
    XCTAssertEqual(
      model.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [latest],
          coordinatingSessions: []
        )
      )
    )

    repository.resumePending(
      at: 0,
      with: .success(EventSnapshot(events: [stale]))
    )
    await staleReload.value
    XCTAssertEqual(
      model.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [latest],
          coordinatingSessions: []
        )
      )
    )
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
        .success(EventSnapshot(events: [initial]))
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
    XCTAssertEqual(
      model.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [initial],
          coordinatingSessions: []
        )
      )
    )

    repository.resumePending(
      at: 0,
      with: .success(EventSnapshot(events: [stale]))
    )
    await staleReload.value
    XCTAssertEqual(
      model.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [initial],
          coordinatingSessions: []
        )
      )
    )
  }

  @MainActor
  func testDetailRecoversFromLoadFailure() async throws {
    let event = try XCTUnwrap(DemoScenarios.standard.events.first)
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
  func testDetailCapacityFullJoinThenWaitlistFlowUsesRecordAbsence()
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
      clock: .fixed(MoyeobaTime.testReferenceDate),
      onEventChanged: { eventChangeNotificationCount += 1 }
    )

    await model.reload()
    XCTAssertEqual(model.phase, .loaded(event))

    await model.join()

    XCTAssertEqual(model.actionNotice, .capacityFull)
    XCTAssertNil(model.currentAttendanceStatus)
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
        )
      ]
    )
    XCTAssertNil(model.actionNotice)
    XCTAssertEqual(eventChangeNotificationCount, 2)

    await model.leaveWaitlist()

    XCTAssertNil(model.currentAttendanceStatus)
    XCTAssertEqual(model.currentEvent?.waitlist, [])
    XCTAssertTrue(model.canJoinWaitlist)
    XCTAssertEqual(eventChangeNotificationCount, 3)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertNil(model.actionNotice)
  }

  @MainActor
  func testDetailReloadClearsStaleCapacityFullNoticeWhenSeatOpens()
    async throws
  {
    let scenario = DemoScenarios.capacityFull
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let fullEvent = try XCTUnwrap(scenario.events.first)
    let availableEvent = try Event(
      id: fullEvent.id,
      groupID: fullEvent.groupID,
      creatorID: fullEvent.creatorID,
      lifecycle: fullEvent.lifecycle,
      title: fullEvent.title,
      location: fullEvent.location,
      start: fullEvent.start,
      end: fullEvent.end,
      capacity: try XCTUnwrap(fullEvent.capacity) + 1,
      participants: fullEvent.participants,
      waitlist: fullEvent.waitlist
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [
        .success(EventSnapshot(events: [availableEvent])),
        .success(EventSnapshot(events: [availableEvent])),
      ],
      joinResults: [.success(.capacityFull(fullEvent))]
    )
    let model = EventDetailModel(
      eventID: fullEvent.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    await model.join()

    XCTAssertEqual(model.actionNotice, .capacityFull)
    XCTAssertTrue(model.canJoinWaitlist)

    await model.reload()

    XCTAssertEqual(model.currentEvent, availableEvent)
    XCTAssertFalse(model.canJoinWaitlist)
    XCTAssertNil(model.actionNotice)
  }

  @MainActor
  func testDetailRejectsDirectJoinWhileCurrentUserIsWaitlisted()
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
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    await model.join()

    XCTAssertEqual(model.phase, .loaded(event))
    XCTAssertEqual(model.currentAttendanceStatus, .waitlisted)
    XCTAssertEqual(model.actionNotice, .cancelWaitlistFirst)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertTrue(repository.joinCalls.isEmpty)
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
        )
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
        )
      ]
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
        )
      ]
    )
  }

  @MainActor
  func testDetailLeaveFailurePreservesLoadedEventAndRecordsRequest()
    async throws
  {
    let scenario = DemoScenarios.standard
    let catalog = scenario.catalog
    let currentUserID = catalog.currentUser.id
    let event = try XCTUnwrap(scenario.events.first)
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [event]))],
      leaveResults: [.failure(EventBrowsingTestError.loadFailed)]
    )
    let model = EventDetailModel(
      eventID: event.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    await model.leave()

    XCTAssertEqual(model.phase, .loaded(event))
    XCTAssertEqual(model.currentAttendanceStatus, .attending)
    XCTAssertEqual(model.actionNotice, .actionFailed)
    XCTAssertEqual(model.mutationState, .idle)
    XCTAssertEqual(repository.snapshotCallCount, 1)
    XCTAssertEqual(
      repository.leaveCalls,
      [
        DetailActorCall(
          eventID: event.id,
          actingUserID: currentUserID
        )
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
      location: "회의실 B",
      start: original.start,
      end: original.end,
      capacity: (original.capacity ?? original.attendingCount) + 1,
      participants: original.participants,
      waitlist: original.waitlist
    )
    let cancelled = try Event(
      id: updated.id,
      groupID: updated.groupID,
      creatorID: updated.creatorID,
      lifecycle: .cancelled,
      title: updated.title,
      location: updated.location,
      start: updated.start,
      end: updated.end,
      capacity: updated.capacity,
      participants: updated.participants,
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
      location: updated.location,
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
            location: updated.location,
            capacity: updated.capacity
          ),
          actingUserID: currentUserID
        )
      ]
    )

    let didCancel = await model.cancelEvent()
    XCTAssertTrue(didCancel)
    XCTAssertEqual(model.currentEvent, cancelled)
    XCTAssertFalse(model.canManageEvent)
    XCTAssertFalse(model.canJoinWaitlist)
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
      leaveResults: [.failure(EventBrowsingTestError.loadFailed)]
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
    await model.leave()
    XCTAssertEqual(model.actionNotice, .actionFailed)

    let rescheduled = try Event(
      id: original.id,
      groupID: original.groupID,
      creatorID: original.creatorID,
      lifecycle: original.lifecycle,
      title: original.title,
      location: original.location,
      start: original.start.addingTimeInterval(3_600),
      end: original.end.addingTimeInterval(3_600),
      capacity: original.capacity,
      participants: original.participants.filter { $0.status == .attending },
    )

    model.applyExternalMutation(rescheduled)

    XCTAssertEqual(model.currentEvent, rescheduled)
    XCTAssertNil(model.actionNotice)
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
    await model.join()
    await model.leave()
    await model.joinWaitlist()
    await model.leaveWaitlist()
    await model.reviewWaitlist(
      participantID: otherParticipantID,
      decision: .approve
    )
    await model.respondToWaitlistOffer(with: .accept)
    let didUpdate = await model.updateDetails(
      title: "변경",
      location: nil,
      capacity: 5
    )
    let didCancel = await model.cancelEvent()

    XCTAssertEqual(model.currentEvent, cancelled)
    XCTAssertFalse(model.canManageEvent)
    XCTAssertFalse(model.canJoinWaitlist)
    XCTAssertFalse(didUpdate)
    XCTAssertFalse(didCancel)
    XCTAssertEqual(repository.mutationCallCount, 0)
  }

  @MainActor
  func testEndedDetailIsReadOnlyAtExactEndBoundary() async throws {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let source = try XCTUnwrap(DemoScenarios.standard.events.first)
    let ended = try Event(
      id: source.id,
      groupID: source.groupID,
      creatorID: source.creatorID,
      lifecycle: .active,
      title: source.title,
      location: source.location,
      start: MoyeobaTime.testReferenceDate.addingTimeInterval(-3_600),
      end: MoyeobaTime.testReferenceDate,
      capacity: source.capacity,
      participants: source.participants.filter { $0.userID != currentUserID },
      waitlist: source.waitlist
    )
    let repository = BrowsingEventRepositorySpy(
      responses: [.success(EventSnapshot(events: [ended]))]
    )
    let model = EventDetailModel(
      eventID: ended.id,
      currentUserID: currentUserID,
      catalog: catalog,
      eventRepository: repository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await model.reload()
    await model.join()
    let didUpdate = await model.updateDetails(
      title: "변경",
      location: nil,
      capacity: 5
    )
    let didCancel = await model.cancelEvent()

    XCTAssertTrue(model.hasEnded)
    XCTAssertFalse(model.canManageEvent)
    XCTAssertFalse(model.canJoinWaitlist)
    XCTAssertFalse(didUpdate)
    XCTAssertFalse(didCancel)
    XCTAssertEqual(repository.mutationCallCount, 0)
  }

  func testPresentationMapsAttendanceCreatorAndFallbacks() throws {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let otherUserID = try XCTUnwrap(
      catalog.users.first(where: { $0.id != currentUserID })?.id
    )
    let statusCases: [(AttendanceStatus?, String)] = [
      (.attending, "참여 중"),
      (.waitlisted, "대기 중"),
      (nil, "미참여"),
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
      "내가 만든 활동"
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
      "미참여"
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
        EventParticipant(userID: unknownCreatorID, status: .attending)
      ],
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
      "참여 1명, 제안 예약 1명, 정원 2명"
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
  func testHomeReloadsTheSharedRepositoryAfterCreation() async throws {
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
    await homeModel.reload()
    XCTAssertEqual(
      homeModel.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [],
          coordinatingSessions: []
        )
      )
    )

    let catalog = environment.catalog
    let eventStart = date(year: 2026, month: 3, day: 3, hour: 18)
    _ = try await environment.eventRepository.create(
      EventCreationInput(
        groupID: try XCTUnwrap(catalog.groups.first?.id),
        creatorID: catalog.currentUser.id,
        title: "공유 저장소 모임",
        location: nil,
        start: eventStart,
        end: date(year: 2026, month: 3, day: 3, hour: 19),
        capacity: 4
      ),
      actingUserID: catalog.currentUser.id
    )

    await homeModel.reload()
    guard case .loaded(let snapshot) = homeModel.phase else {
      return XCTFail("Expected a loaded home snapshot")
    }
    XCTAssertEqual(snapshot.upcomingEvents.map(\.id), [eventID])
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
      EventParticipant(userID: creatorID, status: .attending)
    ]
    if creatorID == currentUserID {
      participants = [
        EventParticipant(
          userID: currentUserID,
          status: currentUserStatus ?? .attending
        )
      ]
    } else if let currentUserStatus {
      participants.append(
        EventParticipant(userID: currentUserID, status: currentUserStatus)
      )
    }
    let waitlist =
      currentUserStatus == .waitlisted
      ? [
        WaitlistEntry(
          participantID: currentUserID,
          requestedAt: start.addingTimeInterval(-3_600)
        )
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
  private var joinResults: [Result<EventJoinResult, Error>]
  private var leaveResults: [Result<Event, Error>]
  private var joinWaitlistResults: [Result<Event, Error>]
  private var leaveWaitlistResults: [Result<Event, Error>]
  private var reviewWaitlistResults: [Result<Event, Error>]
  private var waitlistOfferResults: [Result<WaitlistOfferResponseResult, Error>]
  private var updateDetailsResults: [Result<Event, Error>]
  private var rescheduleResults: [Result<Event, Error>]
  private var cancelResults: [Result<Event, Error>]
  private(set) var snapshotCallCount = 0
  private(set) var createCallCount = 0
  private(set) var joinCalls: [DetailActorCall] = []
  private(set) var leaveCalls: [DetailActorCall] = []
  private(set) var joinWaitlistCalls: [DetailActorCall] = []
  private(set) var leaveWaitlistCalls: [DetailActorCall] = []
  private(set) var reviewWaitlistCalls: [DetailWaitlistReviewCall] = []
  private(set) var waitlistOfferCalls: [DetailWaitlistOfferCall] = []
  private(set) var updateDetailsCalls: [DetailUpdateCall] = []
  private(set) var rescheduleCalls: [DetailRescheduleCall] = []
  private(set) var cancelCalls: [DetailActorCall] = []

  var mutationCallCount: Int {
    createCallCount
      + joinCalls.count
      + leaveCalls.count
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
    joinResults: [Result<EventJoinResult, Error>] = [],
    leaveResults: [Result<Event, Error>] = [],
    joinWaitlistResults: [Result<Event, Error>] = [],
    leaveWaitlistResults: [Result<Event, Error>] = [],
    reviewWaitlistResults: [Result<Event, Error>] = [],
    waitlistOfferResults: [Result<WaitlistOfferResponseResult, Error>] = [],
    updateDetailsResults: [Result<Event, Error>] = [],
    rescheduleResults: [Result<Event, Error>] = [],
    cancelResults: [Result<Event, Error>] = []
  ) {
    self.responses = responses
    self.joinResults = joinResults
    self.leaveResults = leaveResults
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

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    joinCalls.append(
      DetailActorCall(eventID: eventID, actingUserID: actingUserID)
    )
    guard !joinResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try joinResults.removeFirst().get()
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    leaveCalls.append(
      DetailActorCall(eventID: eventID, actingUserID: actingUserID)
    )
    guard !leaveResults.isEmpty else {
      throw EventBrowsingTestError.unsupportedMutation
    }
    return try leaveResults.removeFirst().get()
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
  private var pendingCountWaiters: [(count: Int, continuation: CheckedContinuation<Void, Never>)] =
    []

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

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    throw EventBrowsingTestError.unsupportedMutation
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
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
