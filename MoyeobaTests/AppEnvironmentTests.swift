import XCTest

@testable import Moyeoba

final class AppEnvironmentTests: XCTestCase {
  @MainActor
  func testEnvironmentPreservesInjectedRepositoryIdentity() throws {
    let currentUserID = DemoCatalog.standard.currentUser.id
    let scheduleRepository = try InMemoryScheduleRepository(
      currentUserID: currentUserID
    )
    let eventRepository = try InMemoryEventRepository(
      currentUserID: currentUserID,
      groups: DemoCatalog.standard.groups
    )
    let environment = AppEnvironment(
      catalog: .standard,
      scheduleRepository: scheduleRepository,
      eventRepository: eventRepository,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    XCTAssertTrue(environment.scheduleRepository === scheduleRepository)
    XCTAssertTrue(environment.eventRepository === eventRepository)
    XCTAssertEqual(environment.clock.now(), MoyeobaTime.testReferenceDate)
    XCTAssertTrue(
      environment.scheduleRepository === environment.scheduleRepository
    )
    XCTAssertTrue(environment.eventRepository === environment.eventRepository)
  }

  @MainActor
  func testDemoFactoriesCreateIsolatedRepositoryInstances() async throws {
    let firstEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.standard,
      scheduleUUIDGenerator: .deterministic([uuid(500)]),
      eventUUIDGenerator: .deterministic([uuid(501)])
    )
    let secondEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.standard,
      scheduleUUIDGenerator: .deterministic([uuid(502)]),
      eventUUIDGenerator: .deterministic([uuid(503)])
    )
    let currentUserID = firstEnvironment.catalog.currentUser.id

    _ = try await firstEnvironment.scheduleRepository.create(
      ScheduleBlockInput(
        title: "New",
        start: MoyeobaTime.testReferenceDate,
        end: MoyeobaTime.testReferenceDate.addingTimeInterval(60 * 60)
      ),
      actingUserID: currentUserID
    )
    let firstSnapshot = try await firstEnvironment.scheduleRepository.snapshot(
      includingBusyIntervalsFor: []
    )
    let secondSnapshot = try await secondEnvironment.scheduleRepository.snapshot(
      includingBusyIntervalsFor: []
    )

    XCTAssertEqual(
      firstSnapshot.currentUserSchedules.count,
      secondSnapshot.currentUserSchedules.count + 1
    )
    XCTAssertFalse(
      firstEnvironment.scheduleRepository
        === secondEnvironment.scheduleRepository
    )
    XCTAssertFalse(
      firstEnvironment.eventRepository === secondEnvironment.eventRepository
    )
  }

  @MainActor
  func testDemoInjectsSameClockIntoEventOperations() async throws {
    let clock = AppClock.fixed(MoyeobaTime.testReferenceDate)
    let environment = try AppEnvironment.demo(
      scenario: DemoScenarios.standard,
      clock: clock
    )
    let snapshot = try await environment.eventRepository.snapshot()
    let event = try XCTUnwrap(snapshot.events.first)

    let updated = try await environment.eventRepository.updateDetails(
      for: event.id,
      with: EventDetailsUpdateInput(
        title: "동일 clock 검증",
        location: event.location,
        capacity: event.capacity
      ),
      actingUserID: environment.catalog.currentUser.id
    )

    XCTAssertEqual(updated.title, "동일 clock 검증")
  }

  @MainActor
  func testPersistentFactoryPreservesCalendarProviderIdentity() throws {
    let scenario = DemoScenarios.standard
    let snapshot = try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events,
      schedulingSessions: scenario.schedulingSessions
    )
    let persistence = AppEnvironmentSnapshotPersistenceStub()
    let provider = DisconnectedAppleCalendarBusyProvider()

    let environment = AppEnvironment.persistent(
      snapshot: snapshot,
      persistence: persistence,
      appleCalendarBusyProvider: provider
    )

    XCTAssertTrue(environment.appleCalendarBusyProvider === provider)
  }

  @MainActor
  func testNamedFixturesProduceExpectedRepositoryState() async throws {
    let emptyEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.empty
    )
    let capacityEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.capacityFull
    )
    let waitlistedEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.currentUserWaitlisted
    )
    let noCandidatesEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.noSchedulingCandidates
    )
    let coordinatingEnvironment = try AppEnvironment.demo(
      scenario: DemoScenarios.accessibilityCoordinatingSession
    )

    let emptySchedule = try await emptyEnvironment.scheduleRepository.snapshot(
      includingBusyIntervalsFor: []
    )
    let emptyEvents = try await emptyEnvironment.eventRepository.snapshot()
    XCTAssertTrue(emptySchedule.currentUserSchedules.isEmpty)
    XCTAssertTrue(emptyEvents.events.isEmpty)

    let capacitySnapshot = try await capacityEnvironment.eventRepository
      .snapshot()
    let capacityEvent = try XCTUnwrap(capacitySnapshot.events.first)
    XCTAssertEqual(capacityEvent.attendingCount, capacityEvent.capacity)

    let waitlistedSnapshot = try await waitlistedEnvironment.eventRepository
      .snapshot()
    let waitlistedEvent = try XCTUnwrap(waitlistedSnapshot.events.first)
    XCTAssertEqual(
      waitlistedEvent.participant(
        withID: waitlistedEnvironment.catalog.currentUser.id
      )?.status,
      .waitlisted
    )
    XCTAssertEqual(waitlistedEvent.waitlist.count, 1)

    let otherParticipantIDs = Set(
      noCandidatesEnvironment.catalog.users
        .map(\.id)
        .filter { $0 != noCandidatesEnvironment.catalog.currentUser.id }
    )
    let noCandidatesSchedule =
      try await noCandidatesEnvironment
      .scheduleRepository.snapshot(
        includingBusyIntervalsFor: otherParticipantIDs
      )
    XCTAssertTrue(
      noCandidatesSchedule.participantBusyIntervals.allSatisfy {
        $0.intervals == DemoScenarios.noSchedulingCandidateRanges
      }
    )

    let coordinatingRepository = try XCTUnwrap(
      coordinatingEnvironment.schedulingSessionRepository
    )
    let coordinatingSnapshot = try await coordinatingRepository.snapshot()
    XCTAssertEqual(
      coordinatingSnapshot.coordinatingSessions.map(\.title),
      ["접근성 일정 조율"]
    )
  }

  func testProductionStandardScenariosKeepSchedulingSessionsEmpty()
    throws
  {
    XCTAssertTrue(DemoScenarios.standard.schedulingSessions.isEmpty)
    let shiftedStandard = try DemoScenarios.standard(
      relativeTo: MoyeobaTime.testReferenceDate.addingTimeInterval(86_400)
    )
    XCTAssertTrue(shiftedStandard.schedulingSessions.isEmpty)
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

private final class AppEnvironmentSnapshotPersistenceStub:
  AppSnapshotPersistence
{
  func load() -> AppSnapshotLoadOutcome { .missing }

  func replace(with snapshot: AppDomainSnapshot) throws {}
}
