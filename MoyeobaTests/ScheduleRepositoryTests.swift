import Foundation
import XCTest

@testable import Moyeoba

final class ScheduleRepositoryTests: XCTestCase {
  @MainActor
  func testBatchFailurePreservesSchedulesAndGeneratedIDs() async throws {
    let owner = DemoCatalog.standard.currentUser.id
    let id = uuid(990)
    let repository = try InMemoryScheduleRepository(
      currentUserID: owner, uuidGenerator: .deterministic([id])
    )
    let start = MoyeobaTime.testReferenceDate
    let valid = ScheduleBlockInput(title: "수업", start: start, end: start.addingTimeInterval(3600))
    let invalid = ScheduleBlockInput(title: "", start: start, end: start.addingTimeInterval(3600))
    await XCTAssertThrowsErrorAsync(
      try await repository.createBatch([valid, invalid], actingUserID: owner)
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .emptyTitle)
    }
    let afterInvalid = try await repository.snapshot()
    XCTAssertTrue(afterInvalid.currentUserSchedules.isEmpty)
    await XCTAssertThrowsErrorAsync(
      try await repository.createBatch([valid], actingUserID: uuid(999))
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .permissionDenied)
    }
    // Exhaustion after preparing the first occurrence must not consume that ID.
    await XCTAssertThrowsErrorAsync(
      try await repository.createBatch([valid, valid], actingUserID: owner)
    ) {
      XCTAssertEqual($0 as? UUIDGenerationError, .sequenceExhausted)
    }
    let created = try await repository.createBatch([valid], actingUserID: owner)
    XCTAssertEqual(created.map(\.id), [id])
  }

  @MainActor
  func testBatchRejectsDuplicateGeneratedIDsWithoutPartialInsert() async throws {
    let owner = DemoCatalog.standard.currentUser.id
    let id = uuid(991)
    let repository = try InMemoryScheduleRepository(
      currentUserID: owner, uuidGenerator: .deterministic([id, id])
    )
    let input = ScheduleBlockInput(
      title: "겹치는 일정", start: MoyeobaTime.testReferenceDate,
      end: MoyeobaTime.testReferenceDate.addingTimeInterval(3600)
    )
    await XCTAssertThrowsErrorAsync(
      try await repository.createBatch([input, input], actingUserID: owner)
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .generatedScheduleIDCollision(id))
    }
    let snapshot = try await repository.snapshot()
    XCTAssertTrue(snapshot.currentUserSchedules.isEmpty)
    let created = try await repository.create(input, actingUserID: owner)
    XCTAssertEqual(created.id, id)
  }

  @MainActor
  func testSnapshotReturnsOnlyRequestedBusyIntervalsAndCurrentRawSchedules()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let otherUsers = DemoCatalog.standard.users.filter {
      $0.id != currentUserID
    }
    let laterSchedule = try schedule(
      id: uuid(202),
      ownerID: currentUserID,
      title: "Later",
      startHour: 14,
      endHour: 15
    )
    let earlierSchedule = try schedule(
      id: uuid(201),
      ownerID: currentUserID,
      title: "Earlier",
      startHour: 9,
      endHour: 10
    )
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [laterSchedule, earlierSchedule],
      participantBusyIntervals: [
        ParticipantBusyIntervals(
          participantID: otherUsers[0].id,
          intervals: [try interval(12, 0, 13, 0)]
        ),
        ParticipantBusyIntervals(
          participantID: otherUsers[1].id,
          intervals: [try interval(16, 0, 17, 0)]
        ),
      ]
    )

    let snapshot = try await repository.snapshot(
      includingBusyIntervalsFor: [currentUserID, otherUsers[1].id]
    )

    XCTAssertEqual(
      snapshot.currentUserSchedules.map(\.title),
      [
        "Earlier", "Later",
      ])
    XCTAssertEqual(
      snapshot.participantBusyIntervals.map(\.participantID),
      [currentUserID, otherUsers[1].id].sorted {
        $0.uuidString < $1.uuidString
      }
    )
    XCTAssertFalse(
      snapshot.participantBusyIntervals.contains {
        $0.participantID == otherUsers[0].id
      }
    )
  }

  @MainActor
  func testDistinguishesKnownEmptyParticipantFromMissingParticipant()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let knownParticipantID = uuid(210)
    let missingParticipantID = uuid(211)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      participantBusyIntervals: [
        ParticipantBusyIntervals(
          participantID: knownParticipantID,
          intervals: []
        )
      ]
    )

    let snapshot = try await repository.snapshot(
      includingBusyIntervalsFor: [knownParticipantID]
    )
    XCTAssertEqual(
      snapshot.participantBusyIntervals,
      [
        ParticipantBusyIntervals(
          participantID: knownParticipantID,
          intervals: []
        )
      ]
    )

    await XCTAssertThrowsErrorAsync(
      try await repository.snapshot(
        includingBusyIntervalsFor: [missingParticipantID]
      )
    ) {
      XCTAssertEqual(
        $0 as? ScheduleRepositoryError,
        .participantNotFound(missingParticipantID)
      )
    }
  }

  @MainActor
  func testCreateUsesInjectedIDAndReloadedSnapshot() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let generatedID = uuid(220)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )

    let created = try await repository.create(
      input(title: "새 일정", startHour: 9, endHour: 10),
      actingUserID: currentUserID
    )
    let snapshot = try await repository.snapshot()

    XCTAssertEqual(created.id, generatedID)
    XCTAssertEqual(created.ownerID, currentUserID)
    XCTAssertEqual(snapshot.currentUserSchedules, [created])
  }

  @MainActor
  func testInvalidCreateDoesNotConsumeIDOrChangeState() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let generatedID = uuid(230)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([generatedID])
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        input(title: "   ", startHour: 9, endHour: 10),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .emptyTitle)
    }
    let afterBlankTitle = try await repository.snapshot()
    XCTAssertEqual(afterBlankTitle, before)

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        input(title: "Invalid", startHour: 10, endHour: 9),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .invalidInterval)
    }
    let afterInvalidCreate = try await repository.snapshot()
    XCTAssertEqual(afterInvalidCreate, before)

    let created = try await repository.create(
      input(title: "Valid", startHour: 9, endHour: 10),
      actingUserID: currentUserID
    )
    XCTAssertEqual(created.id, generatedID)
  }

  @MainActor
  func testUnauthorizedMutationPreservesState() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([uuid(240)])
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.create(
        input(title: "Schedule", startHour: 9, endHour: 10),
        actingUserID: uuid(241)
      )
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .permissionDenied)
    }
    let afterUnauthorizedCreate = try await repository.snapshot()
    XCTAssertEqual(afterUnauthorizedCreate, before)
  }

  @MainActor
  func testUpdatePreservesIdentityAndRefreshesDerivedBusyInterval()
    async throws
  {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let scheduleID = uuid(250)
    let original = try schedule(
      id: scheduleID,
      ownerID: currentUserID,
      title: "Original",
      startHour: 9,
      endHour: 10
    )
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [original]
    )

    let updated = try await repository.update(
      id: scheduleID,
      input: input(title: "Updated", startHour: 11, endHour: 12),
      actingUserID: currentUserID
    )
    let snapshot = try await repository.snapshot(
      includingBusyIntervalsFor: [currentUserID]
    )

    XCTAssertEqual(updated.id, scheduleID)
    XCTAssertEqual(updated.ownerID, currentUserID)
    XCTAssertEqual(updated.title, "Updated")
    XCTAssertEqual(
      snapshot.participantBusyIntervals.first?.intervals,
      [try interval(11, 0, 12, 0)]
    )
  }

  @MainActor
  func testFailedUpdateAndDeletePreserveState() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let scheduleID = uuid(260)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [
        try schedule(
          id: scheduleID,
          ownerID: currentUserID,
          title: "Schedule",
          startHour: 9,
          endHour: 10
        )
      ]
    )
    let before = try await repository.snapshot()

    await XCTAssertThrowsErrorAsync(
      try await repository.update(
        id: uuid(261),
        input: input(title: "Updated", startHour: 10, endHour: 11),
        actingUserID: currentUserID
      )
    ) {
      XCTAssertEqual(
        $0 as? ScheduleRepositoryError,
        .scheduleNotFound(uuid(261))
      )
    }
    await XCTAssertThrowsErrorAsync(
      try await repository.delete(
        id: scheduleID,
        actingUserID: uuid(262)
      )
    ) {
      XCTAssertEqual($0 as? ScheduleRepositoryError, .permissionDenied)
    }
    let afterFailures = try await repository.snapshot()
    XCTAssertEqual(afterFailures, before)
  }

  @MainActor
  func testDeleteRemovesSchedule() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let scheduleID = uuid(270)
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [
        try schedule(
          id: scheduleID,
          ownerID: currentUserID,
          title: "Schedule",
          startHour: 9,
          endHour: 10
        )
      ]
    )

    try await repository.delete(
      id: scheduleID,
      actingUserID: currentUserID
    )

    let snapshot = try await repository.snapshot()
    XCTAssertTrue(snapshot.currentUserSchedules.isEmpty)
  }

  @MainActor
  func testAllowsOverlappingAndNonAlignedSchedules() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let repository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      uuidGenerator: .deterministic([uuid(280), uuid(281)])
    )

    _ = try await repository.create(
      ScheduleBlockInput(
        title: "First",
        start: date(9, 10),
        end: date(10, 10)
      ),
      actingUserID: currentUserID
    )
    _ = try await repository.create(
      ScheduleBlockInput(
        title: "Second",
        start: date(9, 40),
        end: date(10, 40)
      ),
      actingUserID: currentUserID
    )

    let snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.count, 2)
  }

  @MainActor
  func testRejectsCorruptSeeds() throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let scheduleID = uuid(290)
    let validSchedule = try schedule(
      id: scheduleID,
      ownerID: currentUserID,
      title: "Schedule",
      startHour: 9,
      endHour: 10
    )

    XCTAssertThrowsError(
      try InMemoryScheduleRepository(
        currentUserID: currentUserID,
        schedules: [validSchedule, validSchedule]
      )
    ) {
      XCTAssertEqual(
        $0 as? ScheduleRepositoryError,
        .duplicateScheduleID(scheduleID)
      )
    }

    let wrongOwnerSchedule = try schedule(
      id: uuid(291),
      ownerID: uuid(292),
      title: "Wrong owner",
      startHour: 9,
      endHour: 10
    )
    XCTAssertThrowsError(
      try InMemoryScheduleRepository(
        currentUserID: currentUserID,
        schedules: [wrongOwnerSchedule]
      )
    ) {
      XCTAssertEqual(
        $0 as? ScheduleRepositoryError,
        .invalidScheduleOwner(scheduleID: wrongOwnerSchedule.id)
      )
    }
  }

  @MainActor
  func testRepositoryInstancesDoNotShareMutations() async throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let seed = try schedule(
      id: uuid(300),
      ownerID: currentUserID,
      title: "Seed",
      startHour: 9,
      endHour: 10
    )
    let firstRepository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [seed],
      uuidGenerator: .deterministic([uuid(301)])
    )
    let secondRepository = try InMemoryScheduleRepository(
      currentUserID: currentUserID,
      schedules: [seed],
      uuidGenerator: .deterministic([uuid(302)])
    )

    _ = try await firstRepository.create(
      input(title: "New", startHour: 11, endHour: 12),
      actingUserID: currentUserID
    )

    let firstSnapshot = try await firstRepository.snapshot()
    let secondSnapshot = try await secondRepository.snapshot()
    XCTAssertEqual(firstSnapshot.currentUserSchedules.count, 2)
    XCTAssertEqual(secondSnapshot.currentUserSchedules, [seed])
  }

  private func input(
    title: String,
    startHour: Int,
    endHour: Int
  ) -> ScheduleBlockInput {
    ScheduleBlockInput(
      title: title,
      start: date(startHour, 0),
      end: date(endHour, 0)
    )
  }

  private func schedule(
    id: UUID,
    ownerID: UUID,
    title: String,
    startHour: Int,
    endHour: Int
  ) throws -> ScheduleBlock {
    try ScheduleBlock(
      id: id,
      ownerID: ownerID,
      title: title,
      start: date(startHour, 0),
      end: date(endHour, 0)
    )
  }

  private func interval(
    _ startHour: Int,
    _ startMinute: Int,
    _ endHour: Int,
    _ endMinute: Int
  ) throws -> BusyInterval {
    try BusyInterval(
      start: date(startHour, startMinute),
      end: date(endHour, endMinute)
    )
  }

  private func date(_ hour: Int, _ minute: Int) -> Date {
    let calendar = MoyeobaTime.seoulCalendar()
    return calendar.date(
      bySettingHour: hour,
      minute: minute,
      second: 0,
      of: MoyeobaTime.testReferenceDate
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
