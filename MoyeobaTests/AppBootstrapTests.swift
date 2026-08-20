import XCTest

@testable import Moyeoba

final class AppBootstrapTests: XCTestCase {
  @MainActor
  func testMissingLazilySeedsThenCatchesUpBeforePublishingReady()
    async throws
  {
    let seed = try snapshot(for: DemoScenarios.standard)
    var calls: [String] = []
    var seedCallCount = 0
    var builtSnapshots: [AppDomainSnapshot] = []
    let persistence = BootstrapPersistenceSpy(
      outcomes: [.missing],
      onLoad: { calls.append("load") },
      onReplace: { _ in calls.append("replace") }
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: {
        seedCallCount += 1
        calls.append("seed")
        return seed
      },
      environmentBuilder: { snapshot in
        builtSnapshots.append(snapshot)
        calls.append("build")
        return try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in calls.append("catch-up") }
    )

    XCTAssertEqual(seedCallCount, 0)
    await model.startIfNeeded()

    XCTAssertEqual(
      calls,
      ["load", "seed", "replace", "build", "catch-up"]
    )
    XCTAssertEqual(seedCallCount, 1)
    XCTAssertEqual(persistence.replacedSnapshots, [seed])
    XCTAssertEqual(builtSnapshots, [seed])
    XCTAssertEqual(persistence.maintenanceCallCount, 1)
    XCTAssertNotNil(model.environment)
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testLoadedSnapshotIsUsedExactlyWithoutCreatingOrMergingSeed()
    async throws
  {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let unusedSeed = try snapshot(for: DemoScenarios.standard)
    var seedCallCount = 0
    var builtSnapshots: [AppDomainSnapshot] = []
    var catchUpCallCount = 0
    let persistence = BootstrapPersistenceSpy(outcomes: [.loaded(loaded)])
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: {
        seedCallCount += 1
        return unusedSeed
      },
      environmentBuilder: { snapshot in
        builtSnapshots.append(snapshot)
        return try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in catchUpCallCount += 1 }
    )

    await model.startIfNeeded()

    XCTAssertEqual(seedCallCount, 0)
    XCTAssertTrue(persistence.replacedSnapshots.isEmpty)
    XCTAssertEqual(builtSnapshots, [loaded])
    XCTAssertEqual(catchUpCallCount, 1)
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testTypedLoadFailuresEnterDistinctRecoveryWithoutSeedFallback()
    async throws
  {
    let unusedSeed = try snapshot(for: DemoScenarios.standard)
    let outcomes: [AppSnapshotLoadOutcome] = [
      .corrupt(.malformedRecord),
      .corrupt(.oversizedSnapshot),
      .unsupportedVersion(7, .newerThanSupported),
      .readFailure(.permissionDenied),
    ]

    for outcome in outcomes {
      var seedCallCount = 0
      var buildCallCount = 0
      var catchUpCallCount = 0
      let persistence = BootstrapPersistenceSpy(outcomes: [outcome])
      let model = AppBootstrapModel(
        persistence: persistence,
        seedProvider: {
          seedCallCount += 1
          return unusedSeed
        },
        environmentBuilder: { _ in
          buildCallCount += 1
          return try AppEnvironment.demo(scenario: DemoScenarios.empty)
        },
        waitlistCatchUp: { _ in catchUpCallCount += 1 }
      )

      await model.startIfNeeded()

      XCTAssertEqual(seedCallCount, 0)
      XCTAssertEqual(buildCallCount, 0)
      XCTAssertEqual(catchUpCallCount, 0)
      XCTAssertTrue(persistence.replacedSnapshots.isEmpty)
      XCTAssertNil(model.environment)
      guard case .recovery(let recovery) = model.phase else {
        XCTFail("A typed load failure must enter recovery")
        continue
      }
      assertRecovery(recovery.reason, matches: outcome)
    }
  }

  @MainActor
  func testRetryReloadsTypedOutcomeWithoutImplicitReset() async throws {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let unusedSeed = try snapshot(for: DemoScenarios.standard)
    var seedCallCount = 0
    let persistence = BootstrapPersistenceSpy(
      outcomes: [
        .corrupt(.domainInvalid),
        .corrupt(.domainInvalid),
        .loaded(loaded),
      ]
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: {
        seedCallCount += 1
        return unusedSeed
      },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in }
    )

    await model.startIfNeeded()
    assertCorruptRecovery(model.phase, reason: .domainInvalid)

    await model.retryRecovery()
    assertCorruptRecovery(model.phase, reason: .domainInvalid)

    await model.retryRecovery()

    XCTAssertEqual(persistence.loadCallCount, 3)
    XCTAssertTrue(persistence.replacedSnapshots.isEmpty)
    XCTAssertEqual(seedCallCount, 0)
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testResetIsLazyAndConfirmedOnlyThenReplacesEnvironmentGeneration()
    async throws
  {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let seed = try snapshot(for: DemoScenarios.standard)
    var seedCallCount = 0
    var builtEnvironments: [AppEnvironment] = []
    var builtSnapshots: [AppDomainSnapshot] = []
    var catchUpCallCount = 0
    let persistence = BootstrapPersistenceSpy(outcomes: [.loaded(loaded)])
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: {
        seedCallCount += 1
        return seed
      },
      environmentBuilder: { snapshot in
        builtSnapshots.append(snapshot)
        let environment = try AppEnvironment.demo(
          scenario: DemoScenarios.empty
        )
        builtEnvironments.append(environment)
        return environment
      },
      waitlistCatchUp: { _ in catchUpCallCount += 1 }
    )

    await model.startIfNeeded()
    let originalEnvironment = try XCTUnwrap(model.environment)
    assertReady(model.phase, generation: 1)

    model.requestReset()
    XCTAssertTrue(model.isResetConfirmationPresented)
    XCTAssertEqual(seedCallCount, 0)
    XCTAssertTrue(persistence.replacedSnapshots.isEmpty)

    model.cancelReset()
    XCTAssertFalse(model.isResetConfirmationPresented)
    XCTAssertEqual(seedCallCount, 0)
    XCTAssertTrue(persistence.replacedSnapshots.isEmpty)
    XCTAssertTrue(model.environment === originalEnvironment)

    model.requestReset()
    await model.confirmReset()

    XCTAssertFalse(model.isResetConfirmationPresented)
    XCTAssertEqual(seedCallCount, 1)
    XCTAssertEqual(persistence.replacedSnapshots, [seed])
    XCTAssertEqual(builtSnapshots, [loaded, seed])
    XCTAssertEqual(builtEnvironments.count, 2)
    XCTAssertEqual(catchUpCallCount, 2)
    XCTAssertFalse(model.environment === originalEnvironment)
    assertReady(model.phase, generation: 2)
  }

  @MainActor
  func testResetFailureRestoresOriginAndPreservesTypedFailure()
    async throws
  {
    let seed = try snapshot(for: DemoScenarios.standard)
    let persistence = BootstrapPersistenceSpy(
      outcomes: [.unsupportedVersion(9, .newerThanSupported)],
      replaceErrors: [.atomicReplace]
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { seed },
      environmentBuilder: { _ in
        XCTFail("A failed reset must not build an environment")
        return try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in
        XCTFail("A failed reset must not catch up")
      }
    )

    await model.startIfNeeded()
    model.requestReset()
    await model.confirmReset()

    XCTAssertEqual(persistence.replacedSnapshots, [seed])
    XCTAssertNil(model.environment)
    guard case .recovery(let recovery) = model.phase else {
      return XCTFail("Reset failure must restore recovery")
    }
    guard
      case .unsupportedVersion(let version, let mismatch) =
        recovery.reason
    else {
      return XCTFail("Reset failure must preserve the original reason")
    }
    XCTAssertEqual(version, 9)
    XCTAssertEqual(mismatch, .newerThanSupported)
    XCTAssertEqual(
      recovery.resetFailure as? AppSnapshotCommitError,
      .atomicReplace
    )
  }

  @MainActor
  func testReadyResetFailureKeepsOriginalEnvironmentAndGeneration()
    async throws
  {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let seed = try snapshot(for: DemoScenarios.standard)
    let persistence = BootstrapPersistenceSpy(
      outcomes: [.loaded(loaded)],
      replaceErrors: [.atomicReplace]
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { seed },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in }
    )

    await model.startIfNeeded()
    let originalEnvironment = try XCTUnwrap(model.environment)

    model.requestReset()
    await model.confirmReset()

    XCTAssertTrue(model.environment === originalEnvironment)
    XCTAssertEqual(
      model.readyResetFailure as? AppSnapshotCommitError,
      .atomicReplace
    )
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testSeedWriteAndCatchUpFailuresNeverPublishEnvironment()
    async throws
  {
    let seed = try snapshot(for: DemoScenarios.standard)
    let writeFailurePersistence = BootstrapPersistenceSpy(
      outcomes: [.missing],
      replaceErrors: [.temporaryWrite]
    )
    var writeFailureBuildCount = 0
    let writeFailureModel = AppBootstrapModel(
      persistence: writeFailurePersistence,
      seedProvider: { seed },
      environmentBuilder: { _ in
        writeFailureBuildCount += 1
        return try AppEnvironment.demo(scenario: DemoScenarios.empty)
      }
    )

    await writeFailureModel.startIfNeeded()

    XCTAssertEqual(writeFailureBuildCount, 0)
    XCTAssertNil(writeFailureModel.environment)
    guard case .recovery(let writeRecovery) = writeFailureModel.phase,
      case .seedWriteFailure(let writeError) = writeRecovery.reason
    else {
      return XCTFail("Seed write failure must enter typed recovery")
    }
    XCTAssertEqual(
      writeError as? AppSnapshotCommitError,
      .temporaryWrite
    )

    let catchUpPersistence = BootstrapPersistenceSpy(
      outcomes: [.loaded(seed)]
    )
    let catchUpModel = AppBootstrapModel(
      persistence: catchUpPersistence,
      seedProvider: { seed },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in throw BootstrapFixtureError.catchUp }
    )

    await catchUpModel.startIfNeeded()

    XCTAssertNil(catchUpModel.environment)
    guard case .recovery(let catchUpRecovery) = catchUpModel.phase,
      case .catchUpFailure(let catchUpError) = catchUpRecovery.reason
    else {
      return XCTFail("Catch-up failure must enter recovery")
    }
    XCTAssertEqual(catchUpError as? BootstrapFixtureError, .catchUp)
  }

  @MainActor
  func testReadFailureRecoveryDisallowsResetButKeepsRetry() async throws {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let unusedSeed = try snapshot(for: DemoScenarios.standard)
    var seedCallCount = 0
    let persistence = BootstrapPersistenceSpy(
      outcomes: [.readFailure(.io), .loaded(loaded)]
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: {
        seedCallCount += 1
        return unusedSeed
      },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in }
    )

    await model.startIfNeeded()

    guard case .recovery(let recovery) = model.phase else {
      return XCTFail("Read failure must enter recovery")
    }
    XCTAssertFalse(recovery.allowsDestructiveReset)

    model.requestReset()
    XCTAssertFalse(model.isResetConfirmationPresented)
    await model.confirmReset()
    XCTAssertEqual(seedCallCount, 0)
    XCTAssertTrue(persistence.replacedSnapshots.isEmpty)

    await model.retryRecovery()

    XCTAssertEqual(persistence.loadCallCount, 2)
    XCTAssertEqual(seedCallCount, 0)
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testCorruptRecoveryAllowsConfirmedDestructiveReset() async throws {
    let seed = try snapshot(for: DemoScenarios.standard)
    let persistence = BootstrapPersistenceSpy(
      outcomes: [.corrupt(.malformedRecord)]
    )
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { seed },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in }
    )

    await model.startIfNeeded()

    guard case .recovery(let recovery) = model.phase else {
      return XCTFail("Corrupt store must enter recovery")
    }
    XCTAssertTrue(recovery.allowsDestructiveReset)

    model.requestReset()
    XCTAssertTrue(model.isResetConfirmationPresented)
    await model.confirmReset()

    XCTAssertEqual(persistence.replacedSnapshots, [seed])
    assertReady(model.phase, generation: 1)
  }

  @MainActor
  func testBusyCatchUpSerializesRepeatedStartRetryAndReset() async throws {
    let loaded = try snapshot(for: DemoScenarios.empty)
    let persistence = BootstrapPersistenceSpy(outcomes: [.loaded(loaded)])
    let gate = BootstrapCatchUpGate()
    let model = AppBootstrapModel(
      persistence: persistence,
      seedProvider: { loaded },
      environmentBuilder: { _ in
        try AppEnvironment.demo(scenario: DemoScenarios.empty)
      },
      waitlistCatchUp: { _ in try await gate.wait() }
    )

    let firstStart = Task { @MainActor in
      await model.startIfNeeded()
    }
    for _ in 0..<100 where gate.callCount == 0 {
      await Task.yield()
    }
    XCTAssertEqual(gate.callCount, 1)

    await model.startIfNeeded()
    await model.retryRecovery()
    model.requestReset()

    XCTAssertEqual(persistence.loadCallCount, 1)
    XCTAssertEqual(gate.callCount, 1)
    XCTAssertFalse(model.isResetConfirmationPresented)

    gate.succeed()
    await firstStart.value

    XCTAssertEqual(persistence.loadCallCount, 1)
    assertReady(model.phase, generation: 1)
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

  private func assertCorruptRecovery(
    _ phase: AppBootstrapPhase,
    reason: AppSnapshotCorruption,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    guard case .recovery(let recovery) = phase,
      case .corrupt(let actualReason) = recovery.reason
    else {
      return XCTFail("Expected corrupt recovery", file: file, line: line)
    }
    XCTAssertEqual(actualReason, reason, file: file, line: line)
  }

  private func assertRecovery(
    _ reason: AppBootstrapRecoveryReason,
    matches outcome: AppSnapshotLoadOutcome,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    switch (reason, outcome) {
    case (.corrupt(let actual), .corrupt(let expected)):
      XCTAssertEqual(actual, expected, file: file, line: line)
    case (
      .unsupportedVersion(let actualVersion, let actualMismatch),
      .unsupportedVersion(let expectedVersion, let expectedMismatch)
    ):
      XCTAssertEqual(
        actualVersion,
        expectedVersion,
        file: file,
        line: line
      )
      XCTAssertEqual(
        actualMismatch,
        expectedMismatch,
        file: file,
        line: line
      )
    case (.readFailure(let actual), .readFailure(let expected)):
      XCTAssertEqual(actual, expected, file: file, line: line)
    default:
      XCTFail("Recovery did not preserve typed outcome", file: file, line: line)
    }
  }
}

private enum BootstrapFixtureError: Error, Equatable {
  case catchUp
}

private final class BootstrapPersistenceSpy: AppSnapshotPersistence {
  private var outcomes: [AppSnapshotLoadOutcome]
  private var replaceErrors: [AppSnapshotCommitError]
  private let onLoad: () -> Void
  private let onReplace: (AppDomainSnapshot) -> Void

  private(set) var loadCallCount = 0
  private(set) var maintenanceCallCount = 0
  private(set) var replacedSnapshots: [AppDomainSnapshot] = []

  init(
    outcomes: [AppSnapshotLoadOutcome],
    replaceErrors: [AppSnapshotCommitError] = [],
    onLoad: @escaping () -> Void = {},
    onReplace: @escaping (AppDomainSnapshot) -> Void = { _ in }
  ) {
    self.outcomes = outcomes
    self.replaceErrors = replaceErrors
    self.onLoad = onLoad
    self.onReplace = onReplace
  }

  func load() -> AppSnapshotLoadOutcome {
    loadCallCount += 1
    onLoad()
    guard !outcomes.isEmpty else {
      preconditionFailure("A bootstrap load outcome must be configured")
    }
    return outcomes.removeFirst()
  }

  func removeOrphanedTemporaryFiles() {
    maintenanceCallCount += 1
  }

  func replace(with snapshot: AppDomainSnapshot) throws {
    replacedSnapshots.append(snapshot)
    onReplace(snapshot)
    guard !replaceErrors.isEmpty else { return }
    throw replaceErrors.removeFirst()
  }
}

@MainActor
private final class BootstrapCatchUpGate {
  private var continuation: CheckedContinuation<Void, any Error>?
  private(set) var callCount = 0

  func wait() async throws {
    callCount += 1
    try await withCheckedThrowingContinuation { continuation in
      self.continuation = continuation
    }
  }

  func succeed() {
    continuation?.resume()
    continuation = nil
  }
}
