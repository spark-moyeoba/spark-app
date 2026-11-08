import CryptoKit
import Foundation
import Observation

enum DeviceStoreError: Error, Equatable {
  case unsupportedVersion(Int), corrupt, oversized, unavailable
}

// V4 migrates V3 without changing existing account or schedule IDs. It is a device-only document. Shared identities, groups, Events, provider
// credentials, recommendations and publication journals have no fields here.
private struct DeviceAccountStoreDTO: Codable {
  struct Schedule: Codable {
    let id: UUID; let title: String; let start: Double; let end: Double; var seriesID: UUID? = nil
  }
  struct Account: Codable { let id: UUID; var schedules: [Schedule]; var calendarSync: CalendarSyncDocument? = nil }
  struct Legacy: Codable { let state: String; let sourceV2Digest: String? }
  var version: Int
  let installationID: UUID
  let legacy: Legacy
  var accounts: [Account]
}

@MainActor
final class DeviceAccountStore {
  let fileURL: URL
  private let fileSystem: any AppSnapshotFileSystem
  private var document: DeviceAccountStoreDTO
  private(set) var revision: UInt64 = 0
  var installationID: UUID { document.installationID }

  init(fileURL: URL, legacyURL: URL?, accountID: UUID,
       fileSystem: any AppSnapshotFileSystem = FoundationAppSnapshotFileSystem(),
       installationID: UUID = UUID()) throws {
    self.fileURL = fileURL; self.fileSystem = fileSystem
    let data: Data?
    do {
      guard try fileSystem.fileSize(at: fileURL) <= AtomicAppSnapshotPersistence.maximumSnapshotByteCount else { throw DeviceStoreError.oversized }
      data = try fileSystem.read(from: fileURL)
    } catch let error as NSError where error.domain == NSPOSIXErrorDomain && error.code == Int(ENOENT) {
      data = nil
    } catch let error as NSError where error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
      data = nil
    }
    if let data {
      guard data.count <= AtomicAppSnapshotPersistence.maximumSnapshotByteCount else { throw DeviceStoreError.oversized }
      struct Header: Decodable { let version: Int }
      let header = try JSONDecoder().decode(Header.self, from: data)
      guard [3, 4].contains(header.version) else { throw DeviceStoreError.unsupportedVersion(header.version) }
      document = try JSONDecoder().decode(DeviceAccountStoreDTO.self, from: data)
      guard ["discarded", "absent"].contains(document.legacy.state),
        Set(document.accounts.map(\.id)).count == document.accounts.count else { throw DeviceStoreError.corrupt }
      if document.legacy.state == "discarded" {
        guard let digest = document.legacy.sourceV2Digest, digest.count == 64,
          digest.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw DeviceStoreError.corrupt }
      } else if document.legacy.sourceV2Digest != nil { throw DeviceStoreError.corrupt }
      for account in document.accounts {
        guard Set(account.schedules.map(\.id)).count == account.schedules.count else { throw DeviceStoreError.corrupt }
        _ = try account.schedules.map { try Self.domain($0, owner: account.id) }
        if let sync = account.calendarSync {
          guard Set(sync.links.map(\.scheduleID)).count == sync.links.count,
            sync.links.allSatisfy({ $0.baseline.valid && !$0.eventKey.isEmpty }),
            !sync.enabled || sync.calendarID?.isEmpty == false else { throw DeviceStoreError.corrupt }
        }
      }
      if header.version == 3 {
        var migrated = document; migrated.version = 4
        try persist(migrated); document = migrated
      }
    } else {
      let digest = try legacyURL.flatMap { try Self.digestIfPresent($0) }
      document = DeviceAccountStoreDTO(version: 4, installationID: installationID,
        legacy: .init(state: digest == nil ? "absent" : "discarded", sourceV2Digest: digest),
        accounts: [.init(id: accountID, schedules: [])])
      try persist(document)
    }
    if !document.accounts.contains(where: { $0.id == accountID }) {
      var candidate = document
      candidate.accounts.append(.init(id: accountID, schedules: []))
      try persist(candidate); document = candidate
    }
    // Disposition is already durable. An interrupted or failed cleanup can
    // never make V2 visible to an authenticated account again.
    if let legacyURL, document.legacy.state == "discarded",
      let digest = try? Self.digestIfPresent(legacyURL), digest == document.legacy.sourceV2Digest {
      fileSystem.removeIfPresent(at: legacyURL)
    }
  }

  func schedules(for accountID: UUID) throws -> [ScheduleBlock] {
    guard let account = document.accounts.first(where: { $0.id == accountID }) else { throw DeviceStoreError.corrupt }
    return try account.schedules.map { try Self.domain($0, owner: accountID) }
  }

  func replace(_ schedules: [ScheduleBlock], for accountID: UUID) throws {
    guard let index = document.accounts.firstIndex(where: { $0.id == accountID }),
      schedules.allSatisfy({ $0.ownerID == accountID }), Set(schedules.map(\.id)).count == schedules.count
    else { throw DeviceStoreError.corrupt }
    var candidate = document
    candidate.accounts[index].schedules = schedules.sorted { $0.id.uuidString < $1.id.uuidString }.map {
      .init(id: $0.id, title: $0.title, start: $0.start.timeIntervalSince1970, end: $0.end.timeIntervalSince1970, seriesID: $0.seriesID)
    }
    try persist(candidate)
    document = candidate; revision &+= 1
  }

  func calendarSync(for accountID: UUID) -> CalendarSyncDocument {
    document.accounts.first { $0.id == accountID }?.calendarSync ?? CalendarSyncDocument()
  }

  func saveCalendarSync(_ sync: CalendarSyncDocument, for accountID: UUID) throws {
    guard let index = document.accounts.firstIndex(where: { $0.id == accountID }) else { throw DeviceStoreError.corrupt }
    var candidate = document; candidate.accounts[index].calendarSync = sync
    try persist(candidate); document = candidate; revision &+= 1
  }

  private func persist(_ candidate: DeviceAccountStoreDTO) throws {
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    var canonical = candidate
    canonical.accounts.sort { $0.id.uuidString < $1.id.uuidString }
    let data = try encoder.encode(canonical)
    guard data.count <= AtomicAppSnapshotPersistence.maximumSnapshotByteCount else { throw DeviceStoreError.oversized }
    let temporaryURL = fileURL.deletingLastPathComponent().appendingPathComponent(".moyeoba-device-\(UUID().uuidString).tmp")
    defer { fileSystem.removeIfPresent(at: temporaryURL) }
    try fileSystem.writeTemporary(data, to: temporaryURL)
    try fileSystem.replaceAtomically(itemAt: temporaryURL, targetURL: fileURL)
  }

  func removeAccount(_ accountID: UUID) throws {
    guard document.accounts.contains(where: { $0.id == accountID }) else { return }
    var candidate = document
    candidate.accounts.removeAll { $0.id == accountID }
    try persist(candidate)
    document = candidate; revision &+= 1
  }

  private static func domain(_ dto: DeviceAccountStoreDTO.Schedule, owner: UUID) throws -> ScheduleBlock {
    try ScheduleBlock(id: dto.id, ownerID: owner, title: dto.title,
      start: Date(timeIntervalSince1970: dto.start), end: Date(timeIntervalSince1970: dto.end), seriesID: dto.seriesID)
  }

  private static func digestIfPresent(_ url: URL) throws -> String? {
    guard FileManager.default.fileExists(atPath: url.path) else { return nil }
    let fs = FoundationAppSnapshotFileSystem()
    guard try fs.fileSize(at: url) <= AtomicAppSnapshotPersistence.maximumSnapshotByteCount else { throw DeviceStoreError.oversized }
    let data = try fs.read(from: url)
    guard data.count <= AtomicAppSnapshotPersistence.maximumSnapshotByteCount else { throw DeviceStoreError.oversized }
    struct LegacyHeader: Decodable { let schemaVersion: Int }
    guard let header = try? JSONDecoder().decode(LegacyHeader.self, from: data) else { throw DeviceStoreError.corrupt }
    // Only the unreleased demo V2 has permission to be discarded. A different
    // valid version remains untouched, just like an unsupported V3 successor.
    guard header.schemaVersion == 2 else { throw DeviceStoreError.unsupportedVersion(header.schemaVersion) }
    return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
  }
}

enum ScheduleSyncState: Equatable {
  case checking, synced, pending, otherDevice, offline
  var message: String? {
    switch self {
    case .checking: "시간표 동기화 상태를 확인하고 있습니다."
    case .synced: nil
    case .pending: "기기에 저장되었습니다. 서버 동기화가 남아 있어 조율은 잠시 사용할 수 없습니다."
    case .otherDevice: "다른 기기에서 시간표를 작성 중입니다. 이 기기의 그룹·활동은 계속 사용할 수 있습니다."
    case .offline: "시간표를 변경하려면 서버 연결이 필요합니다. 저장된 시간표는 볼 수 있습니다."
    }
  }
}

@MainActor
@Observable
final class DeviceScheduleRepository: ScheduleBatchDeleting {
  let accountID: UUID
  private(set) var syncState: ScheduleSyncState = .checking
  private(set) var failure: String?
  private(set) var contentRevision: UInt64 = 0
  var calendarSync: CalendarSyncDocument { store.calendarSync(for: accountID) }
  @ObservationIgnored private let store: DeviceAccountStore
  @ObservationIgnored private let api: any LiveAPI
  @ObservationIgnored private var active = true
  @ObservationIgnored private var mutating = false
  @ObservationIgnored private var uuidGenerator: UUIDGenerator

  init(accountID: UUID, store: DeviceAccountStore, api: any LiveAPI, uuidGenerator: UUIDGenerator = .system()) {
    self.accountID = accountID; self.store = store; self.api = api; self.uuidGenerator = uuidGenerator
  }
  func deactivate() { active = false }
  func clearForAccountDeletion() throws {
    guard !mutating else { throw LiveError.rejected("MV014") }
    // The user explicitly starts deletion; clear local originals first so a
    // lost server response or app termination cannot leave those behind.
    try store.removeAccount(accountID)
    active = false
  }
  var canCoordinate: Bool { active && syncState == .synced && !mutating }

  func snapshot(includingBusyIntervalsFor participantIDs: Set<UUID> = []) async throws -> ScheduleSnapshot {
    guard active else { throw LiveError.authenticationRequired }
    guard participantIDs.isSubset(of: [accountID]) else { throw LiveError.rejected("42501") }
    let schedules = try store.schedules(for: accountID)
    return ScheduleSnapshot(currentUserID: accountID, currentUserSchedules: schedules,
      participantBusyIntervals: participantIDs.contains(accountID)
        ? [.init(participantID: accountID, intervals: schedules.map(\.busyInterval))] : [])
  }

  func synchronize(takeover: Bool = false) async {
    guard active, !mutating else { return }
    mutating = true; defer { mutating = false }
    do {
      let remote: SelfAvailabilityDTO = try await api.request("read_my_availability")
      guard active else { return }
      if let published = remote.availability, published.installation_id != store.installationID, !takeover {
        syncState = .otherDevice; failure = nil; return
      }
      let local = try Self.busy(store.schedules(for: accountID))
      if !takeover, let published = remote.availability, published.intervals == local {
        syncState = .synced; failure = nil; return
      }
      syncState = .pending
      try await publish(local, expected: remote.availability?.revision, takeover: takeover)
    } catch {
      guard active else { return }
      if syncState != .pending { syncState = .offline }
      failure = LiveError.message(for: error)
    }
  }

  @discardableResult
  func create(_ input: ScheduleBlockInput, actingUserID: UUID) async throws -> ScheduleBlock {
    try await createBatch([input], actingUserID: actingUserID)[0]
  }
  func createBatch(_ inputs: [ScheduleBlockInput], actingUserID: UUID) async throws -> [ScheduleBlock] {
    try await mutate(actingUserID: actingUserID) { repository in
      try repository.createBatchSynchronously(inputs, actingUserID: actingUserID)
    }
  }
  func update(id: UUID, input: ScheduleBlockInput, actingUserID: UUID) async throws -> ScheduleBlock {
    try await mutate(actingUserID: actingUserID) { try $0.updateSynchronously(id: id, input: input, actingUserID: actingUserID) }
  }
  func delete(id: UUID, actingUserID: UUID) async throws {
    try await mutate(actingUserID: actingUserID) { try $0.deleteSynchronously(id: id, actingUserID: actingUserID) }
  }

  func deleteBatch(ids: Set<UUID>, actingUserID: UUID) async throws {
    try await mutate(actingUserID: actingUserID) { try $0.deleteBatchSynchronously(ids: ids, actingUserID: actingUserID) }
  }

  func saveCalendarSync(_ value: CalendarSyncDocument) throws {
    guard active, !mutating else { throw LiveError.rejected("MV014") }
    try store.saveCalendarSync(value, for: accountID)
  }

  func applyCalendarChanges(_ changes: [CalendarScheduleChange], expected: [ScheduleBlock]) async throws {
    guard !changes.isEmpty else { return }
    try await mutate(actingUserID: accountID) { repository in
      guard try Set(repository.snapshotSynchronously().currentUserSchedules) == Set(expected) else { throw LiveError.rejected("MV014") }
      for change in changes {
        switch change {
        case .create(let id, let input): try repository.insertSynchronously(id: id, input: input, actingUserID: self.accountID)
        case .update(let id, let input): _ = try repository.updateSynchronously(id: id, input: input, actingUserID: self.accountID)
        case .delete(let id): try repository.deleteSynchronously(id: id, actingUserID: self.accountID)
        }
      }
    }
  }

  private func mutate<T>(actingUserID: UUID, _ operation: (InMemoryScheduleRepository) throws -> T) async throws -> T {
    guard active, actingUserID == accountID else { throw LiveError.authenticationRequired }
    guard !mutating else { throw LiveError.rejected("MV014") }
    mutating = true; defer { mutating = false }
    let remote: SelfAvailabilityDTO = try await api.request("read_my_availability")
    guard active else { throw LiveError.authenticationRequired }
    if let published = remote.availability, published.installation_id != store.installationID {
      syncState = .otherDevice; throw LiveError.rejected("MV015")
    }
    let candidate = try InMemoryScheduleRepository(currentUserID: accountID, schedules: store.schedules(for: accountID), uuidGenerator: uuidGenerator)
    let result = try operation(candidate)
    let state = candidate.persistentState()
    try store.replace(state.schedules, for: accountID)
    uuidGenerator = state.uuidGenerator
    contentRevision &+= 1
    syncState = .pending
    do { try await publish(Self.busy(state.schedules), expected: remote.availability?.revision, takeover: false) }
    catch {
      if active { failure = LiveError.message(for: error) }
      // Local commit succeeded. Keep new data and report pending separately.
    }
    return result
  }

  private func publish(_ intervals: [BusyDTO], expected: Int64?, takeover: Bool) async throws {
    let response: SelfAvailabilityDTO = try await api.request("publish_availability", [
      "installation_id": .uuid(store.installationID), "expected_revision": expected.map(APIValue.integer) ?? .null,
      "takeover": .bool(takeover), "intervals": .array(intervals.map(\.payload))])
    guard active else { return }
    guard let published = response.availability, published.installation_id == store.installationID,
      published.revision > 0, published.intervals == intervals else { throw LiveError.invalidResponse }
    syncState = .synced; failure = nil
  }

  static func busy(_ schedules: [ScheduleBlock]) -> [BusyDTO] {
    var result: [BusyDTO] = []
    for schedule in schedules.sorted(by: { $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start }) {
      // Busy is conservative at whole-second precision across JSON/Postgres.
      // Preserve the original precise dates only in the local Schedule document.
      let next = BusyDTO(start: floor(schedule.start.timeIntervalSince1970), end: ceil(schedule.end.timeIntervalSince1970))
      if let last = result.last, next.start <= last.end {
        result[result.count - 1] = .init(start: last.start, end: max(last.end, next.end))
      } else { result.append(next) }
    }
    return result
  }
}
