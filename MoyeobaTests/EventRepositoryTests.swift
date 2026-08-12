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
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      [
        WaitlistEntry(
          participantID: currentUserID,
          requestedAt: MoyeobaTime.testReferenceDate
        ),
      ]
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
        events: [event],
        clock: .fixed(MoyeobaTime.testReferenceDate)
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
        [
          WaitlistEntry(
            participantID: currentUserID,
            requestedAt: MoyeobaTime.testReferenceDate
          ),
        ]
      )
    }
  }

  @MainActor
  func testWaitlistedUserMustCancelBeforeAttendanceResponse() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let event = try fullEvent(id: uuid(460), currentUserStatus: .pending)
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [availableEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [availableEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [fullEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      events: [event],
      clock: .fixed(MoyeobaTime.testReferenceDate)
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
      waitlist: [
        WaitlistEntry(
          participantID: otherUserID,
          requestedAt: MoyeobaTime.testReferenceDate
        ),
      ]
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
      waitlist: [
        WaitlistEntry(
          participantID: waitlistedID,
          requestedAt: MoyeobaTime.testReferenceDate
        ),
      ]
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
      waitlist: [
        WaitlistEntry(
          participantID: waitlistedID,
          requestedAt: MoyeobaTime.testReferenceDate
        ),
      ]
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
    await XCTAssertThrowsErrorAsync(
      try await repository.reviewWaitlist(
        for: event.id,
        participantID: otherUserID(),
        decision: .approve,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCancelled(event.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.respondToWaitlistOffer(
        for: event.id,
        with: .accept,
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
  func testEndedEventRejectsParticipantAndWaitlistCommands() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let endedEvent = try Event(
      id: uuid(494),
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: currentUserID,
      title: "지난 모임",
      start: date(dayOffset: -1, hour: 18),
      end: date(dayOffset: -1, hour: 19),
      capacity: 1,
      participants: [
        EventParticipant(userID: currentUserID, status: .attending),
        EventParticipant(userID: otherUserID(), status: .pending),
      ],
      requiredParticipantIDs: [currentUserID]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [endedEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.respond(
        to: endedEvent.id,
        with: .maybe,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventEnded(endedEvent.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.joinWaitlist(
        for: endedEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventEnded(endedEvent.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.leaveWaitlist(
        for: endedEvent.id,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventEnded(endedEvent.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.reviewWaitlist(
        for: endedEvent.id,
        participantID: otherUserID(),
        decision: .approve,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventEnded(endedEvent.id))
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.respondToWaitlistOffer(
        for: endedEvent.id,
        with: .accept,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventEnded(endedEvent.id))
    }

    let after = try await repository.snapshot()
    XCTAssertEqual(after, before)
  }

  @MainActor
  func testEventEndBoundaryRejectsExactEndAndAllowsInProgress() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let boundaryEvent = try Event(
      id: uuid(495),
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: currentUserID,
      title: "방금 끝난 모임",
      start: date(dayOffset: 0, hour: 8),
      end: date(dayOffset: 0, hour: 9),
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUserID, status: .pending),
        EventParticipant(userID: otherUserID(), status: .attending),
      ],
      requiredParticipantIDs: [currentUserID]
    )
    let inProgressEvent = try Event(
      id: uuid(496),
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: currentUserID,
      title: "진행 중 모임",
      start: date(dayOffset: 0, hour: 8),
      end: date(dayOffset: 0, hour: 10),
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUserID, status: .pending),
        EventParticipant(userID: otherUserID(), status: .attending),
      ],
      requiredParticipantIDs: [currentUserID]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [boundaryEvent, inProgressEvent],
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.respond(
        to: boundaryEvent.id,
        with: .attending,
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? EventRepositoryError,
        .eventEnded(boundaryEvent.id)
      )
    }

    let result = try await repository.respond(
      to: inProgressEvent.id,
      with: .attending,
      actingUserID: currentUserID
    )
    XCTAssertEqual(result, .updated)
    let snapshot = try await repository.snapshot()
    let updated = try XCTUnwrap(
      snapshot.events.first(where: { $0.id == inProgressEvent.id })
    )
    XCTAssertEqual(
      updated.participant(withID: currentUserID)?.status,
      .attending
    )
  }

  @MainActor
  func testWaitlistRequestsUseTimestampThenUUIDQueueOrder() async throws {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let firstID = users[1].id
    let secondID = users[2].id
    let now = MoyeobaTime.testReferenceDate
    let event = try lifecycleEvent(
      id: uuid(600),
      creatorID: creatorID,
      capacity: 1,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: firstID, status: .pending),
        EventParticipant(userID: secondID, status: .pending),
      ],
      requiredParticipantIDs: [creatorID]
    )

    let secondRepository = try InMemoryEventRepository(
      currentUserID: secondID,
      events: [event],
      clock: .fixed(now)
    )
    let secondJoined = try await secondRepository.joinWaitlist(
      for: event.id,
      actingUserID: secondID
    )
    let firstRepository = try InMemoryEventRepository(
      currentUserID: firstID,
      events: [secondJoined],
      clock: .fixed(now)
    )
    let bothJoined = try await firstRepository.joinWaitlist(
      for: event.id,
      actingUserID: firstID
    )

    XCTAssertEqual(
      bothJoined.waitlist.map(\.participantID),
      [firstID, secondID]
    )
    XCTAssertEqual(bothJoined.waitlist.map(\.requestedAt), [now, now])
    XCTAssertTrue(
      bothJoined.waitlist.allSatisfy { $0.status == .requested }
    )
    XCTAssertEqual(bothJoined.requiredParticipantIDs, event.requiredParticipantIDs)
  }

  @MainActor
  func testReloadOffersOnlyQueueOrderedApprovedEntriesForOpenSeats()
    async throws
  {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let waitingIDs = Array(users.dropFirst(1).map(\.id))
    let now = MoyeobaTime.testReferenceDate
    let requestDates = [
      now.addingTimeInterval(-10_800),
      now.addingTimeInterval(-7_200),
      now.addingTimeInterval(-3_600),
    ]
    let event = try lifecycleEvent(
      id: uuid(601),
      creatorID: creatorID,
      capacity: 3,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
      ] + waitingIDs.map {
        EventParticipant(userID: $0, status: .waitlisted)
      },
      requiredParticipantIDs: [creatorID, waitingIDs[2]],
      waitlist: zip(waitingIDs, requestDates).map { participantID, date in
        WaitlistEntry(
          participantID: participantID,
          requestedAt: date,
          status: .approved
        )
      }
    )
    let repository = try InMemoryEventRepository(
      currentUserID: creatorID,
      events: [event],
      clock: .fixed(now)
    )

    let firstSnapshot = try await repository.snapshot()
    let reconciled = try XCTUnwrap(firstSnapshot.events.first)
    let expectedExpiry = now.addingTimeInterval(24 * 60 * 60)

    XCTAssertEqual(
      reconciled.waitlist.map(\.status),
      [
        .offered(expiresAt: expectedExpiry),
        .offered(expiresAt: expectedExpiry),
        .approved,
      ]
    )
    XCTAssertEqual(reconciled.activeOfferCount, 2)
    XCTAssertEqual(reconciled.reservedSeatCount, reconciled.capacity)
    XCTAssertEqual(reconciled.requiredParticipantIDs, event.requiredParticipantIDs)
    let repeatedSnapshot = try await repository.snapshot()
    XCTAssertEqual(repeatedSnapshot, firstSnapshot)
  }

  @MainActor
  func testApprovalAndCapacityIncreaseAtomicallyCreateOffer() async throws {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let firstID = users[1].id
    let secondID = users[2].id
    let now = MoyeobaTime.testReferenceDate
    let event = try lifecycleEvent(
      id: uuid(602),
      creatorID: creatorID,
      capacity: 1,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: firstID, status: .waitlisted),
        EventParticipant(userID: secondID, status: .waitlisted),
      ],
      requiredParticipantIDs: [creatorID, secondID],
      waitlist: [
        WaitlistEntry(
          participantID: firstID,
          requestedAt: now.addingTimeInterval(-7_200)
        ),
        WaitlistEntry(
          participantID: secondID,
          requestedAt: now.addingTimeInterval(-3_600)
        ),
      ]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: creatorID,
      events: [event],
      clock: .fixed(now)
    )

    let approved = try await repository.reviewWaitlist(
      for: event.id,
      participantID: firstID,
      decision: .approve,
      actingUserID: creatorID
    )
    XCTAssertEqual(approved.waitlist[0].status, .approved)
    XCTAssertEqual(approved.activeOfferCount, 0)

    let expanded = try await repository.updateDetails(
      for: event.id,
      with: EventDetailsUpdateInput(title: event.title, capacity: 2),
      actingUserID: creatorID
    )
    XCTAssertEqual(
      expanded.waitlist[0].status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
    XCTAssertEqual(expanded.activeOfferCount, 1)
    XCTAssertEqual(expanded.requiredParticipantIDs, event.requiredParticipantIDs)

    let beforeFailedDecrease = try await repository.snapshot()
    await XCTAssertThrowsErrorAsync(
      try await repository.updateDetails(
        for: event.id,
        with: EventDetailsUpdateInput(title: event.title, capacity: 1),
        actingUserID: creatorID
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .eventCapacityExceeded)
    }
    let afterFailedDecrease = try await repository.snapshot()
    XCTAssertEqual(afterFailedDecrease, beforeFailedDecrease)
  }

  @MainActor
  func testActiveOfferReservesSeatFromDirectAttendance() async throws {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let currentUserID = users[1].id
    let offeredID = users[2].id
    let now = MoyeobaTime.testReferenceDate
    let event = try lifecycleEvent(
      id: uuid(607),
      creatorID: creatorID,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: currentUserID, status: .pending),
        EventParticipant(userID: offeredID, status: .waitlisted),
      ],
      requiredParticipantIDs: [creatorID],
      waitlist: [
        WaitlistEntry(
          participantID: offeredID,
          requestedAt: now.addingTimeInterval(-3_600),
          status: .offered(
            expiresAt: now.addingTimeInterval(24 * 60 * 60)
          )
        ),
      ]
    )
    let repository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [event],
      clock: .fixed(now)
    )

    let result = try await repository.respond(
      to: event.id,
      with: .attending,
      actingUserID: currentUserID
    )

    XCTAssertEqual(result, .capacityFull)
    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.events, [event])
  }

  @MainActor
  func testOfferAcceptDeclineAndExpiryEqualityReconcileNextEntry()
    async throws
  {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let offeredID = users[1].id
    let nextID = users[2].id
    let now = MoyeobaTime.testReferenceDate
    let expiry = now.addingTimeInterval(3_600)
    let event = try lifecycleEvent(
      id: uuid(603),
      creatorID: creatorID,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: offeredID, status: .waitlisted),
        EventParticipant(userID: nextID, status: .waitlisted),
      ],
      requiredParticipantIDs: [creatorID, nextID],
      waitlist: [
        WaitlistEntry(
          participantID: offeredID,
          requestedAt: now.addingTimeInterval(-7_200),
          status: .offered(expiresAt: expiry)
        ),
        WaitlistEntry(
          participantID: nextID,
          requestedAt: now.addingTimeInterval(-3_600),
          status: .approved
        ),
      ]
    )

    let acceptingRepository = try InMemoryEventRepository(
      currentUserID: offeredID,
      events: [event],
      clock: .fixed(now)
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
    XCTAssertEqual(accepted.event.waitlist.map(\.participantID), [nextID])
    XCTAssertEqual(accepted.event.waitlist[0].status, .approved)

    let decliningRepository = try InMemoryEventRepository(
      currentUserID: offeredID,
      events: [event],
      clock: .fixed(now)
    )
    let declined = try await decliningRepository.respondToWaitlistOffer(
      for: event.id,
      with: .decline,
      actingUserID: offeredID
    )
    XCTAssertEqual(declined.resolution, .declined)
    XCTAssertEqual(
      declined.event.participant(withID: offeredID)?.status,
      .declined
    )
    XCTAssertEqual(
      declined.event.waitlist[0].status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )

    let expiringRepository = try InMemoryEventRepository(
      currentUserID: offeredID,
      events: [event],
      clock: .fixed(expiry)
    )
    let expired = try await expiringRepository.respondToWaitlistOffer(
      for: event.id,
      with: .accept,
      actingUserID: offeredID
    )
    XCTAssertEqual(expired.resolution, .expired)
    XCTAssertEqual(
      expired.event.participant(withID: offeredID)?.status,
      .pending
    )
    XCTAssertEqual(expired.event.waitlist.map(\.participantID), [nextID])
    XCTAssertEqual(
      expired.event.waitlist[0].status,
      .offered(expiresAt: expiry.addingTimeInterval(24 * 60 * 60))
    )
    let caughtUp = try await expiringRepository.snapshot()
    let repeatedCatchUp = try await expiringRepository.snapshot()
    XCTAssertEqual(repeatedCatchUp, caughtUp)
  }

  @MainActor
  func testSeatReleaseAndOfferedLeaveAdvanceApprovedQueue() async throws {
    let users = DemoCatalog.standard.users
    let currentUserID = users[0].id
    let creatorID = users[1].id
    let waitingID = users[2].id
    let now = MoyeobaTime.testReferenceDate
    let fullEvent = try lifecycleEvent(
      id: uuid(604),
      creatorID: creatorID,
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUserID, status: .attending),
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: waitingID, status: .waitlisted),
      ],
      requiredParticipantIDs: [creatorID],
      waitlist: [
        WaitlistEntry(
          participantID: waitingID,
          requestedAt: now.addingTimeInterval(-3_600),
          status: .approved
        ),
      ]
    )
    let responseRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      events: [fullEvent],
      clock: .fixed(now)
    )

    let responseResult = try await responseRepository.respond(
      to: fullEvent.id,
      with: .declined,
      actingUserID: currentUserID
    )
    XCTAssertEqual(responseResult, .updated)
    let releasedSnapshot = try await responseRepository.snapshot()
    let released = try XCTUnwrap(releasedSnapshot.events.first)
    XCTAssertEqual(
      released.waitlist[0].status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )

    let offeredID = currentUserID
    let nextID = waitingID
    let offeredEvent = try lifecycleEvent(
      id: uuid(605),
      creatorID: creatorID,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
        EventParticipant(userID: offeredID, status: .waitlisted),
        EventParticipant(userID: nextID, status: .waitlisted),
      ],
      requiredParticipantIDs: [creatorID],
      waitlist: [
        WaitlistEntry(
          participantID: offeredID,
          requestedAt: now.addingTimeInterval(-7_200),
          status: .offered(expiresAt: now.addingTimeInterval(3_600))
        ),
        WaitlistEntry(
          participantID: nextID,
          requestedAt: now.addingTimeInterval(-3_600),
          status: .approved
        ),
      ]
    )
    let leaveRepository = try InMemoryEventRepository(
      currentUserID: offeredID,
      events: [offeredEvent],
      clock: .fixed(now)
    )
    let left = try await leaveRepository.leaveWaitlist(
      for: offeredEvent.id,
      actingUserID: offeredID
    )
    XCTAssertEqual(left.participant(withID: offeredID)?.status, .pending)
    XCTAssertEqual(left.waitlist.map(\.participantID), [nextID])
    XCTAssertEqual(
      left.waitlist[0].status,
      .offered(expiresAt: now.addingTimeInterval(24 * 60 * 60))
    )
  }

  @MainActor
  func testMixedWaitlistCancelAndRescheduleResetWithoutAdvancing()
    async throws
  {
    let users = DemoCatalog.standard.users
    let creatorID = users[0].id
    let waitingIDs = Array(users.dropFirst(1).map(\.id))
    let now = MoyeobaTime.testReferenceDate
    let event = try lifecycleEvent(
      id: uuid(606),
      creatorID: creatorID,
      capacity: 2,
      participants: [
        EventParticipant(userID: creatorID, status: .attending),
      ] + waitingIDs.map {
        EventParticipant(userID: $0, status: .waitlisted)
      },
      requiredParticipantIDs: [creatorID, waitingIDs[1]],
      waitlist: [
        WaitlistEntry(
          participantID: waitingIDs[0],
          requestedAt: now.addingTimeInterval(-10_800),
          status: .offered(expiresAt: now.addingTimeInterval(3_600))
        ),
        WaitlistEntry(
          participantID: waitingIDs[1],
          requestedAt: now.addingTimeInterval(-7_200),
          status: .approved
        ),
        WaitlistEntry(
          participantID: waitingIDs[2],
          requestedAt: now.addingTimeInterval(-3_600)
        ),
      ]
    )

    let cancelRepository = try InMemoryEventRepository(
      currentUserID: creatorID,
      events: [event],
      clock: .fixed(now)
    )
    let cancelled = try await cancelRepository.cancel(
      eventID: event.id,
      actingUserID: creatorID
    )
    XCTAssertEqual(cancelled.lifecycle, .cancelled)
    XCTAssertTrue(cancelled.waitlist.isEmpty)
    XCTAssertTrue(
      waitingIDs.allSatisfy {
        cancelled.participant(withID: $0)?.status == .pending
      }
    )
    XCTAssertEqual(cancelled.requiredParticipantIDs, event.requiredParticipantIDs)

    let rescheduleRepository = try InMemoryEventRepository(
      currentUserID: creatorID,
      events: [event],
      clock: .fixed(now)
    )
    let rescheduled = try await rescheduleRepository.reschedule(
      eventID: event.id,
      to: EventRescheduleInput(
        start: date(dayOffset: 2, hour: 18),
        end: date(dayOffset: 2, hour: 19)
      ),
      actingUserID: creatorID
    )
    XCTAssertTrue(rescheduled.waitlist.isEmpty)
    XCTAssertEqual(rescheduled.attendingCount, 1)
    XCTAssertTrue(
      waitingIDs.allSatisfy {
        rescheduled.participant(withID: $0)?.status == .pending
      }
    )
    XCTAssertEqual(rescheduled.requiredParticipantIDs, event.requiredParticipantIDs)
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
        ? [
          WaitlistEntry(
            participantID: DemoCatalog.standard.currentUser.id,
            requestedAt: MoyeobaTime.testReferenceDate
          ),
        ]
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

  private func lifecycleEvent(
    id: UUID,
    creatorID: UUID,
    capacity: Int,
    participants: [EventParticipant],
    requiredParticipantIDs: Set<UUID>,
    waitlist: [WaitlistEntry] = []
  ) throws -> Event {
    try Event(
      id: id,
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: creatorID,
      title: "대기 운영 모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: capacity,
      participants: participants,
      requiredParticipantIDs: requiredParticipantIDs,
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
