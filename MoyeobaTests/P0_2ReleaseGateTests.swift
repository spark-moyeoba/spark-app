import Foundation
import XCTest

@testable import Moyeoba

final class P0_2ReleaseGateTests: XCTestCase {
  @MainActor
  func testPersistentRepositoriesReopenExactSnapshotWithoutSeedMerge()
    async throws
  {
    let location = try temporarySnapshotLocation()
    defer { try? FileManager.default.removeItem(at: location.directory) }

    let initial = try snapshot(for: DemoScenarios.waitlistManagement)
    let persistence = AtomicAppSnapshotPersistence(fileURL: location.file)
    try persistence.replace(with: initial)

    let replacementScheduleID = uuid(9_001)
    let cancelledEventID = uuid(9_002)
    let calendar = ReleaseGateCalendarSpy(status: .notDetermined)
    var environment: AppEnvironment? = AppEnvironment.persistent(
      snapshot: initial,
      persistence: persistence,
      scheduleUUIDGenerator: .deterministic([replacementScheduleID]),
      eventUUIDGenerator: .deterministic([cancelledEventID]),
      appleCalendarBusyProvider: calendar,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let currentUserID = initial.catalog.currentUser.id
    let initialScheduleID = try XCTUnwrap(initial.schedules.first?.id)

    try await environment?.scheduleRepository.delete(
      id: initialScheduleID,
      actingUserID: currentUserID
    )
    let createdSchedule = try await environment?.scheduleRepository.create(
      ScheduleBlockInput(
        title: "재오픈 검증 일정",
        start: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 60 * 60),
        end: MoyeobaTime.testReferenceDate.addingTimeInterval(3 * 60 * 60)
      ),
      actingUserID: currentUserID
    )
    XCTAssertEqual(createdSchedule?.id, replacementScheduleID)

    let waitlistEvent = try XCTUnwrap(initial.events.first)
    let reviewedParticipantID = try XCTUnwrap(
      waitlistEvent.waitlist.first?.participantID
    )
    let reviewedEvent = try await environment?.eventRepository.reviewWaitlist(
      for: waitlistEvent.id,
      participantID: reviewedParticipantID,
      decision: .approve,
      actingUserID: currentUserID
    )
    XCTAssertEqual(
      reviewedEvent?.waitlistEntry(for: reviewedParticipantID)?.status,
      .approved
    )

    let group = try XCTUnwrap(initial.catalog.groups.first)
    let cancellableEvent = try await environment?.eventRepository.create(
      EventCreationInput(
        groupID: group.id,
        creatorID: currentUserID,
        title: "취소 수명주기 검증",
        location: nil,
        start: MoyeobaTime.testReferenceDate.addingTimeInterval(2 * 24 * 60 * 60),
        end: MoyeobaTime.testReferenceDate.addingTimeInterval(
          2 * 24 * 60 * 60 + 60 * 60
        ),
        capacity: group.memberIDs.count
      ),
      actingUserID: currentUserID
    )
    XCTAssertEqual(cancellableEvent?.id, cancelledEventID)
    let cancelled = try await environment?.eventRepository.cancel(
      eventID: cancelledEventID,
      actingUserID: currentUserID
    )
    XCTAssertEqual(cancelled?.lifecycle, .cancelled)

    let committed = try loadedSnapshot(from: persistence.load())
    environment = nil

    XCTAssertEqual(committed.schedules.map(\.id), [replacementScheduleID])
    XCTAssertFalse(committed.schedules.contains { $0.id == initialScheduleID })
    XCTAssertEqual(
      committed.events.first(where: { $0.id == cancelledEventID })?.lifecycle,
      .cancelled
    )
    XCTAssertEqual(
      committed.events.first(where: { $0.id == waitlistEvent.id })?
        .waitlistEntry(for: reviewedParticipantID)?.status,
      .approved
    )
    XCTAssertEqual(
      try FileManager.default.contentsOfDirectory(
        at: location.directory,
        includingPropertiesForKeys: nil
      ).map(\.lastPathComponent),
      [location.file.lastPathComponent]
    )

    let reopenedPersistence = AtomicAppSnapshotPersistence(
      fileURL: location.file
    )
    let reopenedSnapshot = try loadedSnapshot(from: reopenedPersistence.load())
    XCTAssertEqual(reopenedSnapshot, committed)

    var seedCallCount = 0
    let bootstrap = AppBootstrapModel(
      persistence: reopenedPersistence,
      seedProvider: {
        seedCallCount += 1
        return try self.snapshot(for: DemoScenarios.standard)
      },
      environmentBuilder: { snapshot in
        AppEnvironment.persistent(
          snapshot: snapshot,
          persistence: reopenedPersistence,
          appleCalendarBusyProvider: calendar,
          clock: .fixed(MoyeobaTime.testReferenceDate)
        )
      }
    )

    await bootstrap.startIfNeeded()

    assertReady(bootstrap.phase, generation: 1)
    XCTAssertEqual(seedCallCount, 0)
    let reopenedEnvironment = try XCTUnwrap(bootstrap.environment)
    let otherUserIDs = Set(
      committed.catalog.users.map(\.id).filter { $0 != currentUserID }
    )
    let reopenedSchedules = try await reopenedEnvironment.scheduleRepository
      .snapshot(includingBusyIntervalsFor: otherUserIDs)
    let reopenedEvents = try await reopenedEnvironment.eventRepository.snapshot()
    let reopenedRoot = try AppDomainSnapshot(
      catalog: reopenedEnvironment.catalog,
      schedules: reopenedSchedules.currentUserSchedules,
      participantBusyIntervals: reopenedSchedules.participantBusyIntervals,
      events: reopenedEvents.events
    )

    XCTAssertEqual(reopenedRoot, committed)
    XCTAssertEqual(try Data(contentsOf: location.file), try AppSnapshotV2Codec().encode(committed))
    XCTAssertEqual(calendar.requestCallCount, 0)
    XCTAssertEqual(calendar.fetchCallCount, 0)
  }

  @MainActor
  func testBootstrapCommitsExpiredOfferCatchUpBeforeReadyAndReopenIsIdempotent()
    async throws
  {
    let location = try temporarySnapshotLocation()
    defer { try? FileManager.default.removeItem(at: location.directory) }

    let initial = try snapshot(for: DemoScenarios.currentUserOfferExpired)
    let persistence = AtomicAppSnapshotPersistence(fileURL: location.file)
    try persistence.replace(with: initial)
    let bytesBeforeCatchUp = try Data(contentsOf: location.file)
    let calendar = ReleaseGateCalendarSpy(status: .denied)

    var caughtUpEvents: EventSnapshot?
    var persistedDuringCatchUp: AppDomainSnapshot?
    let bootstrap = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { initial },
      environmentBuilder: { snapshot in
        AppEnvironment.persistent(
          snapshot: snapshot,
          persistence: persistence,
          appleCalendarBusyProvider: calendar,
          clock: .fixed(MoyeobaTime.testReferenceDate)
        )
      },
      waitlistCatchUp: { environment in
        caughtUpEvents = try await environment.eventRepository.snapshot()
        persistedDuringCatchUp = try self.loadedSnapshot(
          from: persistence.load()
        )
      }
    )

    await bootstrap.startIfNeeded()

    assertReady(bootstrap.phase, generation: 1)
    XCTAssertNotEqual(try Data(contentsOf: location.file), bytesBeforeCatchUp)
    let caughtUp = try XCTUnwrap(caughtUpEvents)
    let persisted = try XCTUnwrap(persistedDuringCatchUp)
    XCTAssertEqual(persisted.events, caughtUp.events)

    let event = try XCTUnwrap(caughtUp.events.first)
    XCTAssertNil(event.participant(withID: initial.catalog.currentUser.id))
    XCTAssertEqual(event.waitlist.count, 1)
    guard case .offered(let expiration) = event.waitlist[0].status else {
      return XCTFail("The next approved entry must receive the released seat")
    }
    XCTAssertEqual(
      expiration,
      MoyeobaTime.testReferenceDate.addingTimeInterval(24 * 60 * 60)
    )

    let bytesBeforeReopen = try Data(contentsOf: location.file)
    let reopenedPersistence = AtomicAppSnapshotPersistence(
      fileURL: location.file
    )
    let reopenedSnapshot = try loadedSnapshot(from: reopenedPersistence.load())
    let reopenedEnvironment = AppEnvironment.persistent(
      snapshot: reopenedSnapshot,
      persistence: reopenedPersistence,
      appleCalendarBusyProvider: calendar,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let secondCatchUp = try await reopenedEnvironment.eventRepository.snapshot()

    XCTAssertEqual(secondCatchUp, caughtUp)
    XCTAssertEqual(try Data(contentsOf: location.file), bytesBeforeReopen)
    XCTAssertEqual(calendar.requestCallCount, 0)
    XCTAssertEqual(calendar.fetchCallCount, 0)
  }

  func testV2PayloadRecursivelyExcludesTransientCalendarAndRecommendationMetadata()
    throws
  {
    let snapshot = try snapshotWithSchedulingSession(
      for: DemoScenarios.currentUserOfferExpired
    )
    let payload = try AppSnapshotV2Codec().encode(snapshot)
    let object = try JSONSerialization.jsonObject(with: payload)
    let keys = recursiveJSONKeys(in: object)
    let lowercaseKeys = Set(keys.map { $0.lowercased() })
    let forbiddenKeys: Set<String> = [
      "attendees",
      "calendareventidentifier",
      "calendaridentifier",
      "calendaritemidentifier",
      "calendarqueryranges",
      "candidateranges",
      "eventcreationdraft",
      "eventidentifier",
      "manualcalendarfallback",
      "minimumparticipants",
      "notes",
      "recommendationresult",
      "schedulingmaterialization",
      "schedulingscope",
      "selectedcandidate",
      "sharepayload",
      "timelineevaluations",
      "url",
    ]

    XCTAssertTrue(lowercaseKeys.isDisjoint(with: forbiddenKeys))
    XCTAssertFalse(lowercaseKeys.contains { $0.contains("calendar") })
    XCTAssertFalse(lowercaseKeys.contains { $0.contains("recommendation") })
    XCTAssertTrue(
      keys.isSuperset(of: [
        "attendancePolicy", "events", "latestCandidateEnd",
        "offerExpiresAt", "schemaVersion", "searchStartDay", "sessions",
        "targetParticipantIDs", "waitlist",
      ]))
  }

  @MainActor
  func testExplicitCalendarBusyCalculationStaysTransientAcrossReopen()
    async throws
  {
    let location = try temporarySnapshotLocation()
    defer { try? FileManager.default.removeItem(at: location.directory) }

    let initial = try snapshot(for: DemoScenarios.standard)
    let persistence = AtomicAppSnapshotPersistence(fileURL: location.file)
    try persistence.replace(with: initial)
    let calendar = ReleaseGateCalendarSpy(
      status: .fullAccess,
      busyIntervals: [
        try BusyInterval(
          start: MoyeobaTime.testReferenceDate.addingTimeInterval(3 * 60 * 60),
          end: MoyeobaTime.testReferenceDate.addingTimeInterval(4 * 60 * 60)
        )
      ]
    )
    let environment = AppEnvironment.persistent(
      snapshot: initial,
      persistence: persistence,
      appleCalendarBusyProvider: calendar,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let draft = try creationDraft(for: initial)
    let model = EventCreationModel(
      draft: draft,
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )

    await model.setAppleCalendarIncluded(true)
    let bytesBeforeCalculation = try Data(contentsOf: location.file)
    await model.findCandidates()

    XCTAssertTrue(model.includesAppleCalendar)
    XCTAssertEqual(model.appleCalendarSourceState, .included)
    XCTAssertEqual(calendar.requestCallCount, 0)
    XCTAssertEqual(calendar.fetchCallCount, 1)
    XCTAssertEqual(try Data(contentsOf: location.file), bytesBeforeCalculation)
    XCTAssertEqual(try loadedSnapshot(from: persistence.load()), initial)

    let reopenedPersistence = AtomicAppSnapshotPersistence(
      fileURL: location.file
    )
    let reopenedSnapshot = try loadedSnapshot(from: reopenedPersistence.load())
    let reopenedCalendar = ReleaseGateCalendarSpy(status: .fullAccess)
    let reopenedEnvironment = AppEnvironment.persistent(
      snapshot: reopenedSnapshot,
      persistence: reopenedPersistence,
      appleCalendarBusyProvider: reopenedCalendar,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let reopenedModel = EventCreationModel(
      draft: draft,
      catalog: reopenedEnvironment.catalog,
      scheduleRepository: reopenedEnvironment.scheduleRepository,
      eventRepository: reopenedEnvironment.eventRepository,
      appleCalendarBusyProvider: reopenedEnvironment.appleCalendarBusyProvider,
      clock: reopenedEnvironment.clock
    )

    XCTAssertFalse(reopenedModel.includesAppleCalendar)
    XCTAssertEqual(reopenedModel.appleCalendarSourceState, .notIncluded)
    XCTAssertEqual(reopenedCalendar.authorizationCallCount, 0)
    XCTAssertEqual(reopenedCalendar.requestCallCount, 0)
    XCTAssertEqual(reopenedCalendar.fetchCallCount, 0)
  }

  @MainActor
  func testPersistentFindRescheduleCancelAndResetNeverImplicitlyAccessCalendar()
    async throws
  {
    let location = try temporarySnapshotLocation()
    defer { try? FileManager.default.removeItem(at: location.directory) }

    let initial = try snapshot(for: DemoScenarios.standard)
    let persistence = AtomicAppSnapshotPersistence(fileURL: location.file)
    try persistence.replace(with: initial)
    let calendar = ReleaseGateCalendarSpy(status: .notDetermined)
    let environment = AppEnvironment.persistent(
      snapshot: initial,
      persistence: persistence,
      appleCalendarBusyProvider: calendar,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let group = try XCTUnwrap(initial.catalog.groups.first)
    let draft = EventCreationDraft(
      title: "Calendar 비접근 검증",
      groupID: group.id,
      participantIDs: group.memberIDs,
      attendancePolicy: .everyone,
      schedulingScope: EventSchedulingScopeMaterializer().defaultScope(
        capturedNow: MoyeobaTime.testReferenceDate
      ),
      durationMinutes: 60,
      capacity: group.memberIDs.count,
      avoidancePresets: [],
      timeOrdering: .standard
    )
    let creationModel = EventCreationModel(
      draft: draft,
      catalog: environment.catalog,
      scheduleRepository: environment.scheduleRepository,
      eventRepository: environment.eventRepository,
      appleCalendarBusyProvider: environment.appleCalendarBusyProvider,
      clock: environment.clock
    )
    let bytesBeforeFind = try Data(contentsOf: location.file)

    await creationModel.findCandidates()

    XCTAssertEqual(try Data(contentsOf: location.file), bytesBeforeFind)
    XCTAssertEqual(calendar.authorizationCallCount, 0)
    XCTAssertEqual(calendar.requestCallCount, 0)
    XCTAssertEqual(calendar.fetchCallCount, 0)

    let event = try XCTUnwrap(initial.events.first)
    let shiftedStart = event.start.addingTimeInterval(60 * 60)
    let shiftedEnd = event.end.addingTimeInterval(60 * 60)
    _ = try await environment.eventRepository.reschedule(
      eventID: event.id,
      to: EventRescheduleInput(start: shiftedStart, end: shiftedEnd),
      actingUserID: initial.catalog.currentUser.id
    )
    _ = try await environment.eventRepository.cancel(
      eventID: event.id,
      actingUserID: initial.catalog.currentUser.id
    )

    let bootstrap = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { initial },
      environmentBuilder: { snapshot in
        AppEnvironment.persistent(
          snapshot: snapshot,
          persistence: persistence,
          appleCalendarBusyProvider: calendar,
          clock: .fixed(MoyeobaTime.testReferenceDate)
        )
      }
    )
    await bootstrap.startIfNeeded()
    bootstrap.requestReset()
    await bootstrap.confirmReset()

    assertReady(bootstrap.phase, generation: 2)
    XCTAssertEqual(calendar.authorizationCallCount, 0)
    XCTAssertEqual(calendar.requestCallCount, 0)
    XCTAssertEqual(calendar.fetchCallCount, 0)
    XCTAssertEqual(try loadedSnapshot(from: persistence.load()), initial)
  }

  private func snapshot(for scenario: DemoScenario) throws
    -> AppDomainSnapshot
  {
    try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events,
      schedulingSessions: scenario.schedulingSessions
    )
  }

  private func snapshotWithSchedulingSession(
    for scenario: DemoScenario
  ) throws -> AppDomainSnapshot {
    let base = try snapshot(for: scenario)
    let event = try XCTUnwrap(base.events.first)
    let group = try XCTUnwrap(
      base.catalog.groups.first { $0.id == event.groupID }
    )
    let calendar = MoyeobaTime.seoulCalendar()
    let schedulingScope = EventSchedulingScopeMaterializer(
      calendar: calendar
    ).defaultScope(capturedNow: MoyeobaTime.testReferenceDate)
    let session = try SchedulingSession(
      id: uuid(9_003),
      groupID: group.id,
      creatorID: event.creatorID,
      title: "V2 transient metadata 검증",
      durationMinutes: 60,
      attendancePolicy: .allOrganizers,
      targetParticipantIDs: group.memberIDs,
      schedulingScope: schedulingScope,
      avoidancePresets: [.lunch],
      timeOrdering: .earlier,
      capacity: group.memberIDs.count
    )
    return try AppDomainSnapshot(
      catalog: base.catalog,
      schedules: base.schedules,
      participantBusyIntervals: base.participantBusyIntervals,
      events: base.events,
      schedulingSessions: [session]
    )
  }

  private func loadedSnapshot(
    from outcome: AppSnapshotLoadOutcome
  ) throws -> AppDomainSnapshot {
    guard case .loaded(let snapshot) = outcome else {
      throw ReleaseGateTestError.unexpectedLoadOutcome
    }
    return snapshot
  }

  private func creationDraft(
    for snapshot: AppDomainSnapshot
  ) throws -> EventCreationDraft {
    let group = try XCTUnwrap(snapshot.catalog.groups.first)
    return EventCreationDraft(
      title: "Calendar 명시적 사용 검증",
      groupID: group.id,
      participantIDs: group.memberIDs,
      attendancePolicy: .everyone,
      schedulingScope: EventSchedulingScopeMaterializer().defaultScope(
        capturedNow: MoyeobaTime.testReferenceDate
      ),
      durationMinutes: 60,
      capacity: group.memberIDs.count,
      avoidancePresets: [],
      timeOrdering: .standard
    )
  }

  private func recursiveJSONKeys(in value: Any) -> Set<String> {
    if let dictionary = value as? [String: Any] {
      return dictionary.reduce(into: Set(dictionary.keys)) { keys, element in
        keys.formUnion(recursiveJSONKeys(in: element.value))
      }
    }
    if let array = value as? [Any] {
      return array.reduce(into: Set<String>()) { keys, element in
        keys.formUnion(recursiveJSONKeys(in: element))
      }
    }
    return []
  }

  private func temporarySnapshotLocation() throws -> (
    directory: URL,
    file: URL
  ) {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "moyeoba-p0-2-release-gate-\(UUID().uuidString.lowercased())",
        isDirectory: true
      )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: false
    )
    return (
      directory,
      directory.appendingPathComponent("app-snapshot-v1.json")
    )
  }

  private func assertReady(
    _ phase: AppBootstrapPhase,
    generation: Int,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    guard case .ready(let actualGeneration) = phase else {
      return XCTFail("Expected ready phase", file: file, line: line)
    }
    XCTAssertEqual(
      actualGeneration,
      generation,
      file: file,
      line: line
    )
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

private enum ReleaseGateTestError: Error {
  case unexpectedLoadOutcome
}

@MainActor
private final class ReleaseGateCalendarSpy: AppleCalendarBusyProviding {
  private let status: AppleCalendarAuthorization
  private let suppliedBusyIntervals: [BusyInterval]
  private(set) var authorizationCallCount = 0
  private(set) var requestCallCount = 0
  private(set) var fetchCallCount = 0

  init(
    status: AppleCalendarAuthorization,
    busyIntervals: [BusyInterval] = []
  ) {
    self.status = status
    suppliedBusyIntervals = busyIntervals
  }

  func authorizationStatus() -> AppleCalendarAuthorization {
    authorizationCallCount += 1
    return status
  }

  func requestFullAccess() async throws -> AppleCalendarAuthorization {
    requestCallCount += 1
    return status
  }

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval] {
    fetchCallCount += 1
    return suppliedBusyIntervals
  }
}
