import XCTest

@testable import Moyeoba

final class EventRepositoryTests: XCTestCase {
  @MainActor
  func testCreateBuildsCreatorOnlyFutureEventAndNormalizesLocation()
    async throws
  {
    let createdID = uuid(401)
    let repository = try repository(
      currentUserID: creatorID,
      generatedIDs: [createdID]
    )

    let created = try await repository.create(
      EventCreationInput(
        groupID: group.id,
        creatorID: creatorID,
        title: "새 활동",
        location: "  회의실 A  ",
        start: futureStart,
        end: futureEnd,
        capacity: nil
      ),
      actingUserID: creatorID
    )

    XCTAssertEqual(created.id, createdID)
    XCTAssertEqual(created.location, "회의실 A")
    XCTAssertNil(created.capacity)
    XCTAssertEqual(
      created.participants,
      [EventParticipant(userID: creatorID, status: .attending)]
    )
    XCTAssertEqual(created.lifecycle, .active)
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [created])
  }

  @MainActor
  func testCreateValidatesStartBoundaryMembershipAndGeneratedIdentityAtomically()
    async throws
  {
    let generatedID = uuid(402)
    let pastRepository = try repository(
      currentUserID: creatorID,
      generatedIDs: [generatedID]
    )
    await assertRepositoryError(.startInPast) {
      try await pastRepository.create(
        self.creationInput(start: self.now.addingTimeInterval(-1)),
        actingUserID: self.creatorID
      )
    }
    let pastSnapshot = try await pastRepository.snapshot()
    XCTAssertTrue(pastSnapshot.events.isEmpty)

    let boundaryRepository = try repository(
      currentUserID: creatorID,
      generatedIDs: [uuid(403)]
    )
    let boundaryEvent = try await boundaryRepository.create(
      creationInput(start: now),
      actingUserID: creatorID
    )
    XCTAssertEqual(boundaryEvent.start, now)

    let outsiderID = uuid(999)
    let outsiderRepository = try repository(
      currentUserID: outsiderID,
      generatedIDs: [uuid(404)]
    )
    await assertRepositoryError(.currentUserNotGroupMember(group.id)) {
      try await outsiderRepository.create(
        self.creationInput(creatorID: outsiderID),
        actingUserID: outsiderID
      )
    }
    let outsiderSnapshot = try await outsiderRepository.snapshot()
    XCTAssertTrue(outsiderSnapshot.events.isEmpty)

    let existing = try makeEvent(id: generatedID)
    let collisionRepository = try repository(
      currentUserID: creatorID,
      events: [existing],
      generatedIDs: [generatedID]
    )
    await assertRepositoryError(.generatedEventIDCollision(generatedID)) {
      try await collisionRepository.create(
        self.creationInput(),
        actingUserID: self.creatorID
      )
    }
    let collisionSnapshot = try await collisionRepository.snapshot()
    XCTAssertEqual(collisionSnapshot.events, [existing])
  }

  @MainActor
  func testCreateRejectsInvalidInputsWithoutMutation() async throws {
    let repository = try repository(
      currentUserID: creatorID,
      generatedIDs: [uuid(404), uuid(405), uuid(406)]
    )

    await assertRepositoryError(.emptyTitle) {
      try await repository.create(
        self.creationInput(title: "   "),
        actingUserID: self.creatorID
      )
    }
    await assertRepositoryError(.invalidInterval) {
      try await repository.create(
        self.creationInput(start: self.futureEnd, end: self.futureStart),
        actingUserID: self.creatorID
      )
    }
    await assertRepositoryError(.invalidCapacity) {
      try await repository.create(
        self.creationInput(capacity: 0),
        actingUserID: self.creatorID
      )
    }

    let snapshot = try await repository.snapshot()
    XCTAssertTrue(snapshot.events.isEmpty)
  }

  @MainActor
  func testJoinAndLeaveRoundTripUsesParticipationRecordAbsence()
    async throws
  {
    let memberID = otherMemberID(0)
    let original = try makeEvent(id: uuid(410), capacity: nil)
    let repository = try repository(
      currentUserID: memberID,
      events: [original]
    )

    let firstJoin = try await repository.join(
      eventID: original.id,
      actingUserID: memberID
    )
    guard case .joined(let joined) = firstJoin else {
      return XCTFail("Unlimited activity must accept a group member")
    }
    XCTAssertEqual(joined.participant(withID: memberID)?.status, .attending)

    let idempotentJoin = try await repository.join(
      eventID: original.id,
      actingUserID: memberID
    )
    XCTAssertEqual(idempotentJoin.event, joined)

    let left = try await repository.leave(
      eventID: original.id,
      actingUserID: memberID
    )
    XCTAssertNil(left.participant(withID: memberID))
    let idempotentLeave = try await repository.leave(
      eventID: original.id,
      actingUserID: memberID
    )
    XCTAssertEqual(idempotentLeave, left)
  }

  @MainActor
  func testFullJoinReturnsCapacityFullThenWaitlistMutatesBothRecordsAtomically()
    async throws
  {
    let memberID = otherMemberID(0)
    let original = try makeEvent(id: uuid(420), capacity: 1)
    let repository = try repository(
      currentUserID: memberID,
      events: [original]
    )

    let joinResult = try await repository.join(
      eventID: original.id,
      actingUserID: memberID
    )
    guard case .capacityFull(let unchanged) = joinResult else {
      return XCTFail("A full activity must return a typed capacity outcome")
    }
    XCTAssertEqual(unchanged, original)
    XCTAssertNil(unchanged.participant(withID: memberID))

    let waitlisted = try await repository.joinWaitlist(
      for: original.id,
      actingUserID: memberID
    )
    XCTAssertEqual(waitlisted.participant(withID: memberID)?.status, .waitlisted)
    XCTAssertEqual(
      waitlisted.waitlist,
      [WaitlistEntry(participantID: memberID, requestedAt: now)]
    )

    let left = try await repository.leaveWaitlist(
      for: original.id,
      actingUserID: memberID
    )
    XCTAssertNil(left.participant(withID: memberID))
    XCTAssertTrue(left.waitlist.isEmpty)
  }

  @MainActor
  func testWaitlistRequiresLimitedFullActivityAndAbsentParticipant()
    async throws
  {
    let memberID = otherMemberID(0)
    let unlimited = try makeEvent(id: uuid(430), capacity: nil)
    let unlimitedRepository = try repository(
      currentUserID: memberID,
      events: [unlimited]
    )
    await assertRepositoryError(.capacityAvailable) {
      try await unlimitedRepository.joinWaitlist(
        for: unlimited.id,
        actingUserID: memberID
      )
    }
    let unlimitedSnapshot = try await unlimitedRepository.snapshot()
    XCTAssertEqual(unlimitedSnapshot.events, [unlimited])

    let available = try makeEvent(id: uuid(431), capacity: 2)
    let availableRepository = try repository(
      currentUserID: memberID,
      events: [available]
    )
    await assertRepositoryError(.capacityAvailable) {
      try await availableRepository.joinWaitlist(
        for: available.id,
        actingUserID: memberID
      )
    }
    let availableSnapshot = try await availableRepository.snapshot()
    XCTAssertEqual(availableSnapshot.events, [available])

    let attending = try makeEvent(
      id: uuid(432),
      capacity: 2,
      attendingIDs: [creatorID, memberID]
    )
    let attendingRepository = try repository(
      currentUserID: memberID,
      events: [attending]
    )
    await assertRepositoryError(.invalidWaitlistSourceStatus(.attending)) {
      try await attendingRepository.joinWaitlist(
        for: attending.id,
        actingUserID: memberID
      )
    }
    let attendingSnapshot = try await attendingRepository.snapshot()
    XCTAssertEqual(attendingSnapshot.events, [attending])
  }

  @MainActor
  func testActiveOfferReservesSeatAgainstDirectJoinWithoutMutation()
    async throws
  {
    let offeredID = otherMemberID(0)
    let joiningID = otherMemberID(1)
    let offeredEntry = WaitlistEntry(
      participantID: offeredID,
      requestedAt: now.addingTimeInterval(-3_600),
      status: .offered(expiresAt: now.addingTimeInterval(3_600))
    )
    let event = try makeEvent(
      id: uuid(433),
      capacity: 2,
      waitlist: [offeredEntry]
    )
    let repository = try repository(
      currentUserID: joiningID,
      events: [event]
    )

    let result = try await repository.join(
      eventID: event.id,
      actingUserID: joiningID
    )

    XCTAssertEqual(result, .capacityFull(event))
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testWaitlistRequestsAtSameTimeUseIDTieBreakForApprovedOfferOrder()
    async throws
  {
    let orderedIDs = [otherMemberID(0), otherMemberID(1)].sorted {
      $0.uuidString < $1.uuidString
    }
    let lowerID = try XCTUnwrap(orderedIDs.first)
    let higherID = try XCTUnwrap(orderedIDs.last)
    let event = try makeEvent(id: uuid(434), capacity: 1)
    let higherRepository = try repository(
      currentUserID: higherID,
      events: [event]
    )
    let withHigher = try await higherRepository.joinWaitlist(
      for: event.id,
      actingUserID: higherID
    )
    let lowerRepository = try repository(
      currentUserID: lowerID,
      events: [withHigher]
    )

    let queued = try await lowerRepository.joinWaitlist(
      for: event.id,
      actingUserID: lowerID
    )

    XCTAssertEqual(queued.waitlist.map(\.participantID), orderedIDs)
    XCTAssertEqual(queued.waitlist.map(\.requestedAt), [now, now])

    let creatorRepository = try repository(
      currentUserID: creatorID,
      events: [queued]
    )
    _ = try await creatorRepository.reviewWaitlist(
      for: event.id,
      participantID: higherID,
      decision: .approve,
      actingUserID: creatorID
    )
    _ = try await creatorRepository.reviewWaitlist(
      for: event.id,
      participantID: lowerID,
      decision: .approve,
      actingUserID: creatorID
    )

    let withOffer = try await creatorRepository.leave(
      eventID: event.id,
      actingUserID: creatorID
    )

    XCTAssertEqual(
      withOffer.waitlistEntry(for: lowerID)?.status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
    XCTAssertEqual(
      withOffer.waitlistEntry(for: higherID)?.status,
      .approved
    )
  }

  @MainActor
  func testGroupOutsiderCannotJoinLeaveOrWaitlist() async throws {
    let outsiderID = uuid(998)
    let event = try makeEvent(id: uuid(440), capacity: 1)
    let repository = try repository(
      currentUserID: outsiderID,
      events: [event]
    )
    let expected = EventRepositoryError.currentUserNotGroupMember(group.id)

    await assertRepositoryError(expected) {
      try await repository.join(
        eventID: event.id,
        actingUserID: outsiderID
      )
    }
    await assertRepositoryError(expected) {
      try await repository.leave(
        eventID: event.id,
        actingUserID: outsiderID
      )
    }
    await assertRepositoryError(expected) {
      try await repository.joinWaitlist(
        for: event.id,
        actingUserID: outsiderID
      )
    }
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testWaitlistedParticipantMustCancelBeforeDirectParticipationCommands()
    async throws
  {
    let memberID = otherMemberID(0)
    let entry = WaitlistEntry(
      participantID: memberID,
      requestedAt: now.addingTimeInterval(-60)
    )
    let event = try makeEvent(
      id: uuid(450),
      capacity: 1,
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: memberID,
      events: [event]
    )

    await assertRepositoryError(.waitlistCancellationRequired) {
      try await repository.join(
        eventID: event.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.waitlistCancellationRequired) {
      try await repository.leave(
        eventID: event.id,
        actingUserID: memberID
      )
    }
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testOrganizerApprovesAndRejectsWaitlistRecords() async throws {
    let firstID = otherMemberID(0)
    let secondID = otherMemberID(1)
    let firstEntry = WaitlistEntry(
      participantID: firstID,
      requestedAt: now.addingTimeInterval(-120)
    )
    let secondEntry = WaitlistEntry(
      participantID: secondID,
      requestedAt: now.addingTimeInterval(-60)
    )
    let event = try makeEvent(
      id: uuid(460),
      capacity: 1,
      waitlist: [firstEntry, secondEntry]
    )
    let repository = try repository(
      currentUserID: creatorID,
      events: [event]
    )

    let approved = try await repository.reviewWaitlist(
      for: event.id,
      participantID: firstID,
      decision: .approve,
      actingUserID: creatorID
    )
    XCTAssertEqual(approved.waitlistEntry(for: firstID)?.status, .approved)

    let rejected = try await repository.reviewWaitlist(
      for: event.id,
      participantID: secondID,
      decision: .reject,
      actingUserID: creatorID
    )
    XCTAssertNil(rejected.participant(withID: secondID))
    XCTAssertNil(rejected.waitlistEntry(for: secondID))
  }

  @MainActor
  func testLeavingSeatOffersNextApprovedWaitlistEntry() async throws {
    let leavingID = otherMemberID(0)
    let waitingID = otherMemberID(1)
    let entry = WaitlistEntry(
      participantID: waitingID,
      requestedAt: now.addingTimeInterval(-60),
      status: .approved
    )
    let event = try makeEvent(
      id: uuid(470),
      capacity: 2,
      attendingIDs: [creatorID, leavingID],
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: leavingID,
      events: [event]
    )

    let updated = try await repository.leave(
      eventID: event.id,
      actingUserID: leavingID
    )

    XCTAssertNil(updated.participant(withID: leavingID))
    XCTAssertEqual(
      updated.waitlistEntry(for: waitingID)?.status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
  }

  @MainActor
  func testLeavingActiveOfferAdvancesNextApprovedEntry() async throws {
    let offeredID = otherMemberID(0)
    let nextID = otherMemberID(1)
    let offeredEntry = WaitlistEntry(
      participantID: offeredID,
      requestedAt: now.addingTimeInterval(-7_200),
      status: .offered(expiresAt: now.addingTimeInterval(3_600))
    )
    let nextEntry = WaitlistEntry(
      participantID: nextID,
      requestedAt: now.addingTimeInterval(-3_600),
      status: .approved
    )
    let event = try makeEvent(
      id: uuid(471),
      capacity: 2,
      waitlist: [offeredEntry, nextEntry]
    )
    let repository = try repository(
      currentUserID: offeredID,
      events: [event]
    )

    let updated = try await repository.leaveWaitlist(
      for: event.id,
      actingUserID: offeredID
    )

    XCTAssertNil(updated.participant(withID: offeredID))
    XCTAssertNil(updated.waitlistEntry(for: offeredID))
    XCTAssertEqual(
      updated.waitlistEntry(for: nextID)?.status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
  }

  @MainActor
  func testWaitlistOfferAcceptPromotesAndDeclineRemovesParticipant()
    async throws
  {
    let offeredID = otherMemberID(0)
    let offered = WaitlistEntry(
      participantID: offeredID,
      requestedAt: now.addingTimeInterval(-3_600),
      status: .offered(expiresAt: now.addingTimeInterval(3_600))
    )
    let event = try makeEvent(
      id: uuid(480),
      capacity: 2,
      waitlist: [offered]
    )

    let acceptingRepository = try repository(
      currentUserID: offeredID,
      events: [event]
    )
    let accepted = try await acceptingRepository.respondToWaitlistOffer(
      for: event.id,
      with: .accept,
      actingUserID: offeredID
    )
    XCTAssertEqual(accepted.resolution, .accepted)
    XCTAssertEqual(
      accepted.event.participant(withID: offeredID)?.status,
      .attending
    )
    XCTAssertNil(accepted.event.waitlistEntry(for: offeredID))

    let decliningRepository = try repository(
      currentUserID: offeredID,
      events: [event]
    )
    let declined = try await decliningRepository.respondToWaitlistOffer(
      for: event.id,
      with: .decline,
      actingUserID: offeredID
    )
    XCTAssertEqual(declined.resolution, .declined)
    XCTAssertNil(declined.event.participant(withID: offeredID))
    XCTAssertNil(declined.event.waitlistEntry(for: offeredID))
  }

  @MainActor
  func testExpiredOfferRemovesParticipantAndOffersNextApprovedEntry()
    async throws
  {
    let expiredID = otherMemberID(0)
    let nextID = otherMemberID(1)
    let expiredEntry = WaitlistEntry(
      participantID: expiredID,
      requestedAt: now.addingTimeInterval(-7_200),
      status: .offered(expiresAt: now)
    )
    let nextEntry = WaitlistEntry(
      participantID: nextID,
      requestedAt: now.addingTimeInterval(-3_600),
      status: .approved
    )
    let event = try makeEvent(
      id: uuid(490),
      capacity: 2,
      waitlist: [expiredEntry, nextEntry]
    )
    let repository = try repository(
      currentUserID: expiredID,
      events: [event]
    )

    let result = try await repository.respondToWaitlistOffer(
      for: event.id,
      with: .accept,
      actingUserID: expiredID
    )

    XCTAssertEqual(result.resolution, .expired)
    XCTAssertNil(result.event.participant(withID: expiredID))
    XCTAssertEqual(
      result.event.waitlistEntry(for: nextID)?.status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
  }

  @MainActor
  func testDisablingCapacityPromotesWaitlistAndPersistsDetails()
    async throws
  {
    let waitingID = otherMemberID(0)
    let entry = WaitlistEntry(
      participantID: waitingID,
      requestedAt: now.addingTimeInterval(-60)
    )
    let event = try makeEvent(
      id: uuid(500),
      title: "기존 활동",
      location: "회의실 A",
      capacity: 1,
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: creatorID,
      events: [event]
    )

    let updated = try await repository.updateDetails(
      for: event.id,
      with: EventDetailsUpdateInput(
        title: "수정 활동",
        location: "  회의실 B  ",
        capacity: nil
      ),
      actingUserID: creatorID
    )

    XCTAssertEqual(updated.title, "수정 활동")
    XCTAssertEqual(updated.location, "회의실 B")
    XCTAssertNil(updated.capacity)
    XCTAssertTrue(updated.waitlist.isEmpty)
    XCTAssertEqual(updated.participant(withID: waitingID)?.status, .attending)
  }

  @MainActor
  func testCapacityCannotShrinkBelowReservedSeatsWithoutMutation()
    async throws
  {
    let attendingID = otherMemberID(0)
    let offeredID = otherMemberID(1)
    let entry = WaitlistEntry(
      participantID: offeredID,
      requestedAt: now.addingTimeInterval(-3_600),
      status: .offered(expiresAt: now.addingTimeInterval(3_600))
    )
    let event = try makeEvent(
      id: uuid(510),
      capacity: 3,
      attendingIDs: [creatorID, attendingID],
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: creatorID,
      events: [event]
    )

    await assertRepositoryError(.eventCapacityExceeded) {
      try await repository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(
          title: event.title,
          location: event.location,
          capacity: 2
        ),
        actingUserID: self.creatorID
      )
    }
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testRescheduleRetainsAttendeesAndClearsWaitlist() async throws {
    let attendingID = otherMemberID(0)
    let waitingID = otherMemberID(1)
    let entry = WaitlistEntry(
      participantID: waitingID,
      requestedAt: now.addingTimeInterval(-60),
      status: .approved
    )
    let event = try makeEvent(
      id: uuid(520),
      location: "회의실 C",
      capacity: 3,
      attendingIDs: [attendingID],
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: creatorID,
      events: [event]
    )
    let newStart = futureStart.addingTimeInterval(24 * 60 * 60)
    let newEnd = newStart.addingTimeInterval(60 * 60)

    let rescheduled = try await repository.reschedule(
      eventID: event.id,
      to: EventRescheduleInput(start: newStart, end: newEnd),
      actingUserID: creatorID
    )

    XCTAssertEqual(rescheduled.start, newStart)
    XCTAssertEqual(rescheduled.end, newEnd)
    XCTAssertEqual(rescheduled.location, event.location)
    XCTAssertEqual(rescheduled.capacity, event.capacity)
    XCTAssertEqual(
      Set(rescheduled.participants.map(\.userID)),
      Set([attendingID])
    )
    XCTAssertNil(rescheduled.participant(withID: creatorID))
    XCTAssertTrue(rescheduled.waitlist.isEmpty)
  }

  @MainActor
  func testCancelRetainsAttendeesAndClearsWaitlist() async throws {
    let waitingID = otherMemberID(0)
    let entry = WaitlistEntry(
      participantID: waitingID,
      requestedAt: now.addingTimeInterval(-60)
    )
    let event = try makeEvent(
      id: uuid(530),
      capacity: 1,
      waitlist: [entry]
    )
    let repository = try repository(
      currentUserID: creatorID,
      events: [event]
    )

    let cancelled = try await repository.cancel(
      eventID: event.id,
      actingUserID: creatorID
    )

    XCTAssertEqual(cancelled.lifecycle, .cancelled)
    XCTAssertEqual(
      cancelled.participants,
      [EventParticipant(userID: creatorID, status: .attending)]
    )
    XCTAssertTrue(cancelled.waitlist.isEmpty)
  }

  @MainActor
  func testNonCreatorCannotManageEventAndEndedOrCancelledEventsRejectJoin()
    async throws
  {
    let memberID = otherMemberID(0)
    let event = try makeEvent(id: uuid(540))
    let memberRepository = try repository(
      currentUserID: memberID,
      events: [event]
    )
    await assertRepositoryError(.permissionDenied) {
      try await memberRepository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(
          title: "권한 없음",
          location: nil,
          capacity: nil
        ),
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.permissionDenied) {
      try await memberRepository.cancel(
        eventID: event.id,
        actingUserID: memberID
      )
    }

    let ended = try makeEvent(
      id: uuid(541),
      start: now.addingTimeInterval(-7_200),
      end: now
    )
    let endedRepository = try repository(
      currentUserID: memberID,
      events: [ended]
    )
    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.join(
        eventID: ended.id,
        actingUserID: memberID
      )
    }

    let cancelled = try makeEvent(
      id: uuid(542),
      lifecycle: .cancelled
    )
    let cancelledRepository = try repository(
      currentUserID: memberID,
      events: [cancelled]
    )
    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.join(
        eventID: cancelled.id,
        actingUserID: memberID
      )
    }
  }

  @MainActor
  func testEndedAndCancelledEventsRejectAllParticipationCommands()
    async throws
  {
    let memberID = otherMemberID(0)
    let ended = try makeEvent(
      id: uuid(543),
      start: now.addingTimeInterval(-7_200),
      end: now
    )
    let endedRepository = try repository(
      currentUserID: memberID,
      events: [ended]
    )

    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.join(
        eventID: ended.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.leave(
        eventID: ended.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.joinWaitlist(
        for: ended.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.leaveWaitlist(
        for: ended.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventEnded(ended.id)) {
      try await endedRepository.respondToWaitlistOffer(
        for: ended.id,
        with: .accept,
        actingUserID: memberID
      )
    }
    let endedSnapshot = try await endedRepository.snapshot()
    XCTAssertEqual(endedSnapshot.events, [ended])

    let cancelled = try makeEvent(
      id: uuid(544),
      lifecycle: .cancelled
    )
    let cancelledRepository = try repository(
      currentUserID: memberID,
      events: [cancelled]
    )

    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.join(
        eventID: cancelled.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.leave(
        eventID: cancelled.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.joinWaitlist(
        for: cancelled.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.leaveWaitlist(
        for: cancelled.id,
        actingUserID: memberID
      )
    }
    await assertRepositoryError(.eventCancelled(cancelled.id)) {
      try await cancelledRepository.respondToWaitlistOffer(
        for: cancelled.id,
        with: .accept,
        actingUserID: memberID
      )
    }
    let cancelledSnapshot = try await cancelledRepository.snapshot()
    XCTAssertEqual(cancelledSnapshot.events, [cancelled])
  }

  @MainActor
  func testRepositoryInitializationRejectsDuplicateGroupsAndForeignParticipants()
    throws
  {
    XCTAssertThrowsError(
      try InMemoryEventRepository(
        currentUserID: creatorID,
        groups: [group, group]
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .duplicateGroupID(self.group.id)
      )
    }

    let outsiderID = uuid(997)
    let invalidEvent = try Event(
      id: uuid(550),
      groupID: group.id,
      creatorID: creatorID,
      title: "잘못된 참여자",
      start: futureStart,
      end: futureEnd,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: outsiderID, status: .attending),
      ]
    )
    XCTAssertThrowsError(
      try InMemoryEventRepository(
        currentUserID: creatorID,
        groups: [group],
        events: [invalidEvent]
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .participantNotGroupMember(
          eventID: invalidEvent.id,
          participantID: outsiderID
        )
      )
    }

    let foreignCreatorID = uuid(996)
    let foreignCreatorEvent = try Event(
      id: uuid(551),
      groupID: group.id,
      creatorID: foreignCreatorID,
      title: "그룹 밖 소유자",
      start: futureStart,
      end: futureEnd,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending)
      ]
    )
    XCTAssertThrowsError(
      try InMemoryEventRepository(
        currentUserID: creatorID,
        groups: [group],
        events: [foreignCreatorEvent]
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventCreatorNotGroupMember(
          eventID: foreignCreatorEvent.id,
          creatorID: foreignCreatorID
        )
      )
    }
  }

  private var catalog: DemoCatalog { .standard }
  private var group: Group { catalog.groups[0] }
  private var creatorID: UUID { catalog.currentUser.id }
  private var now: Date { MoyeobaTime.testReferenceDate }
  private var futureStart: Date { now.addingTimeInterval(24 * 60 * 60) }
  private var futureEnd: Date { futureStart.addingTimeInterval(60 * 60) }

  private func otherMemberID(_ offset: Int) -> UUID {
    group.memberIDs.filter { $0 != creatorID }[offset]
  }

  private func creationInput(
    creatorID: UUID? = nil,
    title: String = "새 활동",
    location: String? = nil,
    start: Date? = nil,
    end: Date? = nil,
    capacity: Int? = nil
  ) -> EventCreationInput {
    EventCreationInput(
      groupID: group.id,
      creatorID: creatorID ?? self.creatorID,
      title: title,
      location: location,
      start: start ?? futureStart,
      end: end ?? futureEnd,
      capacity: capacity
    )
  }

  private func makeEvent(
    id: UUID,
    lifecycle: EventLifecycle = .active,
    title: String = "활동",
    location: String? = nil,
    start: Date? = nil,
    end: Date? = nil,
    capacity: Int? = 4,
    attendingIDs: [UUID]? = nil,
    waitlist: [WaitlistEntry] = []
  ) throws -> Event {
    let attendees = attendingIDs ?? [creatorID]
    let participants =
      attendees.map {
        EventParticipant(userID: $0, status: .attending)
      }
      + waitlist.map {
        EventParticipant(userID: $0.participantID, status: .waitlisted)
      }
    return try Event(
      id: id,
      groupID: group.id,
      creatorID: creatorID,
      lifecycle: lifecycle,
      title: title,
      location: location,
      start: start ?? futureStart,
      end: end ?? futureEnd,
      capacity: capacity,
      participants: participants,
      waitlist: waitlist.sorted(by: Event.waitlistOrder)
    )
  }

  @MainActor
  private func repository(
    currentUserID: UUID,
    events: [Event] = [],
    generatedIDs: [UUID] = []
  ) throws -> InMemoryEventRepository {
    try InMemoryEventRepository(
      currentUserID: currentUserID,
      groups: [group],
      events: events,
      uuidGenerator: .deterministic(generatedIDs),
      clock: .fixed(now)
    )
  }

  @MainActor
  private func assertRepositoryError<T>(
    _ expected: EventRepositoryError,
    file: StaticString = #filePath,
    line: UInt = #line,
    operation: () async throws -> T
  ) async {
    do {
      _ = try await operation()
      XCTFail("Expected \(expected)", file: file, line: line)
    } catch {
      XCTAssertEqual(
        error as? EventRepositoryError,
        expected,
        file: file,
        line: line
      )
    }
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
