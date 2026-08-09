import Foundation
import XCTest

@testable import Moyeoba

final class EventRepositoryTests: XCTestCase {
  @MainActor
  func testCreateGeneratesCompletedEventOnce() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUserID = otherUserID()
    let generatedID = uuid(400)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )

    let created = try await repository.create(
      creationInput(
        creatorID: currentUserID,
        participantIDs: [currentUserID, otherUserID],
        requiredParticipantIDs: [currentUserID, otherUserID]
      ),
      actingUserID: currentUserID
    )
    let snapshot = try await repository.snapshot()

    XCTAssertEqual(created.id, generatedID)
    XCTAssertEqual(
      created.participant(withID: currentUserID)?.status,
      .attending
    )
    XCTAssertEqual(
      created.participant(withID: otherUserID)?.status,
      .pending
    )
    XCTAssertTrue(created.waitlist.isEmpty)
    XCTAssertEqual(created.lifecycle, .active)
    XCTAssertEqual(
      created.requiredParticipantIDs,
      [currentUserID, otherUserID]
    )
    XCTAssertEqual(snapshot.events, [created])
  }

  @MainActor
  func testFailedCreatePreservesStateAndDoesNotConsumeID() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let generatedID = uuid(410)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        creationInput(
          creatorID: currentUserID,
          participantIDs: [currentUserID]
        ),
        actingUserID: otherUserID()
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    let afterFailure = try await repository.snapshot()
    XCTAssertEqual(afterFailure, before)

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        creationInput(
          creatorID: otherUserID(),
          participantIDs: [currentUserID, otherUserID()]
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    let afterCreatorMismatch = try await repository.snapshot()
    XCTAssertEqual(afterCreatorMismatch, before)

    let created = try await repository.create(
      creationInput(
        creatorID: currentUserID,
        participantIDs: [currentUserID]
      ),
      actingUserID: currentUserID
    )
    XCTAssertEqual(created.id, generatedID)
  }

  @MainActor
  func testCreateRejectsInvalidRequiredSetsBeforeConsumingID() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUserID = otherUserID()
    let missingParticipantID = uuid(411)
    let generatedID = uuid(412)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        creationInput(
          creatorID: currentUserID,
          participantIDs: [currentUserID, otherUserID],
          requiredParticipantIDs: []
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventHasNoRequiredParticipants
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        creationInput(
          creatorID: currentUserID,
          participantIDs: [currentUserID, otherUserID],
          requiredParticipantIDs: [currentUserID, missingParticipantID]
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .requiredParticipantNotFound(missingParticipantID)
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        creationInput(
          creatorID: currentUserID,
          participantIDs: [currentUserID, otherUserID],
          requiredParticipantIDs: [otherUserID]
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .creatorNotRequired)
    }
    let afterInvalidInputs = try await repository.snapshot()
    XCTAssertTrue(afterInvalidInputs.events.isEmpty)

    let created = try await repository.create(
      creationInput(
        creatorID: currentUserID,
        participantIDs: [currentUserID, otherUserID],
        requiredParticipantIDs: [currentUserID, otherUserID]
      ),
      actingUserID: currentUserID
    )

    XCTAssertEqual(created.id, generatedID)
    XCTAssertEqual(
      created.requiredParticipantIDs,
      [currentUserID, otherUserID]
    )
  }

  @MainActor
  func testAttendanceResponsesUpdateOnlyCurrentParticipant() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUserID = otherUserID()
    let event = try makeEvent(
      id: uuid(420),
      creatorID: otherUserID,
      currentUserStatus: .pending,
      otherUserStatus: .attending,
      capacity: 2
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )

    let maybeResult = try await repository.respond(
      to: event.id,
      with: .maybe,
      actingUserID: currentUserID
    )
    XCTAssertEqual(maybeResult, .updated)
    var snapshot = try await repository.snapshot()
    var updatedEvent = try XCTUnwrap(snapshot.events.first)
    XCTAssertEqual(
      updatedEvent.participant(withID: currentUserID)?.status,
      .maybe
    )
    XCTAssertEqual(
      updatedEvent.participant(withID: otherUserID)?.status,
      .attending
    )

    _ = try await repository.respond(
      to: event.id,
      with: .attending,
      actingUserID: currentUserID
    )
    _ = try await repository.respond(
      to: event.id,
      with: .declined,
      actingUserID: currentUserID
    )
    snapshot = try await repository.snapshot()
    updatedEvent = try XCTUnwrap(snapshot.events.first)
    XCTAssertEqual(
      updatedEvent.participant(withID: currentUserID)?.status,
      .declined
    )
    XCTAssertEqual(updatedEvent.attendingCount, 1)
  }

  @MainActor
  func testCapacityFullIsAResultAndDoesNotMutateOrJoinWaitlist()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(430), currentUserStatus: .pending)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )
    let before = try await repository.snapshot()

    let result = try await repository.respond(
      to: event.id,
      with: .attending,
      actingUserID: currentUserID
    )
    let after = try await repository.snapshot()

    XCTAssertEqual(result, .capacityFull)
    XCTAssertEqual(after, before)
    XCTAssertTrue(after.events[0].waitlist.isEmpty)
  }

  @MainActor
  func testAlreadyAttendingRemainsIdempotentWhenEventIsFull() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try makeEvent(
      id: uuid(440),
      creatorID: currentUserID,
      currentUserStatus: .attending,
      otherUserStatus: .pending,
      capacity: 1
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )

    let result = try await repository.respond(
      to: event.id,
      with: .attending,
      actingUserID: currentUserID
    )

    XCTAssertEqual(result, .updated)
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testWaitlistJoinAtomicallyChangesStatusAndEntry() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(450), currentUserStatus: .pending)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )

    try await repository.joinWaitlist(
      for: event.id,
      actingUserID: currentUserID
    )
    let snapshot = try await repository.snapshot()
    let updatedEvent = try XCTUnwrap(snapshot.events.first)

    XCTAssertEqual(
      updatedEvent.participant(withID: currentUserID)?.status,
      .waitlisted
    )
    XCTAssertEqual(
      updatedEvent.waitlist,
      [WaitlistEntry(participantID: currentUserID)]
    )
    XCTAssertEqual(updatedEvent.attendingCount, event.attendingCount)
  }

  @MainActor
  func testMaybeAndDeclinedParticipantsCanJoinWaitlistWhenFull()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id

    for (offset, status) in [AttendanceStatus.maybe, .declined].enumerated() {
      let event = try fullEvent(
        id: uuid(451 + offset),
        currentUserStatus: status
      )
      let repository = try InMemoryEventRepository(
        currentUserID: currentUserID,
        events: [event]
      )

      try await repository.joinWaitlist(
        for: event.id,
        actingUserID: currentUserID
      )
      let snapshot = try await repository.snapshot()
      let updatedEvent = try XCTUnwrap(snapshot.events.first)

      XCTAssertEqual(
        updatedEvent.participant(withID: currentUserID)?.status,
        .waitlisted
      )
      XCTAssertEqual(
        updatedEvent.waitlist,
        [WaitlistEntry(participantID: currentUserID)]
      )
    }
  }

  @MainActor
  func testWaitlistedUserMustCancelBeforeAttendanceResponse() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(460), currentUserStatus: .pending)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )
    try await repository.joinWaitlist(
      for: event.id,
      actingUserID: currentUserID
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.respond(
        to: event.id,
        with: .declined,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .waitlistCancellationRequired
      )
    }
    let failedResponseSnapshot = try await repository.snapshot()
    XCTAssertEqual(failedResponseSnapshot, before)

    try await repository.leaveWaitlist(
      for: event.id,
      actingUserID: currentUserID
    )
    var snapshot = try await repository.snapshot()
    var updatedEvent = try XCTUnwrap(snapshot.events.first)
    XCTAssertEqual(
      updatedEvent.participant(withID: currentUserID)?.status,
      .pending
    )
    XCTAssertTrue(updatedEvent.waitlist.isEmpty)

    _ = try await repository.respond(
      to: event.id,
      with: .maybe,
      actingUserID: currentUserID
    )
    snapshot = try await repository.snapshot()
    updatedEvent = try XCTUnwrap(snapshot.events.first)
    XCTAssertEqual(
      updatedEvent.participant(withID: currentUserID)?.status,
      .maybe
    )
  }

  @MainActor
  func testWaitlistFailuresPreserveEntireSnapshot() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let availableEvent = try makeEvent(
      id: uuid(470),
      creatorID: currentUserID,
      currentUserStatus: .attending,
      otherUserStatus: .pending,
      capacity: 2
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [availableEvent]
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.joinWaitlist(
        for: availableEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .invalidWaitlistSourceStatus(.attending)
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.leaveWaitlist(
        for: availableEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .notWaitlisted)
    }
    let after = try await repository.snapshot()
    XCTAssertEqual(after, before)
  }

  @MainActor
  func testWaitlistRejectsAvailableCapacityAndDuplicateJoinWithoutMutation()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let availableEvent = try makeEvent(
      id: uuid(471),
      creatorID: otherUserID(),
      currentUserStatus: .pending,
      otherUserStatus: .attending,
      capacity: 2
    )
    let availableRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [availableEvent]
    )
    let availableBefore = try await availableRepository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await availableRepository.joinWaitlist(
        for: availableEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .capacityAvailable)
    }
    let availableAfter = try await availableRepository.snapshot()
    XCTAssertEqual(availableAfter, availableBefore)

    let fullEvent = try fullEvent(
      id: uuid(472),
      currentUserStatus: .pending
    )
    let fullRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [fullEvent]
    )
    try await fullRepository.joinWaitlist(
      for: fullEvent.id,
      actingUserID: currentUserID
    )
    let joined = try await fullRepository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await fullRepository.joinWaitlist(
        for: fullEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .alreadyWaitlisted)
    }
    let duplicateAfter = try await fullRepository.snapshot()
    XCTAssertEqual(duplicateAfter, joined)
  }

  @MainActor
  func testMissingEventAndUnauthorizedMutationPreserveSnapshot()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(480), currentUserStatus: .pending)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event]
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.respond(
        to: uuid(481),
        with: .maybe,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventNotFound(uuid(481))
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.joinWaitlist(
        for: event.id,
        actingUserID: otherUserID()
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    let after = try await repository.snapshot()
    XCTAssertEqual(after, before)
  }

  @MainActor
  func testUpdateDetailsPreservesDurableStateAndWaitlist() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUserID = otherUserID()
    let event = try makeEvent(
      id: uuid(482),
      creatorID: currentUserID,
      currentUserStatus: .attending,
      otherUserStatus: .waitlisted,
      capacity: 1,
      requiredParticipantIDs: [currentUserID, otherUserID],
      waitlist: [WaitlistEntry(participantID: otherUserID)]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let updated = try await repository.updateDetails(
      for: event.id,
      with: EventDetailsUpdateInput(title: "수정된 모임", capacity: 2),
      actingUserID: currentUserID
    )

    XCTAssertEqual(updated.id, event.id)
    XCTAssertEqual(updated.groupID, event.groupID)
    XCTAssertEqual(updated.creatorID, event.creatorID)
    XCTAssertEqual(updated.lifecycle, event.lifecycle)
    XCTAssertEqual(updated.title, "수정된 모임")
    XCTAssertEqual(updated.start, event.start)
    XCTAssertEqual(updated.end, event.end)
    XCTAssertEqual(updated.capacity, 2)
    XCTAssertEqual(updated.participants, event.participants)
    XCTAssertEqual(
      updated.requiredParticipantIDs,
      event.requiredParticipantIDs
    )
    XCTAssertEqual(updated.waitlist, event.waitlist)
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [updated])
  }

  @MainActor
  func testInvalidDetailsUpdatePreservesEntireSnapshot() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try makeEvent(
      id: uuid(483),
      creatorID: currentUserID,
      currentUserStatus: .attending,
      otherUserStatus: .attending,
      capacity: 2
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(title: "모임", capacity: 1),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCapacityExceeded)
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(title: "  ", capacity: 2),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .emptyTitle)
    }

    let after = try await repository.snapshot()
    XCTAssertEqual(after, before)
  }

  @MainActor
  func testRescheduleBaselineIsNoOpAndNewTimeResetsResponsesAndWaitlist()
    async throws
  {
    let catalog = DemoCatalog.standard
    let currentUserID = catalog.currentUser.id
    let participantIDs = catalog.groups[0].memberIDs
    let waitlistedID = participantIDs[3]
    let event = try Event(
      id: uuid(484),
      groupID: catalog.groups[0].id,
      creatorID: currentUserID,
      title: "재조정 모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUserID, status: .maybe),
        EventParticipant(userID: participantIDs[1], status: .attending),
        EventParticipant(userID: participantIDs[2], status: .declined),
        EventParticipant(userID: waitlistedID, status: .waitlisted),
      ],
      requiredParticipantIDs: [currentUserID, participantIDs[2]],
      waitlist: [WaitlistEntry(participantID: waitlistedID)]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let baseline = try await repository.reschedule(
      eventID: event.id,
      to: EventRescheduleInput(start: event.start, end: event.end),
      actingUserID: currentUserID
    )

    XCTAssertEqual(baseline, event)
    let afterBaseline = try await repository.snapshot()
    XCTAssertEqual(afterBaseline.events, [event])

    let newStart = date(dayOffset: 2, hour: 10)
    let newEnd = date(dayOffset: 2, hour: 11)
    let updated = try await repository.reschedule(
      eventID: event.id,
      to: EventRescheduleInput(start: newStart, end: newEnd),
      actingUserID: currentUserID
    )

    XCTAssertEqual(updated.id, event.id)
    XCTAssertEqual(updated.groupID, event.groupID)
    XCTAssertEqual(updated.creatorID, event.creatorID)
    XCTAssertEqual(updated.lifecycle, .active)
    XCTAssertEqual(updated.title, event.title)
    XCTAssertEqual(updated.start, newStart)
    XCTAssertEqual(updated.end, newEnd)
    XCTAssertEqual(updated.capacity, event.capacity)
    XCTAssertEqual(
      updated.requiredParticipantIDs,
      event.requiredParticipantIDs
    )
    XCTAssertEqual(
      updated.participants.map(\.userID),
      event.participants.map(\.userID)
    )
    XCTAssertEqual(
      updated.participant(withID: currentUserID)?.status,
      .attending
    )
    for participantID in participantIDs where participantID != currentUserID {
      XCTAssertEqual(
        updated.participant(withID: participantID)?.status,
        .pending
      )
    }
    XCTAssertTrue(updated.waitlist.isEmpty)
    let afterReschedule = try await repository.snapshot()
    XCTAssertEqual(afterReschedule.events, [updated])
  }

  @MainActor
  func testCancelNormalizesOnlyWaitlistedAndIsIdempotent() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let maybeID = uuid(485)
    let declinedID = uuid(486)
    let pendingID = uuid(487)
    let waitlistedID = uuid(488)
    let event = try Event(
      id: uuid(489),
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: currentUserID,
      title: "취소할 모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUserID, status: .attending),
        EventParticipant(userID: maybeID, status: .maybe),
        EventParticipant(userID: declinedID, status: .declined),
        EventParticipant(userID: pendingID, status: .pending),
        EventParticipant(userID: waitlistedID, status: .waitlisted),
      ],
      requiredParticipantIDs: [currentUserID, declinedID],
      waitlist: [WaitlistEntry(participantID: waitlistedID)]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let cancelled = try await repository.cancel(
      eventID: event.id,
      actingUserID: currentUserID
    )

    XCTAssertEqual(cancelled.lifecycle, .cancelled)
    XCTAssertEqual(cancelled.id, event.id)
    XCTAssertEqual(cancelled.groupID, event.groupID)
    XCTAssertEqual(cancelled.creatorID, event.creatorID)
    XCTAssertEqual(cancelled.title, event.title)
    XCTAssertEqual(cancelled.start, event.start)
    XCTAssertEqual(cancelled.end, event.end)
    XCTAssertEqual(cancelled.capacity, event.capacity)
    XCTAssertEqual(
      cancelled.requiredParticipantIDs,
      event.requiredParticipantIDs
    )
    XCTAssertEqual(
      cancelled.participant(withID: currentUserID)?.status,
      .attending
    )
    XCTAssertEqual(cancelled.participant(withID: maybeID)?.status, .maybe)
    XCTAssertEqual(
      cancelled.participant(withID: declinedID)?.status,
      .declined
    )
    XCTAssertEqual(cancelled.participant(withID: pendingID)?.status, .pending)
    XCTAssertEqual(
      cancelled.participant(withID: waitlistedID)?.status,
      .pending
    )
    XCTAssertTrue(cancelled.waitlist.isEmpty)

    let repeated = try await repository.cancel(
      eventID: event.id,
      actingUserID: currentUserID
    )
    XCTAssertEqual(repeated, cancelled)
    let afterRepeatedCancel = try await repository.snapshot()
    XCTAssertEqual(afterRepeatedCancel.events, [cancelled])
  }

  @MainActor
  func testOrganizerCommandsRequireCreatorAndUpcomingEvent() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let nonOwnedEvent = try makeEvent(
      id: uuid(491),
      creatorID: otherUserID(),
      currentUserStatus: .pending,
      otherUserStatus: .attending,
      capacity: 2
    )
    let nonOwnerRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [nonOwnedEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let nonOwnerBefore = try await nonOwnerRepository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await nonOwnerRepository.updateDetails(
        for: nonOwnedEvent.id,
        with: EventDetailsUpdateInput(title: "변경", capacity: 2),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    await XCTAssertThrowsErrorAsync(
      try await nonOwnerRepository.cancel(
        eventID: nonOwnedEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    let nonOwnerAfter = try await nonOwnerRepository.snapshot()
    XCTAssertEqual(nonOwnerAfter, nonOwnerBefore)

    let pastEvent = try Event(
      id: uuid(492),
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: currentUserID,
      title: "지난 모임",
      start: date(dayOffset: -1, hour: 18),
      end: date(dayOffset: -1, hour: 19),
      capacity: 1,
      participants: [
        EventParticipant(userID: currentUserID, status: .attending),
      ],
      requiredParticipantIDs: [currentUserID]
    )
    let pastRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [pastEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let pastBefore = try await pastRepository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await pastRepository.reschedule(
        eventID: pastEvent.id,
        to: EventRescheduleInput(
          start: date(dayOffset: 1, hour: 10),
          end: date(dayOffset: 1, hour: 11)
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventNotUpcoming(pastEvent.id)
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await pastRepository.cancel(
        eventID: pastEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventNotUpcoming(pastEvent.id)
      )
    }
    let pastAfter = try await pastRepository.snapshot()
    XCTAssertEqual(pastAfter, pastBefore)
  }

  @MainActor
  func testCancelledEventIsTerminalForAllCommands() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try makeEvent(
      id: uuid(493),
      creatorID: currentUserID,
      currentUserStatus: .attending,
      otherUserStatus: .pending,
      capacity: 2,
      lifecycle: .cancelled,
      requiredParticipantIDs: [currentUserID, otherUserID()]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(title: "변경", capacity: 2),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.reschedule(
        eventID: event.id,
        to: EventRescheduleInput(
          start: date(dayOffset: 2, hour: 10),
          end: date(dayOffset: 2, hour: 11)
        ),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.respond(
        to: event.id,
        with: .maybe,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.joinWaitlist(
        for: event.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.leaveWaitlist(
        for: event.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }

    let repeated = try await repository.cancel(
      eventID: event.id,
      actingUserID: currentUserID
    )
    XCTAssertEqual(repeated, event)
    let afterTerminalCommands = try await repository.snapshot()
    XCTAssertEqual(afterTerminalCommands.events, [event])
  }

  @MainActor
  func testRejectsDuplicateEventSeed() throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(490), currentUserStatus: .pending)

    XCTAssertThrowsError(
      try InMemoryEventRepository(
        currentUserID: currentUserID,
        events: [event, event]
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .duplicateEventID(event.id)
      )
    }
  }

  private func creationInput(
    creatorID: UUID,
    participantIDs: [UUID],
    requiredParticipantIDs: Set<UUID>? = nil
  ) -> EventCreationInput {
    EventCreationInput(
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: creatorID,
      title: "새 모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: participantIDs.count,
      participantIDs: participantIDs,
      requiredParticipantIDs: requiredParticipantIDs ?? [creatorID]
    )
  }

  private func fullEvent(
    id: UUID,
    currentUserStatus: AttendanceStatus
  ) throws -> Event {
    try makeEvent(
      id: id,
      creatorID: otherUserID(),
      currentUserStatus: currentUserStatus,
      otherUserStatus: .attending,
      capacity: 1,
      waitlist: currentUserStatus == .waitlisted
        ? [WaitlistEntry(participantID: DemoCatalog.standard.currentUser.id)]
        : []
    )
  }

  private func makeEvent(
    id: UUID,
    creatorID: UUID,
    currentUserStatus: AttendanceStatus,
    otherUserStatus: AttendanceStatus,
    capacity: Int,
    lifecycle: EventLifecycle = .active,
    requiredParticipantIDs: Set<UUID>? = nil,
    waitlist: [WaitlistEntry] = []
  ) throws -> Event {
    try Event(
      id: id,
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: creatorID,
      lifecycle: lifecycle,
      title: "모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: capacity,
      participants: [
        EventParticipant(
          userID: DemoCatalog.standard.currentUser.id,
          status: currentUserStatus
        ),
        EventParticipant(
          userID: otherUserID(),
          status: otherUserStatus
        ),
      ],
      requiredParticipantIDs: requiredParticipantIDs ?? [creatorID],
      waitlist: waitlist
    )
  }

  private func otherUserID() -> UUID {
    DemoCatalog.standard.users[1].id
  }

  private func date(dayOffset: Int, hour: Int) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    let day = calendar.date(
      byAdding: .day,
      value: dayOffset,
      to: MoyeobaTime.testReferenceDate
    )!
    return calendar.date(
      bySettingHour: hour,
      minute: 0,
      second: 0,
      of: day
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
