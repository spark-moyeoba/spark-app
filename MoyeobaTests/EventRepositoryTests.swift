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
        participantIDs: [currentUserID, otherUserID]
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
    participantIDs: [UUID]
  ) -> EventCreationInput {
    EventCreationInput(
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: creatorID,
      title: "새 모임",
      start: date(dayOffset: 1, hour: 18),
      end: date(dayOffset: 1, hour: 19),
      capacity: participantIDs.count,
      participantIDs: participantIDs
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
    waitlist: [WaitlistEntry] = []
  ) throws -> Event {
    try Event(
      id: id,
      groupID: DemoCatalog.standard.groups[0].id,
      creatorID: creatorID,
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
