import Foundation
import XCTest

@testable import Moyeoba

final class AppShellTests: XCTestCase {
  @MainActor
  func testTabModelsReloadLatestSnapshotsIndependently() async throws {
    let standardEvent = try XCTUnwrap(DemoScenarios.standard.events.first)
    let capacityEvent = try XCTUnwrap(
      DemoScenarios.capacityFull.events.first
    )
    let standardSchedule = try XCTUnwrap(
      DemoScenarios.standard.schedules.first
    )
    let eventRepository = ShellEventRepositorySpy(
      snapshot: EventSnapshot(events: [standardEvent])
    )
    let scheduleRepository = ShellScheduleRepositorySpy(
      snapshot: ScheduleSnapshot(
        currentUserID: DemoCatalog.standard.currentUser.id,
        currentUserSchedules: [standardSchedule],
        participantBusyIntervals: []
      )
    )
    let homeModel = HomeTabModel(
      eventRepository: eventRepository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let scheduleModel = ScheduleTabModel(
      currentUserID: DemoCatalog.standard.currentUser.id,
      scheduleRepository: scheduleRepository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    await homeModel.reload()
    XCTAssertEqual(
      homeModel.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [standardEvent],
          coordinatingSessions: []
        )
      )
    )

    scheduleRepository.snapshotValue = ScheduleSnapshot(
      currentUserID: DemoCatalog.standard.currentUser.id,
      currentUserSchedules: [],
      participantBusyIntervals: []
    )
    await scheduleModel.reload()
    XCTAssertEqual(scheduleModel.phase, .loaded([]))

    eventRepository.snapshotValue = EventSnapshot(events: [capacityEvent])
    await homeModel.reload()
    XCTAssertEqual(
      homeModel.phase,
      .loaded(
        HomeTabSnapshot(
          upcomingEvents: [capacityEvent],
          coordinatingSessions: []
        )
      )
    )

    XCTAssertEqual(eventRepository.snapshotCallCount, 2)
    XCTAssertEqual(scheduleRepository.snapshotCallCount, 1)
  }
}

private enum ShellRepositorySpyError: Error {
  case unsupportedMutation
}

@MainActor
private final class ShellEventRepositorySpy: EventRepository {
  var snapshotValue: EventSnapshot
  private(set) var snapshotCallCount = 0

  init(snapshot: EventSnapshot) {
    snapshotValue = snapshot
  }

  func snapshot() async throws -> EventSnapshot {
    snapshotCallCount += 1
    return snapshotValue
  }

  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    throw ShellRepositorySpyError.unsupportedMutation
  }
}

@MainActor
private final class ShellScheduleRepositorySpy: ScheduleRepository {
  var snapshotValue: ScheduleSnapshot
  private(set) var snapshotCallCount = 0

  init(snapshot: ScheduleSnapshot) {
    snapshotValue = snapshot
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID>
  ) async throws -> ScheduleSnapshot {
    snapshotCallCount += 1
    return snapshotValue
  }

  func createBatch(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) async throws -> [ScheduleBlock] {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    throw ShellRepositorySpyError.unsupportedMutation
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    throw ShellRepositorySpyError.unsupportedMutation
  }
}
