import Foundation
import XCTest

@testable import Moyeoba

final class AppPersistenceTests: XCTestCase {
  func testV2GoldenPayloadIsCanonicalAndDeterministic() throws {
    let snapshot = try finalP03Snapshot()
    let codec = AppSnapshotV2Codec()

    let first = try codec.encode(snapshot)
    let second = try codec.encode(snapshot)
    let payload = String(decoding: first, as: UTF8.self)

    XCTAssertEqual(first, second)
    XCTAssertEqual(
      payload,
      """
      {"currentUserID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","events":[{"capacity":2,"creatorID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","end":"427056.3333333333","groupID":"ffffffff-ffff-4fff-8fff-fffffffffff1","id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2","lifecycle":"active","location":"회의실 3","participants":[{"status":"attending","userID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"},{"status":"waitlisted","userID":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"},{"status":"waitlisted","userID":"cccccccc-cccc-4ccc-8ccc-ccccccccccc3"},{"status":"waitlisted","userID":"dddddddd-dddd-4ddd-8ddd-ddddddddddd4"}],"start":"423456.22222222225","title":"지속성 행사","waitlist":[{"offerExpiresAt":"509856.4444444445","participantID":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2","requestedAt":"323456.1111111111","status":"offered"},{"participantID":"cccccccc-cccc-4ccc-8ccc-ccccccccccc3","requestedAt":"323456.1111111111","status":"approved"},{"participantID":"dddddddd-dddd-4ddd-8ddd-ddddddddddd4","requestedAt":"323456.1111111111","status":"requested"}]}],"groups":[{"id":"ffffffff-ffff-4fff-8fff-fffffffffff1","members":[{"role":"member","userID":"dddddddd-dddd-4ddd-8ddd-ddddddddddd4"},{"role":"organizer","userID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"},{"role":"member","userID":"cccccccc-cccc-4ccc-8ccc-ccccccccccc3"},{"role":"organizer","userID":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"}],"name":"지속성 그룹"}],"participantBusyIntervals":[{"intervals":[{"end":"227056.987654321","start":"223456.123456789"}],"participantID":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2"}],"schedules":[{"end":"127057.123456789","id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1","ownerID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","start":"123456.7891234568","title":"정밀 일정"}],"schemaVersion":2,"sessions":[{"attendancePolicy":"allOrganizers","availabilityOverrides":[{"cellStart":"522000.0","status":"available"},{"cellStart":"523800.0","status":"unavailable"}],"avoidancePresets":["dinner","lunch"],"capacity":4,"creatorID":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","durationMinutes":90,"groupID":"ffffffff-ffff-4fff-8fff-fffffffffff1","id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee4","latestCandidateEnd":"550800.0","preset":"custom","rangeOverrides":[{"day":"486000.0","ranges":[{"end":"550800.0","id":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5","start":"522000.0"}]}],"rescheduleOf":"eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2","searchStartDay":"486000.0","status":"coordinating","targetParticipantIDs":["aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2","cccccccc-cccc-4ccc-8ccc-ccccccccccc3","dddddddd-dddd-4ddd-8ddd-ddddddddddd4"],"timeOrdering":"later","title":"최종 V2 일정 조율"}],"users":[{"displayName":"민서","emailAddress":"민서@example.invalid","id":"aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1","isVerified":true},{"displayName":"도윤","emailAddress":"도윤@example.invalid","id":"bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2","isVerified":true},{"displayName":"서연","emailAddress":"서연@example.invalid","id":"cccccccc-cccc-4ccc-8ccc-ccccccccccc3","isVerified":true},{"displayName":"지우","emailAddress":"지우@example.invalid","id":"dddddddd-dddd-4ddd-8ddd-ddddddddddd4","isVerified":true}]}

      """
    )
    XCTAssertEqual(codec.decode(first), .loaded(snapshot))
  }

  func testV2RoundTripPreservesEveryDurableDateBitPatternAndOrdering()
    throws
  {
    let snapshot = try lifecycleSnapshot()
    let codec = AppSnapshotV2Codec()

    let data = try codec.encode(snapshot)
    let decoded = try loadedSnapshot(from: codec.decode(data))

    XCTAssertEqual(decoded, snapshot)
    let originalSchedule = try XCTUnwrap(snapshot.schedules.first)
    let decodedSchedule = try XCTUnwrap(decoded.schedules.first)
    assertSameBits(originalSchedule.start, decodedSchedule.start)
    assertSameBits(originalSchedule.end, decodedSchedule.end)

    let originalEvent = try XCTUnwrap(snapshot.events.first)
    let decodedEvent = try XCTUnwrap(decoded.events.first)
    XCTAssertEqual(decodedEvent.location, "회의실 3")
    XCTAssertEqual(decodedEvent.capacity, 2)
    assertSameBits(originalEvent.start, decodedEvent.start)
    assertSameBits(originalEvent.end, decodedEvent.end)
    XCTAssertEqual(
      decodedEvent.waitlist.map(\.participantID),
      originalEvent.waitlist.map(\.participantID)
    )
    for (original, roundTripped) in zip(
      originalEvent.waitlist,
      decodedEvent.waitlist
    ) {
      assertSameBits(original.requestedAt, roundTripped.requestedAt)
      if case .offered(let originalExpiration) = original.status,
        case .offered(let decodedExpiration) = roundTripped.status
      {
        assertSameBits(originalExpiration, decodedExpiration)
      }
    }
    let originalBusy = try XCTUnwrap(
      snapshot.participantBusyIntervals.first?.intervals.first
    )
    let decodedBusy = try XCTUnwrap(
      decoded.participantBusyIntervals.first?.intervals.first
    )
    assertSameBits(originalBusy.start, decodedBusy.start)
    assertSameBits(originalBusy.end, decodedBusy.end)

    let payload = String(decoding: data, as: UTF8.self)
    XCTAssertFalse(payload.contains("requiredParticipantIDs"))
    XCTAssertFalse(payload.contains("minimumParticipants"))
    XCTAssertFalse(payload.localizedCaseInsensitiveContains("calendar"))
  }

  func testV2UnlimitedEventOmitsNilLocationAndCapacityCanonically()
    throws
  {
    let base = try minimalSnapshot()
    let group = try XCTUnwrap(base.catalog.groups.first)
    let event = try Event(
      id: uuid("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee3"),
      groupID: group.id,
      creatorID: base.catalog.currentUser.id,
      title: "정원과 장소가 없는 활동",
      location: nil,
      start: Date(timeIntervalSinceReferenceDate: 600_000),
      end: Date(timeIntervalSinceReferenceDate: 603_600),
      capacity: nil,
      participants: [
        EventParticipant(
          userID: base.catalog.currentUser.id,
          status: .attending
        )
      ]
    )
    let snapshot = try AppDomainSnapshot(
      catalog: base.catalog,
      schedules: base.schedules,
      participantBusyIntervals: base.participantBusyIntervals,
      events: [event]
    )
    let codec = AppSnapshotV2Codec()

    let first = try codec.encode(snapshot)
    let second = try codec.encode(snapshot)
    let root = try XCTUnwrap(
      JSONSerialization.jsonObject(with: first) as? [String: Any]
    )
    let events = try XCTUnwrap(root["events"] as? [[String: Any]])
    let encodedEvent = try XCTUnwrap(events.first)

    XCTAssertEqual(first, second)
    XCTAssertNil(encodedEvent["location"])
    XCTAssertNil(encodedEvent["capacity"])
    XCTAssertEqual(codec.decode(first), .loaded(snapshot))
  }

  func testStrictVersionUUIDAndDateWireScalarsRejectNonCanonicalForms()
    throws
  {
    let codec = AppSnapshotV2Codec()
    let canonical = String(
      decoding: try codec.encode(try lifecycleSnapshot()),
      as: UTF8.self
    )

    for replacement in ["2.0", "2e0", "0", "-1", "\"2\""] {
      let payload = canonical.replacingOccurrences(
        of: "\"schemaVersion\":2",
        with: "\"schemaVersion\":\(replacement)"
      )
      XCTAssertEqual(
        codec.decode(Data(payload.utf8)),
        .corrupt(.invalidVersionHeader)
      )
    }

    let legacy = canonical.replacingOccurrences(
      of: "\"schemaVersion\":2",
      with: "\"schemaVersion\":1"
    )
    XCTAssertEqual(
      codec.decode(Data(legacy.utf8)),
      .unsupportedVersion(1, .olderThanSupported)
    )

    let future = canonical.replacingOccurrences(
      of: "\"schemaVersion\":2",
      with: "\"schemaVersion\":3"
    )
    XCTAssertEqual(
      codec.decode(Data(future.utf8)),
      .unsupportedVersion(3, .newerThanSupported)
    )

    let lowercaseID = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1"
    let uppercaseUUID = canonical.replacingOccurrences(
      of: lowercaseID,
      with: lowercaseID.uppercased()
    )
    XCTAssertEqual(
      codec.decode(Data(uppercaseUUID.utf8)),
      .corrupt(.malformedRecord)
    )

    let canonicalDate = String(123_456.789_123_456_79)
    let noncanonicalDate = canonical.replacingOccurrences(
      of: "\"start\":\"\(canonicalDate)\"",
      with: "\"start\":\"+\(canonicalDate)\"",
      options: [],
      range: canonical.range(of: "\"start\":\"\(canonicalDate)\"")
    )
    XCTAssertEqual(
      codec.decode(Data(noncanonicalDate.utf8)),
      .corrupt(.malformedRecord)
    )
  }

  func testChangedWaitlistOrderIsDomainInvalid() throws {
    let codec = AppSnapshotV2Codec()
    let data = try codec.encode(try lifecycleSnapshot())
    var root = try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    var events = try XCTUnwrap(root["events"] as? [[String: Any]])
    var event = try XCTUnwrap(events.first)
    var waitlist = try XCTUnwrap(event["waitlist"] as? [[String: Any]])
    waitlist.swapAt(0, 1)
    event["waitlist"] = waitlist
    events[0] = event
    root["events"] = events
    let outOfOrder = try JSONSerialization.data(
      withJSONObject: root,
      options: [.sortedKeys]
    )

    XCTAssertEqual(
      codec.decode(outOfOrder),
      .corrupt(.domainInvalid)
    )
  }

  func testV2GroupRoleWireFailuresAreClassified() throws {
    let codec = AppSnapshotV2Codec()
    let data = try codec.encode(try lifecycleSnapshot())
    let canonical = String(decoding: data, as: UTF8.self)

    let unknownRole = canonical.replacingOccurrences(
      of: "\"role\":\"organizer\"",
      with: "\"role\":\"owner\"",
      options: [],
      range: canonical.range(of: "\"role\":\"organizer\"")
    )
    XCTAssertEqual(
      codec.decode(Data(unknownRole.utf8)),
      .corrupt(.malformedRecord)
    )

    let noOrganizer = canonical.replacingOccurrences(
      of: "\"role\":\"organizer\"",
      with: "\"role\":\"member\""
    )
    XCTAssertEqual(
      codec.decode(Data(noOrganizer.utf8)),
      .corrupt(.domainInvalid)
    )
  }

  func testCancelledEventAndRemovedParticipationStatusesAreClassified()
    throws
  {
    let codec = AppSnapshotV2Codec()
    let canonical = String(
      decoding: try codec.encode(try lifecycleSnapshot()),
      as: UTF8.self
    )
    let cancelledWithQueue = canonical.replacingOccurrences(
      of: "\"lifecycle\":\"active\"",
      with: "\"lifecycle\":\"cancelled\""
    )
    XCTAssertEqual(
      codec.decode(Data(cancelledWithQueue.utf8)),
      .corrupt(.domainInvalid)
    )

    for removedStatus in ["pending", "maybe", "declined", "unknown"] {
      let invalidAttendance = canonical.replacingOccurrences(
        of: "\"status\":\"attending\"",
        with: "\"status\":\"\(removedStatus)\""
      )
      XCTAssertEqual(
        codec.decode(Data(invalidAttendance.utf8)),
        .corrupt(.malformedRecord),
        "\(removedStatus) must not decode as a participation status"
      )
    }
  }

  func testIncompleteOfferIsClassified() throws {
    let codec = AppSnapshotV2Codec()
    let data = try codec.encode(try lifecycleSnapshot())
    var root = try XCTUnwrap(
      JSONSerialization.jsonObject(with: data) as? [String: Any]
    )
    var events = try XCTUnwrap(root["events"] as? [[String: Any]])
    var event = try XCTUnwrap(events.first)
    var waitlist = try XCTUnwrap(event["waitlist"] as? [[String: Any]])
    waitlist[0].removeValue(forKey: "offerExpiresAt")
    event["waitlist"] = waitlist
    events[0] = event
    root["events"] = events
    let incompleteOffer = try JSONSerialization.data(
      withJSONObject: root,
      options: [.sortedKeys]
    )
    XCTAssertEqual(
      codec.decode(incompleteOffer),
      .corrupt(.malformedRecord)
    )
  }

  func testAtomicPersistenceDistinguishesMissingCorruptUnsupportedAndRead()
    throws
  {
    let snapshot = try minimalSnapshot()
    let codec = AppSnapshotV2Codec()
    let target = URL(fileURLWithPath: "/virtual/app.json")
    let fileSystem = PersistenceFileSystemSpy()
    let persistence = AtomicAppSnapshotPersistence(
      fileURL: target,
      fileSystem: fileSystem,
      temporaryName: { "candidate.tmp" }
    )

    fileSystem.readError = NSError(
      domain: NSPOSIXErrorDomain,
      code: Int(ENOENT)
    )
    XCTAssertEqual(persistence.load(), .missing)

    fileSystem.readError = NSError(
      domain: NSPOSIXErrorDomain,
      code: Int(EACCES)
    )
    XCTAssertEqual(persistence.load(), .readFailure(.permissionDenied))

    fileSystem.readError = TestFailure.injected
    XCTAssertEqual(persistence.load(), .readFailure(.io))

    fileSystem.readError = nil
    fileSystem.files[target] = Data("{\"schemaVersion\":1}".utf8)
    XCTAssertEqual(
      persistence.load(),
      .unsupportedVersion(1, .olderThanSupported)
    )

    fileSystem.files[target] = Data("{\"schemaVersion\":3}".utf8)
    XCTAssertEqual(
      persistence.load(),
      .unsupportedVersion(3, .newerThanSupported)
    )

    fileSystem.files[target] = Data("not-json".utf8)
    XCTAssertEqual(
      persistence.load(),
      .corrupt(.invalidVersionHeader)
    )

    fileSystem.files[target] = try codec.encode(snapshot)
    XCTAssertEqual(persistence.load(), .loaded(snapshot))
  }

  func testOversizedSnapshotBecomesTypedCorruptionWithoutReading() throws {
    let snapshot = try minimalSnapshot()
    let codec = AppSnapshotV2Codec()
    let target = URL(fileURLWithPath: "/virtual/app.json")
    let fileSystem = PersistenceFileSystemSpy(
      files: [target: try codec.encode(snapshot)]
    )
    let persistence = AtomicAppSnapshotPersistence(
      fileURL: target,
      fileSystem: fileSystem,
      temporaryName: { "candidate.tmp" }
    )

    fileSystem.fileSizeOverrides[target] =
      AtomicAppSnapshotPersistence.maximumSnapshotByteCount + 1
    XCTAssertEqual(persistence.load(), .corrupt(.oversizedSnapshot))
    XCTAssertEqual(fileSystem.readCallCount, 0)

    fileSystem.fileSizeOverrides[target] =
      AtomicAppSnapshotPersistence.maximumSnapshotByteCount
    XCTAssertEqual(persistence.load(), .loaded(snapshot))
    XCTAssertEqual(fileSystem.readCallCount, 1)
  }

  func testFoundationFileSystemReportsOversizedFileAsCorrupt() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "moyeoba-oversize-\(UUID().uuidString.lowercased())",
        isDirectory: true
      )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: directory) }
    let target = directory.appendingPathComponent("snapshot.json")
    let oversizedData = Data(
      count: AtomicAppSnapshotPersistence.maximumSnapshotByteCount + 1
    )
    try oversizedData.write(to: target)

    XCTAssertEqual(
      AtomicAppSnapshotPersistence(fileURL: target).load(),
      .corrupt(.oversizedSnapshot)
    )
    XCTAssertEqual(try Data(contentsOf: target), oversizedData)
  }

  func testEncodeWriteAndReplaceFailuresPreserveAuthoritativeFile()
    throws
  {
    let oldSnapshot = try minimalSnapshot()
    let newSnapshot = try lifecycleSnapshot()
    let codec = AppSnapshotV2Codec()
    let oldData = try codec.encode(oldSnapshot)
    let target = URL(fileURLWithPath: "/virtual/app.json")

    let encodeFileSystem = PersistenceFileSystemSpy(files: [target: oldData])
    let encodePersistence = AtomicAppSnapshotPersistence(
      fileURL: target,
      codec: FailingSnapshotCodec(),
      fileSystem: encodeFileSystem,
      temporaryName: { "encode.tmp" }
    )
    XCTAssertThrowsError(try encodePersistence.replace(with: newSnapshot)) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .encoding)
    }
    XCTAssertEqual(encodeFileSystem.files[target], oldData)
    XCTAssertEqual(encodeFileSystem.writeCallCount, 0)

    let writeFileSystem = PersistenceFileSystemSpy(files: [target: oldData])
    writeFileSystem.writeError = TestFailure.injected
    let writePersistence = AtomicAppSnapshotPersistence(
      fileURL: target,
      fileSystem: writeFileSystem,
      temporaryName: { "write.tmp" }
    )
    XCTAssertThrowsError(try writePersistence.replace(with: newSnapshot)) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .temporaryWrite)
    }
    XCTAssertEqual(writeFileSystem.files[target], oldData)

    let replaceFileSystem = PersistenceFileSystemSpy(files: [target: oldData])
    replaceFileSystem.replaceError = TestFailure.injected
    let replacePersistence = AtomicAppSnapshotPersistence(
      fileURL: target,
      fileSystem: replaceFileSystem,
      temporaryName: { "replace.tmp" }
    )
    XCTAssertThrowsError(try replacePersistence.replace(with: newSnapshot)) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .atomicReplace)
    }
    XCTAssertEqual(replaceFileSystem.files[target], oldData)
    XCTAssertNil(
      replaceFileSystem.files[
        target.deletingLastPathComponent()
          .appendingPathComponent("replace.tmp")
      ]
    )
  }

  @MainActor
  func testOversizedCommitPreservesFileRootAndRevision() throws {
    let oldSnapshot = try minimalSnapshot()
    let newSnapshot = try lifecycleSnapshot()
    let target = URL(fileURLWithPath: "/virtual/app.json")
    let oldData = try AppSnapshotV2Codec().encode(oldSnapshot)
    let fileSystem = PersistenceFileSystemSpy(files: [target: oldData])
    let persistence = AtomicAppSnapshotPersistence(
      fileURL: target, codec: OversizedSnapshotCodec(), fileSystem: fileSystem
    )
    let store = LocalAppStore(snapshot: oldSnapshot, persistence: persistence)
    XCTAssertThrowsError(try store.transaction { $0.snapshot = newSnapshot }) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .oversizedSnapshot)
    }
    XCTAssertEqual(store.committedSnapshot, oldSnapshot)
    XCTAssertEqual(store.revision, 0)
    XCTAssertEqual(fileSystem.files[target], oldData)
    XCTAssertEqual(fileSystem.writeCallCount, 0)
    XCTAssertEqual(persistence.load(), .loaded(oldSnapshot))
  }

  func testTemporaryNameCannotAliasOrEscapeAuthoritativeTarget() throws {
    let snapshot = try minimalSnapshot()
    let codec = AppSnapshotV2Codec()
    let target = URL(fileURLWithPath: "/virtual/app.json")
    let oldData = try codec.encode(snapshot)

    for invalidName in ["app.json", "../app.json", "nested/file.tmp"] {
      let fileSystem = PersistenceFileSystemSpy(files: [target: oldData])
      let persistence = AtomicAppSnapshotPersistence(
        fileURL: target,
        fileSystem: fileSystem,
        temporaryName: { invalidName }
      )
      XCTAssertThrowsError(try persistence.replace(with: snapshot)) {
        XCTAssertEqual($0 as? AppSnapshotCommitError, .temporaryWrite)
      }
      XCTAssertEqual(fileSystem.files[target], oldData)
      XCTAssertEqual(fileSystem.writeCallCount, 0)
      XCTAssertTrue(fileSystem.removedURLs.isEmpty)
    }
  }

  func testFoundationFileSystemReplaceReopensOnlyAuthoritativeTarget()
    throws
  {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "moyeoba-persistence-\(UUID().uuidString.lowercased())",
        isDirectory: true
      )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: directory) }
    let target = directory.appendingPathComponent("snapshot.json")
    let persistence = AtomicAppSnapshotPersistence(fileURL: target)
    let first = try minimalSnapshot()
    let second = try lifecycleSnapshot()

    XCTAssertEqual(persistence.load(), .missing)
    try persistence.replace(with: first)
    XCTAssertEqual(
      AtomicAppSnapshotPersistence(fileURL: target).load(),
      .loaded(first)
    )

    let orphan = directory.appendingPathComponent("orphan.tmp")
    try Data("partial".utf8).write(to: orphan)
    try persistence.replace(with: second)

    XCTAssertEqual(
      AtomicAppSnapshotPersistence(fileURL: target).load(),
      .loaded(second)
    )
    XCTAssertEqual(try Data(contentsOf: orphan), Data("partial".utf8))
  }

  func testTemporaryWriteAppliesFileProtectionWhenSupported() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "moyeoba-protection-\(UUID().uuidString.lowercased())",
        isDirectory: true
      )
    defer { try? FileManager.default.removeItem(at: directory) }
    let target = directory.appendingPathComponent("snapshot.json")
    let persistence = AtomicAppSnapshotPersistence(fileURL: target)

    try persistence.replace(with: try minimalSnapshot())

    let attributes = try FileManager.default.attributesOfItem(
      atPath: target.path
    )
    // Simulator는 Data Protection을 강제하지 않으므로 attribute가 있을
    // 때만 class를 단언하고, locked-state 동작은 실기기 수동 gate로 확인한다.
    if let protection = attributes[.protectionKey] as? FileProtectionType {
      XCTAssertEqual(protection, .completeUntilFirstUserAuthentication)
    }
  }

  func testBootMaintenanceRemovesOnlyOrphanedSnapshotTemporaries() throws {
    let directory = FileManager.default.temporaryDirectory
      .appendingPathComponent(
        "moyeoba-maintenance-\(UUID().uuidString.lowercased())",
        isDirectory: true
      )
    try FileManager.default.createDirectory(
      at: directory,
      withIntermediateDirectories: true
    )
    defer { try? FileManager.default.removeItem(at: directory) }
    let target = directory.appendingPathComponent("snapshot.json")
    let persistence = AtomicAppSnapshotPersistence(fileURL: target)
    let snapshot = try minimalSnapshot()
    try persistence.replace(with: snapshot)

    let orphanedTemporary = directory.appendingPathComponent(
      ".moyeoba-snapshot-orphan.tmp"
    )
    try Data("partial".utf8).write(to: orphanedTemporary)
    let unrelatedFile = directory.appendingPathComponent("orphan.tmp")
    try Data("keep".utf8).write(to: unrelatedFile)

    persistence.removeOrphanedTemporaryFiles()

    XCTAssertFalse(
      FileManager.default.fileExists(atPath: orphanedTemporary.path)
    )
    XCTAssertEqual(try Data(contentsOf: unrelatedFile), Data("keep".utf8))
    XCTAssertEqual(persistence.load(), .loaded(snapshot))
  }

  @MainActor
  func testSharedStorePreservesOtherRepositoryStateAcrossTransactions()
    async throws
  {
    let initial = try snapshot(for: DemoScenarios.standard)
    let persistence = RecordingSnapshotPersistence(outcome: .loaded(initial))
    let scheduleID = uuid("99999999-9999-4999-8999-999999999991")
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      scheduleUUIDGenerator: .deterministic([scheduleID])
    )
    let schedules = PersistentScheduleRepository(store: store)
    let events = PersistentEventRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let eventBefore = try XCTUnwrap(initial.events.first)

    _ = try await schedules.create(
      ScheduleBlockInput(
        title: "추가 일정",
        start: Date(timeIntervalSinceReferenceDate: 800_000.125),
        end: Date(timeIntervalSinceReferenceDate: 803_600.375)
      ),
      actingUserID: initial.catalog.currentUser.id
    )
    XCTAssertEqual(store.committedSnapshot.events, initial.events)

    _ = try await events.updateDetails(
      for: eventBefore.id,
      with: EventDetailsUpdateInput(
        title: "수정된 행사",
        location: eventBefore.location,
        capacity: eventBefore.capacity
      ),
      actingUserID: initial.catalog.currentUser.id
    )

    XCTAssertEqual(store.committedSnapshot.schedules.count, 2)
    XCTAssertEqual(
      store.committedSnapshot.events.first?.title,
      "수정된 행사"
    )
    XCTAssertEqual(persistence.replacedSnapshots.count, 2)
    XCTAssertEqual(store.revision, 2)
  }

  @MainActor
  func testScheduleBatchCommitsOneRootAndFailedWriteRollsBackAllOccurrences() async throws {
    let initial = try snapshot(for: DemoScenarios.standard)
    let persistence = RecordingSnapshotPersistence(outcome: .loaded(initial))
    let ids = [
      uuid("99999999-9999-4999-8999-999999999981"),
      uuid("99999999-9999-4999-8999-999999999982"),
    ]
    let store = LocalAppStore(
      snapshot: initial, persistence: persistence, scheduleUUIDGenerator: .deterministic(ids)
    )
    let repository = PersistentScheduleRepository(store: store)
    let draft = ScheduleFormDraft(
      title: "정기 수업", start: MoyeobaTime.testReferenceDate,
      end: MoyeobaTime.testReferenceDate.addingTimeInterval(3600),
      repeatUntil: CalendarPage.adding(.day, value: 7, to: MoyeobaTime.testReferenceDate),
      weekdays: [2]
    )
    let inputs = try draft.repeatedInputs()
    persistence.replaceError = AppSnapshotCommitError.atomicReplace
    await XCTAssertThrowsErrorAsync(
      try await repository.createBatch(inputs, actingUserID: initial.catalog.currentUser.id)
    ) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .atomicReplace)
    }
    XCTAssertEqual(store.committedSnapshot, initial)
    XCTAssertEqual(store.revision, 0)
    persistence.replaceError = nil
    let created = try await repository.createBatch(
      inputs, actingUserID: initial.catalog.currentUser.id)
    XCTAssertEqual(created.map(\.id), ids)
    XCTAssertEqual(store.revision, 1)
    XCTAssertEqual(persistence.replacedSnapshots.count, 2)  // One failed attempt, one successful full-root write.
    XCTAssertEqual(store.committedSnapshot.events, initial.events)
    XCTAssertEqual(store.committedSnapshot.schedulingSessions, initial.schedulingSessions)
    XCTAssertEqual(store.committedSnapshot.schedules.count, initial.schedules.count + 2)
    let codec = AppSnapshotV2Codec()
    let encoded = try codec.encode(store.committedSnapshot)
    XCTAssertEqual(codec.decode(encoded), .loaded(store.committedSnapshot))
  }

  @MainActor
  func testPersistentJoinAndLeaveEachCommitExactlyOneRootTransaction()
    async throws
  {
    let initial = try snapshot(for: DemoScenarios.standard)
    let persistence = RecordingSnapshotPersistence(outcome: .loaded(initial))
    let store = LocalAppStore(snapshot: initial, persistence: persistence)
    let repository = PersistentEventRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )
    let event = try XCTUnwrap(initial.events.first)
    let currentUserID = initial.catalog.currentUser.id

    let left = try await repository.leave(
      eventID: event.id,
      actingUserID: currentUserID
    )
    XCTAssertNil(left.participant(withID: currentUserID))
    XCTAssertEqual(store.revision, 1)
    XCTAssertEqual(persistence.replacedSnapshots.count, 1)

    let joined = try await repository.join(
      eventID: event.id,
      actingUserID: currentUserID
    )
    XCTAssertEqual(joined.event.participant(withID: currentUserID)?.status, .attending)
    XCTAssertEqual(store.revision, 2)
    XCTAssertEqual(persistence.replacedSnapshots.count, 2)

    await XCTAssertThrowsErrorAsync(
      try await repository.leave(
        eventID: event.id,
        actingUserID: initial.catalog.users[1].id
      )
    ) {
      XCTAssertEqual($0 as? EventRepositoryError, .permissionDenied)
    }
    XCTAssertEqual(store.revision, 2)
    XCTAssertEqual(persistence.replacedSnapshots.count, 2)
  }

  @MainActor
  func testFailedCommitRollsBackMemoryRevisionAndDeterministicID()
    async throws
  {
    let initial = try snapshot(for: DemoScenarios.empty)
    let generatedID = uuid("99999999-9999-4999-8999-999999999992")
    let persistence = RecordingSnapshotPersistence(outcome: .loaded(initial))
    persistence.replaceError = AppSnapshotCommitError.atomicReplace
    let store = LocalAppStore(
      snapshot: initial,
      persistence: persistence,
      scheduleUUIDGenerator: .deterministic([generatedID])
    )
    let schedules = PersistentScheduleRepository(store: store)
    let input = ScheduleBlockInput(
      title: "원자적 일정",
      start: Date(timeIntervalSinceReferenceDate: 700_000.125),
      end: Date(timeIntervalSinceReferenceDate: 703_600.375)
    )

    await XCTAssertThrowsErrorAsync(
      try await schedules.create(
        input,
        actingUserID: initial.catalog.currentUser.id
      )
    ) {
      XCTAssertEqual($0 as? AppSnapshotCommitError, .atomicReplace)
    }
    XCTAssertEqual(store.committedSnapshot, initial)
    XCTAssertEqual(store.revision, 0)

    persistence.replaceError = nil
    let created = try await schedules.create(
      input,
      actingUserID: initial.catalog.currentUser.id
    )
    XCTAssertEqual(created.id, generatedID)
    XCTAssertEqual(store.revision, 1)
  }

  @MainActor
  func testEventSnapshotCatchUpPersistsOnceAndNoOpDoesNotRewrite()
    async throws
  {
    let initial = try snapshot(for: DemoScenarios.currentUserOfferExpired)
    let persistence = RecordingSnapshotPersistence(outcome: .loaded(initial))
    let store = LocalAppStore(snapshot: initial, persistence: persistence)
    let events = PersistentEventRepository(
      store: store,
      clock: .fixed(MoyeobaTime.testReferenceDate)
    )

    let first = try await events.snapshot()
    XCTAssertEqual(persistence.replacedSnapshots.count, 1)
    XCTAssertEqual(store.revision, 1)
    XCTAssertEqual(first.events.first?.waitlist.count, 1)
    guard case .offered = first.events.first?.waitlist.first?.status else {
      return XCTFail("The next approved entry must receive the released seat")
    }

    let second = try await events.snapshot()
    XCTAssertEqual(second, first)
    XCTAssertEqual(persistence.replacedSnapshots.count, 1)
    XCTAssertEqual(store.revision, 1)
  }

  func testRootRejectsMismatchedCurrentUserDuplicateRepresentation()
    throws
  {
    let canonical = try user(
      id: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
      name: "민서"
    )
    let mismatched = try UserProfile(
      id: canonical.id,
      displayName: "다른 이름",
      emailAddress: canonical.emailAddress,
      isVerified: true
    )
    let group = try Group(
      id: uuid("cccccccc-cccc-4ccc-8ccc-ccccccccccc1"),
      name: "그룹",
      members: [GroupMember(userID: canonical.id, role: .organizer)]
    )
    let catalog = try DemoCatalog(
      currentUser: mismatched,
      users: [canonical],
      groups: [group]
    )

    XCTAssertThrowsError(
      try AppDomainSnapshot(
        catalog: catalog,
        schedules: [],
        participantBusyIntervals: [],
        events: []
      )
    ) {
      XCTAssertEqual(
        $0 as? AppDomainSnapshotValidationError,
        .currentUserRecordMismatch
      )
    }
  }

  private func minimalSnapshot() throws -> AppDomainSnapshot {
    let currentUser = try user(
      id: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
      name: "민서"
    )
    let group = try Group(
      id: uuid("cccccccc-cccc-4ccc-8ccc-ccccccccccc1"),
      name: "그룹",
      members: [
        GroupMember(userID: currentUser.id, role: .organizer)
      ]
    )
    let catalog = try DemoCatalog(
      currentUser: currentUser,
      users: [currentUser],
      groups: [group]
    )
    return try AppDomainSnapshot(
      catalog: catalog,
      schedules: [],
      participantBusyIntervals: [],
      events: []
    )
  }

  private func lifecycleSnapshot() throws -> AppDomainSnapshot {
    let currentUser = try user(
      id: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1",
      name: "민서"
    )
    let offeredUser = try user(
      id: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2",
      name: "도윤"
    )
    let approvedUser = try user(
      id: "cccccccc-cccc-4ccc-8ccc-ccccccccccc3",
      name: "서연"
    )
    let requestedUser = try user(
      id: "dddddddd-dddd-4ddd-8ddd-ddddddddddd4",
      name: "지우"
    )
    let users = [requestedUser, currentUser, approvedUser, offeredUser]
    let group = try Group(
      id: uuid("ffffffff-ffff-4fff-8fff-fffffffffff1"),
      name: "지속성 그룹",
      members: [
        GroupMember(userID: requestedUser.id, role: .member),
        GroupMember(userID: currentUser.id, role: .organizer),
        GroupMember(userID: approvedUser.id, role: .member),
        GroupMember(userID: offeredUser.id, role: .organizer),
      ]
    )
    let catalog = try DemoCatalog(
      currentUser: currentUser,
      users: users,
      groups: [group]
    )
    let schedule = try ScheduleBlock(
      id: uuid("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1"),
      ownerID: currentUser.id,
      title: "정밀 일정",
      start: Date(timeIntervalSinceReferenceDate: 123_456.789_123_456_79),
      end: Date(timeIntervalSinceReferenceDate: 127_057.123_456_789_01)
    )
    let busy = ParticipantBusyIntervals(
      participantID: offeredUser.id,
      intervals: [
        try BusyInterval(
          start: Date(timeIntervalSinceReferenceDate: 223_456.123_456_789_01),
          end: Date(timeIntervalSinceReferenceDate: 227_056.987_654_321_01)
        )
      ]
    )
    let requestedAt = Date(
      timeIntervalSinceReferenceDate: 323_456.111_111_111_12
    )
    let event = try Event(
      id: uuid("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee2"),
      groupID: group.id,
      creatorID: currentUser.id,
      title: "지속성 행사",
      location: "회의실 3",
      start: Date(timeIntervalSinceReferenceDate: 423_456.222_222_222_25),
      end: Date(timeIntervalSinceReferenceDate: 427_056.333_333_333_31),
      capacity: 2,
      participants: [
        EventParticipant(userID: currentUser.id, status: .attending),
        EventParticipant(userID: offeredUser.id, status: .waitlisted),
        EventParticipant(userID: approvedUser.id, status: .waitlisted),
        EventParticipant(userID: requestedUser.id, status: .waitlisted),
      ],
      waitlist: [
        WaitlistEntry(
          participantID: offeredUser.id,
          requestedAt: requestedAt,
          status: .offered(
            expiresAt: Date(
              timeIntervalSinceReferenceDate: 509_856.444_444_444_5
            )
          )
        ),
        WaitlistEntry(
          participantID: approvedUser.id,
          requestedAt: requestedAt,
          status: .approved
        ),
        WaitlistEntry(
          participantID: requestedUser.id,
          requestedAt: requestedAt,
          status: .requested
        ),
      ]
    )
    return try AppDomainSnapshot(
      catalog: catalog,
      schedules: [schedule],
      participantBusyIntervals: [busy],
      events: [event]
    )
  }

  private func finalP03Snapshot() throws -> AppDomainSnapshot {
    let base = try lifecycleSnapshot()
    let group = try XCTUnwrap(base.catalog.groups.first)
    let calendar = MoyeobaTime.seoulCalendar()
    let searchStartDay = calendar.startOfDay(
      for: Date(timeIntervalSinceReferenceDate: 523_456)
    )
    let rangeStart = searchStartDay.addingTimeInterval(10 * 3_600)
    let rangeEnd = searchStartDay.addingTimeInterval(18 * 3_600)
    let session = try SchedulingSession(
      id: uuid("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee4"),
      groupID: group.id,
      creatorID: base.catalog.currentUser.id,
      title: "최종 V2 일정 조율",
      rescheduleOf: try XCTUnwrap(base.events.first?.id),
      durationMinutes: 90,
      attendancePolicy: .allOrganizers,
      targetParticipantIDs: group.memberIDs,
      schedulingScope: EventSchedulingScope(
        searchStartDay: searchStartDay,
        preset: .custom,
        latestCandidateEnd: rangeEnd,
        rangeOverrides: [
          EventCandidateDayOverride(
            day: searchStartDay,
            ranges: [
              EventCandidateRangeDraft(
                id: uuid("eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee5"),
                start: rangeStart,
                end: rangeEnd
              )
            ]
          )
        ],
        availabilityOverrides: [
          EventAvailabilityOverride(
            cellStart: rangeStart,
            status: .available
          ),
          EventAvailabilityOverride(
            cellStart: rangeStart.addingTimeInterval(1_800),
            status: .unavailable
          ),
        ]
      ),
      avoidancePresets: [.dinner, .lunch],
      timeOrdering: .later,
      capacity: 4
    )
    return try AppDomainSnapshot(
      catalog: base.catalog,
      schedules: base.schedules,
      participantBusyIntervals: base.participantBusyIntervals,
      events: base.events,
      schedulingSessions: [session]
    )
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

  private func user(id: String, name: String) throws -> UserProfile {
    try UserProfile(
      id: uuid(id),
      displayName: name,
      emailAddress: "\(name)@example.invalid",
      isVerified: true
    )
  }

  private func uuid(_ value: String) -> UUID {
    UUID(uuidString: value)!
  }

  private func loadedSnapshot(
    from outcome: AppSnapshotDecodingOutcome
  ) throws -> AppDomainSnapshot {
    guard case .loaded(let snapshot) = outcome else {
      throw TestFailure.unexpectedOutcome
    }
    return snapshot
  }

  private func assertSameBits(
    _ lhs: Date,
    _ rhs: Date,
    file: StaticString = #filePath,
    line: UInt = #line
  ) {
    XCTAssertEqual(
      lhs.timeIntervalSinceReferenceDate.bitPattern,
      rhs.timeIntervalSinceReferenceDate.bitPattern,
      file: file,
      line: line
    )
  }
}

private enum TestFailure: Error {
  case injected
  case unexpectedOutcome
}

private struct OversizedSnapshotCodec: AppSnapshotCoding {
  func encode(_ snapshot: AppDomainSnapshot) throws -> Data {
    Data(count: AtomicAppSnapshotPersistence.maximumSnapshotByteCount + 1)
  }
  func decode(_ data: Data) -> AppSnapshotDecodingOutcome {
    AppSnapshotV2Codec().decode(data)
  }
}

private struct FailingSnapshotCodec: AppSnapshotCoding {
  func encode(_ snapshot: AppDomainSnapshot) throws -> Data {
    throw TestFailure.injected
  }

  func decode(_ data: Data) -> AppSnapshotDecodingOutcome {
    .corrupt(.malformedRecord)
  }
}

private final class PersistenceFileSystemSpy: AppSnapshotFileSystem {
  var files: [URL: Data]
  var readError: (any Error)?
  var writeError: (any Error)?
  var replaceError: (any Error)?
  var fileSizeOverrides: [URL: Int] = [:]
  var writeCallCount = 0
  var readCallCount = 0
  var removedURLs: [URL] = []

  init(files: [URL: Data] = [:]) {
    self.files = files
  }

  func fileSize(at url: URL) throws -> Int {
    if let override = fileSizeOverrides[url] { return override }
    if let readError { throw readError }
    guard let data = files[url] else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))
    }
    return data.count
  }

  func read(from url: URL) throws -> Data {
    readCallCount += 1
    if let readError { throw readError }
    guard let data = files[url] else {
      throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT))
    }
    return data
  }

  func writeTemporary(_ data: Data, to url: URL) throws {
    writeCallCount += 1
    if let writeError { throw writeError }
    files[url] = data
  }

  func replaceAtomically(
    itemAt temporaryURL: URL,
    targetURL: URL
  ) throws {
    if let replaceError { throw replaceError }
    guard let data = files.removeValue(forKey: temporaryURL) else {
      throw TestFailure.injected
    }
    files[targetURL] = data
  }

  func removeIfPresent(at url: URL) {
    removedURLs.append(url)
    files.removeValue(forKey: url)
  }
}

private final class RecordingSnapshotPersistence: AppSnapshotPersistence {
  let outcome: AppSnapshotLoadOutcome
  var replaceError: (any Error)?
  var replacedSnapshots: [AppDomainSnapshot] = []

  init(outcome: AppSnapshotLoadOutcome) {
    self.outcome = outcome
  }

  func load() -> AppSnapshotLoadOutcome {
    outcome
  }

  func replace(with snapshot: AppDomainSnapshot) throws {
    replacedSnapshots.append(snapshot)
    if let replaceError { throw replaceError }
  }
}
