import CoreFoundation
import Darwin
import Foundation

// MARK: - Durable domain root

enum AppDomainSnapshotValidationError: Error, Equatable, Sendable {
  case currentUserRecordMismatch
  case duplicateScheduleID(UUID)
  case invalidScheduleOwner(scheduleID: UUID)
  case duplicateParticipantBusyIntervals(UUID)
  case currentUserBusyIntervalsMustBeDerived
  case busyParticipantNotFound(UUID)
  case duplicateEventID(UUID)
  case eventGroupNotFound(UUID)
  case eventCreatorNotFound(UUID)
  case eventParticipantNotFound(UUID)
  case eventParticipantNotInGroup(eventID: UUID, participantID: UUID)
}

struct AppDomainSnapshot: Hashable, Sendable {
  let catalog: DemoCatalog
  let schedules: [ScheduleBlock]
  let participantBusyIntervals: [ParticipantBusyIntervals]
  let events: [Event]

  init(
    catalog: DemoCatalog,
    schedules: [ScheduleBlock],
    participantBusyIntervals: [ParticipantBusyIntervals],
    events: [Event]
  ) throws {
    let users = catalog.users.sorted { Self.uuidOrder($0.id, $1.id) }
    let groups = catalog.groups.sorted { Self.uuidOrder($0.id, $1.id) }
    let canonicalCatalog = try DemoCatalog(
      currentUser: catalog.currentUser,
      users: users,
      groups: groups
    )
    guard
      users.first(where: { $0.id == catalog.currentUser.id })
        == catalog.currentUser
    else {
      throw AppDomainSnapshotValidationError.currentUserRecordMismatch
    }
    let userIDs = Set(users.map(\.id))
    let groupsByID = Dictionary(
      uniqueKeysWithValues: groups.map {
        ($0.id, $0)
      })

    var scheduleIDs: Set<UUID> = []
    for schedule in schedules {
      guard scheduleIDs.insert(schedule.id).inserted else {
        throw AppDomainSnapshotValidationError.duplicateScheduleID(
          schedule.id
        )
      }
      guard schedule.ownerID == catalog.currentUser.id else {
        throw AppDomainSnapshotValidationError.invalidScheduleOwner(
          scheduleID: schedule.id
        )
      }
    }

    var busyParticipantIDs: Set<UUID> = []
    for record in participantBusyIntervals {
      guard record.participantID != catalog.currentUser.id else {
        throw AppDomainSnapshotValidationError
          .currentUserBusyIntervalsMustBeDerived
      }
      guard userIDs.contains(record.participantID) else {
        throw AppDomainSnapshotValidationError.busyParticipantNotFound(
          record.participantID
        )
      }
      guard busyParticipantIDs.insert(record.participantID).inserted else {
        throw
          AppDomainSnapshotValidationError
          .duplicateParticipantBusyIntervals(record.participantID)
      }
    }

    var eventIDs: Set<UUID> = []
    for event in events {
      guard eventIDs.insert(event.id).inserted else {
        throw AppDomainSnapshotValidationError.duplicateEventID(event.id)
      }
      guard let group = groupsByID[event.groupID] else {
        throw AppDomainSnapshotValidationError.eventGroupNotFound(
          event.groupID
        )
      }
      guard userIDs.contains(event.creatorID) else {
        throw AppDomainSnapshotValidationError.eventCreatorNotFound(
          event.creatorID
        )
      }
      let groupMemberIDs = Set(group.memberIDs)
      for participant in event.participants {
        guard userIDs.contains(participant.userID) else {
          throw AppDomainSnapshotValidationError.eventParticipantNotFound(
            participant.userID
          )
        }
        guard groupMemberIDs.contains(participant.userID) else {
          throw AppDomainSnapshotValidationError.eventParticipantNotInGroup(
            eventID: event.id,
            participantID: participant.userID
          )
        }
      }
    }

    self.catalog = canonicalCatalog
    self.schedules = schedules.sorted { Self.uuidOrder($0.id, $1.id) }
    self.participantBusyIntervals = participantBusyIntervals.sorted {
      Self.uuidOrder($0.participantID, $1.participantID)
    }
    self.events = events.sorted { Self.uuidOrder($0.id, $1.id) }
  }

  private static func uuidOrder(_ lhs: UUID, _ rhs: UUID) -> Bool {
    lhs.uuidString.lowercased() < rhs.uuidString.lowercased()
  }
}

// MARK: - Typed persistence boundary

enum AppSnapshotCorruption: Error, Equatable, Sendable {
  case invalidVersionHeader
  case malformedRecord
  case domainInvalid
  case oversizedSnapshot
}

enum AppSnapshotReadFailure: Error, Equatable, Sendable {
  case permissionDenied
  case io
}

enum AppSnapshotLoadOutcome: Equatable, Sendable {
  case missing
  case loaded(AppDomainSnapshot)
  case corrupt(AppSnapshotCorruption)
  case unsupportedVersion(Int)
  case readFailure(AppSnapshotReadFailure)
}

enum AppSnapshotCommitError: Error, Equatable, Sendable {
  case encoding
  case temporaryWrite
  case atomicReplace
}

protocol AppSnapshotPersistence: AnyObject {
  func load() -> AppSnapshotLoadOutcome
  func replace(with snapshot: AppDomainSnapshot) throws
  func removeOrphanedTemporaryFiles()
}

extension AppSnapshotPersistence {
  func removeOrphanedTemporaryFiles() {}
}

enum AppSnapshotDecodingOutcome: Equatable, Sendable {
  case loaded(AppDomainSnapshot)
  case corrupt(AppSnapshotCorruption)
  case unsupportedVersion(Int)
}

protocol AppSnapshotCoding {
  func encode(_ snapshot: AppDomainSnapshot) throws -> Data
  func decode(_ data: Data) -> AppSnapshotDecodingOutcome
}

// The concrete codec, atomic file adapter, shared store, and repository facades
// follow below. Domain types intentionally do not conform to Codable.

// MARK: - Explicit V1 wire schema

struct AppSnapshotV1Codec: AppSnapshotCoding {
  private static let schemaVersion = 1

  func encode(_ snapshot: AppDomainSnapshot) throws -> Data {
    let dto = try PersistedAppSnapshotV1(snapshot: snapshot)
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    var data = try encoder.encode(dto)
    data.append(0x0A)
    return data
  }

  func decode(_ data: Data) -> AppSnapshotDecodingOutcome {
    guard let version = Self.strictSchemaVersion(in: data), version > 0
    else {
      return .corrupt(.invalidVersionHeader)
    }
    guard version <= Self.schemaVersion else {
      return .unsupportedVersion(version)
    }
    guard version == Self.schemaVersion else {
      return .corrupt(.invalidVersionHeader)
    }

    let dto: PersistedAppSnapshotV1
    do {
      dto = try JSONDecoder().decode(PersistedAppSnapshotV1.self, from: data)
    } catch {
      return .corrupt(.malformedRecord)
    }

    do {
      return .loaded(try dto.domainSnapshot())
    } catch V1MappingError.malformedRecord {
      return .corrupt(.malformedRecord)
    } catch {
      return .corrupt(.domainInvalid)
    }
  }

  private static func strictSchemaVersion(in data: Data) -> Int? {
    guard
      let object = try? JSONSerialization.jsonObject(
        with: data,
        options: []
      ),
      let root = object as? [String: Any],
      let number = root["schemaVersion"] as? NSNumber,
      CFGetTypeID(number) != CFBooleanGetTypeID()
    else {
      return nil
    }

    // JSONDecoder accepts 1.0 and 1e0 as Int. V1 requires an integer token,
    // so reject NSNumber instances produced from a floating-point token.
    let integerTypeCodes: Set<CChar> = [
      CChar(Character("c").asciiValue!),
      CChar(Character("s").asciiValue!),
      CChar(Character("i").asciiValue!),
      CChar(Character("l").asciiValue!),
      CChar(Character("q").asciiValue!),
      CChar(Character("C").asciiValue!),
      CChar(Character("S").asciiValue!),
      CChar(Character("I").asciiValue!),
      CChar(Character("L").asciiValue!),
      CChar(Character("Q").asciiValue!),
    ]
    guard integerTypeCodes.contains(number.objCType.pointee) else {
      return nil
    }
    let value = number.int64Value
    guard value <= Int64(Int.max), value >= Int64(Int.min) else {
      return nil
    }
    return Int(value)
  }
}

private enum V1MappingError: Error {
  case malformedRecord
  case domainInvalid
}

private enum CanonicalV1Scalar {
  static func uuid(_ value: UUID) -> String {
    value.uuidString.lowercased()
  }

  static func uuid(_ value: String) throws -> UUID {
    guard let uuid = UUID(uuidString: value), self.uuid(uuid) == value else {
      throw V1MappingError.malformedRecord
    }
    return uuid
  }

  static func date(_ value: Date) throws -> String {
    let seconds = value.timeIntervalSinceReferenceDate
    guard seconds.isFinite else {
      throw V1MappingError.domainInvalid
    }
    let encoded = String(seconds)
    guard let decoded = Double(encoded),
      decoded.bitPattern == seconds.bitPattern
    else {
      throw V1MappingError.domainInvalid
    }
    return encoded
  }

  static func date(_ value: String) throws -> Date {
    guard let seconds = Double(value), seconds.isFinite,
      String(seconds) == value
    else {
      throw V1MappingError.malformedRecord
    }
    let date = Date(timeIntervalSinceReferenceDate: seconds)
    guard
      date.timeIntervalSinceReferenceDate.bitPattern
        == seconds.bitPattern
    else {
      throw V1MappingError.malformedRecord
    }
    return date
  }
}

private struct PersistedAppSnapshotV1: Codable {
  let schemaVersion: Int
  let currentUserID: String
  let users: [PersistedUserV1]
  let groups: [PersistedGroupV1]
  let schedules: [PersistedScheduleV1]
  let participantBusyIntervals: [PersistedParticipantBusyIntervalsV1]
  let events: [PersistedEventV1]

  init(snapshot: AppDomainSnapshot) throws {
    schemaVersion = 1
    currentUserID = CanonicalV1Scalar.uuid(snapshot.catalog.currentUser.id)
    users = snapshot.catalog.users.map(PersistedUserV1.init)
    groups = snapshot.catalog.groups.map(PersistedGroupV1.init)
    schedules = try snapshot.schedules.map(PersistedScheduleV1.init)
    participantBusyIntervals = try snapshot.participantBusyIntervals.map(
      PersistedParticipantBusyIntervalsV1.init
    )
    events = try snapshot.events.map(PersistedEventV1.init)
  }

  func domainSnapshot() throws -> AppDomainSnapshot {
    guard schemaVersion == 1 else {
      throw V1MappingError.malformedRecord
    }
    let mappedUsers = try users.map { try $0.domainValue() }
    let mappedGroups = try groups.map { try $0.domainValue() }
    let mappedCurrentUserID = try CanonicalV1Scalar.uuid(currentUserID)
    guard
      let currentUser = mappedUsers.first(where: {
        $0.id == mappedCurrentUserID
      })
    else {
      throw V1MappingError.domainInvalid
    }

    let catalog: DemoCatalog
    do {
      catalog = try DemoCatalog(
        currentUser: currentUser,
        users: mappedUsers,
        groups: mappedGroups
      )
    } catch {
      throw V1MappingError.domainInvalid
    }

    let mappedSchedules = try schedules.map { try $0.domainValue() }
    let mappedBusyIntervals = try participantBusyIntervals.map {
      try $0.domainValue()
    }
    let mappedEvents = try events.map { try $0.domainValue() }
    do {
      return try AppDomainSnapshot(
        catalog: catalog,
        schedules: mappedSchedules,
        participantBusyIntervals: mappedBusyIntervals,
        events: mappedEvents
      )
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedUserV1: Codable {
  let id: String
  let displayName: String
  let emailAddress: String
  let isVerified: Bool

  init(_ user: UserProfile) {
    id = CanonicalV1Scalar.uuid(user.id)
    displayName = user.displayName
    emailAddress = user.emailAddress
    isVerified = user.isVerified
  }

  func domainValue() throws -> UserProfile {
    let mappedID = try CanonicalV1Scalar.uuid(id)
    do {
      return try UserProfile(
        id: mappedID,
        displayName: displayName,
        emailAddress: emailAddress,
        isVerified: isVerified
      )
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedGroupV1: Codable {
  let id: String
  let name: String
  let memberIDs: [String]

  init(_ group: Group) {
    id = CanonicalV1Scalar.uuid(group.id)
    name = group.name
    memberIDs = group.memberIDs.map(CanonicalV1Scalar.uuid)
  }

  func domainValue() throws -> Group {
    let mappedID = try CanonicalV1Scalar.uuid(id)
    let mappedMemberIDs = try memberIDs.map(CanonicalV1Scalar.uuid)
    do {
      return try Group(
        id: mappedID,
        name: name,
        memberIDs: mappedMemberIDs
      )
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedScheduleV1: Codable {
  let id: String
  let ownerID: String
  let title: String
  let start: String
  let end: String

  init(_ schedule: ScheduleBlock) throws {
    id = CanonicalV1Scalar.uuid(schedule.id)
    ownerID = CanonicalV1Scalar.uuid(schedule.ownerID)
    title = schedule.title
    start = try CanonicalV1Scalar.date(schedule.start)
    end = try CanonicalV1Scalar.date(schedule.end)
  }

  func domainValue() throws -> ScheduleBlock {
    let mappedID = try CanonicalV1Scalar.uuid(id)
    let mappedOwnerID = try CanonicalV1Scalar.uuid(ownerID)
    let mappedStart = try CanonicalV1Scalar.date(start)
    let mappedEnd = try CanonicalV1Scalar.date(end)
    do {
      return try ScheduleBlock(
        id: mappedID,
        ownerID: mappedOwnerID,
        title: title,
        start: mappedStart,
        end: mappedEnd
      )
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedParticipantBusyIntervalsV1: Codable {
  let participantID: String
  let intervals: [PersistedBusyIntervalV1]

  init(_ record: ParticipantBusyIntervals) throws {
    participantID = CanonicalV1Scalar.uuid(record.participantID)
    intervals = try record.intervals.map(PersistedBusyIntervalV1.init)
  }

  func domainValue() throws -> ParticipantBusyIntervals {
    ParticipantBusyIntervals(
      participantID: try CanonicalV1Scalar.uuid(participantID),
      intervals: try intervals.map { try $0.domainValue() }
    )
  }
}

private struct PersistedBusyIntervalV1: Codable {
  let start: String
  let end: String

  init(_ interval: BusyInterval) throws {
    start = try CanonicalV1Scalar.date(interval.start)
    end = try CanonicalV1Scalar.date(interval.end)
  }

  func domainValue() throws -> BusyInterval {
    let mappedStart = try CanonicalV1Scalar.date(start)
    let mappedEnd = try CanonicalV1Scalar.date(end)
    do {
      return try BusyInterval(start: mappedStart, end: mappedEnd)
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedEventV1: Codable {
  let id: String
  let groupID: String
  let creatorID: String
  let lifecycle: String
  let title: String
  let start: String
  let end: String
  let capacity: Int
  let participants: [PersistedEventParticipantV1]
  let requiredParticipantIDs: [String]
  let waitlist: [PersistedWaitlistEntryV1]

  init(_ event: Event) throws {
    id = CanonicalV1Scalar.uuid(event.id)
    groupID = CanonicalV1Scalar.uuid(event.groupID)
    creatorID = CanonicalV1Scalar.uuid(event.creatorID)
    switch event.lifecycle {
    case .active:
      lifecycle = "active"
    case .cancelled:
      lifecycle = "cancelled"
    }
    title = event.title
    start = try CanonicalV1Scalar.date(event.start)
    end = try CanonicalV1Scalar.date(event.end)
    capacity = event.capacity
    participants = event.participants.map(PersistedEventParticipantV1.init)
    requiredParticipantIDs = event.requiredParticipantIDs
      .map(CanonicalV1Scalar.uuid)
      .sorted()
    // Waitlist order is durable domain state. Never sort it in the mapper.
    waitlist = try event.waitlist.map(PersistedWaitlistEntryV1.init)
  }

  func domainValue() throws -> Event {
    let mappedID = try CanonicalV1Scalar.uuid(id)
    let mappedGroupID = try CanonicalV1Scalar.uuid(groupID)
    let mappedCreatorID = try CanonicalV1Scalar.uuid(creatorID)
    let mappedLifecycle: EventLifecycle
    switch lifecycle {
    case "active":
      mappedLifecycle = .active
    case "cancelled":
      mappedLifecycle = .cancelled
    default:
      throw V1MappingError.malformedRecord
    }
    let mappedStart = try CanonicalV1Scalar.date(start)
    let mappedEnd = try CanonicalV1Scalar.date(end)
    let mappedParticipants = try participants.map { try $0.domainValue() }
    let mappedRequiredIDs = try requiredParticipantIDs.map(
      CanonicalV1Scalar.uuid
    )
    guard Set(mappedRequiredIDs).count == mappedRequiredIDs.count else {
      throw V1MappingError.domainInvalid
    }
    let mappedWaitlist = try waitlist.map { try $0.domainValue() }
    do {
      return try Event(
        id: mappedID,
        groupID: mappedGroupID,
        creatorID: mappedCreatorID,
        lifecycle: mappedLifecycle,
        title: title,
        start: mappedStart,
        end: mappedEnd,
        capacity: capacity,
        participants: mappedParticipants,
        requiredParticipantIDs: Set(mappedRequiredIDs),
        waitlist: mappedWaitlist
      )
    } catch {
      throw V1MappingError.domainInvalid
    }
  }
}

private struct PersistedEventParticipantV1: Codable {
  let userID: String
  let status: String

  init(_ participant: EventParticipant) {
    userID = CanonicalV1Scalar.uuid(participant.userID)
    switch participant.status {
    case .pending:
      status = "pending"
    case .attending:
      status = "attending"
    case .declined:
      status = "declined"
    case .maybe:
      status = "maybe"
    case .waitlisted:
      status = "waitlisted"
    }
  }

  func domainValue() throws -> EventParticipant {
    let mappedStatus: AttendanceStatus
    switch status {
    case "pending":
      mappedStatus = .pending
    case "attending":
      mappedStatus = .attending
    case "declined":
      mappedStatus = .declined
    case "maybe":
      mappedStatus = .maybe
    case "waitlisted":
      mappedStatus = .waitlisted
    default:
      throw V1MappingError.malformedRecord
    }
    return EventParticipant(
      userID: try CanonicalV1Scalar.uuid(userID),
      status: mappedStatus
    )
  }
}

private struct PersistedWaitlistEntryV1: Codable {
  let participantID: String
  let requestedAt: String
  let status: String
  let offerExpiresAt: String?

  init(_ entry: WaitlistEntry) throws {
    participantID = CanonicalV1Scalar.uuid(entry.participantID)
    requestedAt = try CanonicalV1Scalar.date(entry.requestedAt)
    switch entry.status {
    case .requested:
      status = "requested"
      offerExpiresAt = nil
    case .approved:
      status = "approved"
      offerExpiresAt = nil
    case .offered(let expiresAt):
      status = "offered"
      offerExpiresAt = try CanonicalV1Scalar.date(expiresAt)
    }
  }

  func domainValue() throws -> WaitlistEntry {
    let mappedParticipantID = try CanonicalV1Scalar.uuid(participantID)
    let mappedRequestedAt = try CanonicalV1Scalar.date(requestedAt)
    let mappedStatus: WaitlistEntryStatus
    switch (status, offerExpiresAt) {
    case ("requested", nil):
      mappedStatus = .requested
    case ("approved", nil):
      mappedStatus = .approved
    case ("offered", .some(let rawExpiration)):
      mappedStatus = .offered(
        expiresAt: try CanonicalV1Scalar.date(rawExpiration)
      )
    case ("requested", .some), ("approved", .some), ("offered", nil):
      throw V1MappingError.malformedRecord
    default:
      throw V1MappingError.malformedRecord
    }
    return WaitlistEntry(
      participantID: mappedParticipantID,
      requestedAt: mappedRequestedAt,
      status: mappedStatus
    )
  }
}

// MARK: - Sibling temporary file + atomic replace

protocol AppSnapshotFileSystem {
  func fileSize(at url: URL) throws -> Int
  func read(from url: URL) throws -> Data
  func writeTemporary(_ data: Data, to url: URL) throws
  func replaceAtomically(itemAt temporaryURL: URL, targetURL: URL) throws
  func removeIfPresent(at url: URL)
}

struct FoundationAppSnapshotFileSystem: AppSnapshotFileSystem {
  func fileSize(at url: URL) throws -> Int {
    let attributes = try FileManager.default.attributesOfItem(
      atPath: url.path
    )
    return (attributes[.size] as? NSNumber)?.intValue ?? 0
  }

  func read(from url: URL) throws -> Data {
    try Data(contentsOf: url)
  }

  // 개인 일정이 담기므로 Data Protection을 명시한다. complete 대신
  // untilFirstUserAuthentication을 쓰는 이유: 잠금 중 read failure를
  // 늘리면 A1이 막은 destructive recovery 경로가 다시 자주 노출된다.
  // rename이 속성을 보존하므로 temporary에 건 protection이 target으로
  // 승계된다.
  func writeTemporary(_ data: Data, to url: URL) throws {
    try FileManager.default.createDirectory(
      at: url.deletingLastPathComponent(),
      withIntermediateDirectories: true,
      attributes: [
        .protectionKey:
          FileProtectionType.completeUntilFirstUserAuthentication,
      ]
    )
    try data.write(
      to: url,
      options: [
        .withoutOverwriting,
        .completeFileProtectionUntilFirstUserAuthentication,
      ]
    )
  }

  func replaceAtomically(
    itemAt temporaryURL: URL,
    targetURL: URL
  ) throws {
    let result = temporaryURL.withUnsafeFileSystemRepresentation {
      temporaryPath in
      targetURL.withUnsafeFileSystemRepresentation { targetPath in
        guard let temporaryPath, let targetPath else { return EINVAL }
        return Darwin.rename(temporaryPath, targetPath)
      }
    }
    guard result == 0 else {
      throw NSError(
        domain: NSPOSIXErrorDomain,
        code: Int(errno)
      )
    }
  }

  func removeIfPresent(at url: URL) {
    try? FileManager.default.removeItem(at: url)
  }
}

final class AtomicAppSnapshotPersistence: AppSnapshotPersistence {
  let fileURL: URL

  private let codec: any AppSnapshotCoding
  private let fileSystem: any AppSnapshotFileSystem
  private let temporaryName: () -> String

  init(
    fileURL: URL,
    codec: any AppSnapshotCoding = AppSnapshotV1Codec(),
    fileSystem: any AppSnapshotFileSystem =
      FoundationAppSnapshotFileSystem(),
    temporaryName: @escaping () -> String = {
      ".moyeoba-snapshot-\(UUID().uuidString.lowercased()).tmp"
    }
  ) {
    self.fileURL = fileURL
    self.codec = codec
    self.fileSystem = fileSystem
    self.temporaryName = temporaryName
  }

  // 비정상적으로 큰 파일이 typed recovery에 도달하기 전에 memory pressure로
  // process를 죽이지 못하도록 read 전에 크기를 검사한다.
  static let maximumSnapshotByteCount = 32 * 1024 * 1024

  func load() -> AppSnapshotLoadOutcome {
    let byteCount: Int
    do {
      byteCount = try fileSystem.fileSize(at: fileURL)
    } catch {
      return Self.readFailureOutcome(for: error)
    }
    guard byteCount <= Self.maximumSnapshotByteCount else {
      return .corrupt(.oversizedSnapshot)
    }

    let data: Data
    do {
      data = try fileSystem.read(from: fileURL)
    } catch {
      return Self.readFailureOutcome(for: error)
    }

    switch codec.decode(data) {
    case .loaded(let snapshot):
      return .loaded(snapshot)
    case .corrupt(let reason):
      return .corrupt(reason)
    case .unsupportedVersion(let version):
      return .unsupportedVersion(version)
    }
  }

  private static func readFailureOutcome(
    for error: any Error
  ) -> AppSnapshotLoadOutcome {
    let nsError = error as NSError
    if nsError.domain == NSCocoaErrorDomain,
      nsError.code == NSFileReadNoSuchFileError
        || nsError.code == NSFileNoSuchFileError
    {
      return .missing
    }
    if nsError.domain == NSPOSIXErrorDomain, nsError.code == ENOENT {
      return .missing
    }
    if nsError.domain == NSCocoaErrorDomain,
      nsError.code == NSFileReadNoPermissionError
    {
      return .readFailure(.permissionDenied)
    }
    if nsError.domain == NSPOSIXErrorDomain,
      nsError.code == EACCES || nsError.code == EPERM
    {
      return .readFailure(.permissionDenied)
    }
    return .readFailure(.io)
  }

  func replace(with snapshot: AppDomainSnapshot) throws {
    let data: Data
    do {
      data = try codec.encode(snapshot)
    } catch {
      throw AppSnapshotCommitError.encoding
    }

    let name = temporaryName()
    let targetName = fileURL.lastPathComponent
    guard !name.isEmpty, name != ".", name != "..", name != targetName,
      !name.contains("/"), !name.contains(":"),
      URL(fileURLWithPath: name).lastPathComponent == name
    else {
      throw AppSnapshotCommitError.temporaryWrite
    }
    let temporaryURL = fileURL.deletingLastPathComponent()
      .appendingPathComponent(name, isDirectory: false)
    guard temporaryURL.standardizedFileURL != fileURL.standardizedFileURL else {
      throw AppSnapshotCommitError.temporaryWrite
    }
    do {
      try fileSystem.writeTemporary(data, to: temporaryURL)
    } catch {
      fileSystem.removeIfPresent(at: temporaryURL)
      throw AppSnapshotCommitError.temporaryWrite
    }

    do {
      // No fallible work follows this commit point. A successful same-directory
      // rename makes the target either the complete old or complete new file.
      try fileSystem.replaceAtomically(
        itemAt: temporaryURL,
        targetURL: fileURL
      )
    } catch {
      fileSystem.removeIfPresent(at: temporaryURL)
      throw AppSnapshotCommitError.atomicReplace
    }
  }

  // Boot-time maintenance. replace() 도중 process가 죽어 남은 sibling
  // temporary만 지우며, authoritative snapshot과 패턴이 다른 파일은
  // 건드리지 않는다. replace() 내부에서는 다른 temporary를 지우지 않는다.
  func removeOrphanedTemporaryFiles() {
    let directory = fileURL.deletingLastPathComponent()
    let contents = (try? FileManager.default.contentsOfDirectory(
      at: directory,
      includingPropertiesForKeys: nil
    )) ?? []
    for url in contents {
      let name = url.lastPathComponent
      guard name.hasPrefix(".moyeoba-snapshot-"), name.hasSuffix(".tmp"),
        name != fileURL.lastPathComponent
      else { continue }
      try? FileManager.default.removeItem(at: url)
    }
  }
}

// MARK: - Shared transactional root

struct LocalAppStoreCandidate {
  var snapshot: AppDomainSnapshot
  var scheduleUUIDGenerator: UUIDGenerator
  var eventUUIDGenerator: UUIDGenerator
}

@MainActor
final class LocalAppStore {
  private var state: LocalAppStoreCandidate
  private let persistence: (any AppSnapshotPersistence)?

  private(set) var revision: UInt64 = 0

  init(
    snapshot: AppDomainSnapshot,
    persistence: (any AppSnapshotPersistence)? = nil,
    scheduleUUIDGenerator: UUIDGenerator = .system(),
    eventUUIDGenerator: UUIDGenerator = .system()
  ) {
    state = LocalAppStoreCandidate(
      snapshot: snapshot,
      scheduleUUIDGenerator: scheduleUUIDGenerator,
      eventUUIDGenerator: eventUUIDGenerator
    )
    self.persistence = persistence
  }

  var committedSnapshot: AppDomainSnapshot {
    state.snapshot
  }

  func read<Result>(
    _ body: (AppDomainSnapshot) throws -> Result
  ) rethrows -> Result {
    try body(state.snapshot)
  }

  func transaction<Result>(
    _ mutation: (inout LocalAppStoreCandidate) throws -> Result
  ) throws -> Result {
    var candidate = state
    let result = try mutation(&candidate)

    // Rebuild the root so every transaction validates cross-record invariants
    // and applies the canonical top-level order before encoding.
    candidate.snapshot = try AppDomainSnapshot(
      catalog: candidate.snapshot.catalog,
      schedules: candidate.snapshot.schedules,
      participantBusyIntervals:
        candidate.snapshot.participantBusyIntervals,
      events: candidate.snapshot.events
    )
    guard candidate.snapshot != state.snapshot else {
      return result
    }

    try persistence?.replace(with: candidate.snapshot)
    state = candidate
    revision &+= 1
    return result
  }
}

// MARK: - Store-backed repository facades

@MainActor
final class PersistentScheduleRepository: ScheduleRepository {
  private let store: LocalAppStore

  init(store: LocalAppStore) {
    self.store = store
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID> = []
  ) async throws -> ScheduleSnapshot {
    try store.read { snapshot in
      let repository = try Self.candidateRepository(
        snapshot: snapshot,
        uuidGenerator: .system()
      )
      return try repository.snapshotSynchronously(
        includingBusyIntervalsFor: participantIDs
      )
    }
  }

  @discardableResult
  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    try store.transaction { candidate in
      let repository = try Self.candidateRepository(
        snapshot: candidate.snapshot,
        uuidGenerator: candidate.scheduleUUIDGenerator
      )
      let created = try repository.createSynchronously(
        input,
        actingUserID: actingUserID
      )
      try Self.copyState(from: repository, to: &candidate)
      return created
    }
  }

  @discardableResult
  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    try store.transaction { candidate in
      let repository = try Self.candidateRepository(
        snapshot: candidate.snapshot,
        uuidGenerator: candidate.scheduleUUIDGenerator
      )
      let updated = try repository.updateSynchronously(
        id: id,
        input: input,
        actingUserID: actingUserID
      )
      try Self.copyState(from: repository, to: &candidate)
      return updated
    }
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    try store.transaction { candidate in
      let repository = try Self.candidateRepository(
        snapshot: candidate.snapshot,
        uuidGenerator: candidate.scheduleUUIDGenerator
      )
      try repository.deleteSynchronously(
        id: id,
        actingUserID: actingUserID
      )
      try Self.copyState(from: repository, to: &candidate)
    }
  }

  private static func candidateRepository(
    snapshot: AppDomainSnapshot,
    uuidGenerator: UUIDGenerator
  ) throws -> InMemoryScheduleRepository {
    try InMemoryScheduleRepository(
      currentUserID: snapshot.catalog.currentUser.id,
      schedules: snapshot.schedules,
      participantBusyIntervals: snapshot.participantBusyIntervals,
      uuidGenerator: uuidGenerator
    )
  }

  private static func copyState(
    from repository: InMemoryScheduleRepository,
    to candidate: inout LocalAppStoreCandidate
  ) throws {
    let repositoryState = repository.persistentState()
    candidate.snapshot = try AppDomainSnapshot(
      catalog: candidate.snapshot.catalog,
      schedules: repositoryState.schedules,
      participantBusyIntervals:
        candidate.snapshot.participantBusyIntervals,
      events: candidate.snapshot.events
    )
    candidate.scheduleUUIDGenerator = repositoryState.uuidGenerator
  }
}

@MainActor
final class PersistentEventRepository: EventRepository {
  private let store: LocalAppStore
  private let clock: AppClock

  init(store: LocalAppStore, clock: AppClock = .system()) {
    self.store = store
    self.clock = clock
  }

  func snapshot() async throws -> EventSnapshot {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let snapshot = try repository.snapshotSynchronously()
      try copyState(from: repository, to: &candidate)
      return snapshot
    }
  }

  @discardableResult
  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.createSynchronously(
        input,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  @discardableResult
  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.updateDetailsSynchronously(
        for: eventID,
        with: input,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  @discardableResult
  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.rescheduleSynchronously(
        eventID: eventID,
        to: input,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  @discardableResult
  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.cancelSynchronously(
        eventID: eventID,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let result = try repository.respondSynchronously(
        to: eventID,
        with: response,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return result
    }
  }

  @discardableResult
  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.joinWaitlistSynchronously(
        for: eventID,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  @discardableResult
  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.leaveWaitlistSynchronously(
        for: eventID,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  @discardableResult
  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.reviewWaitlistSynchronously(
        for: eventID,
        participantID: participantID,
        decision: decision,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
    }
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let result = try repository.respondToWaitlistOfferSynchronously(
        for: eventID,
        with: response,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return result
    }
  }

  private func candidateRepository(
    _ candidate: LocalAppStoreCandidate
  ) throws -> InMemoryEventRepository {
    try InMemoryEventRepository(
      currentUserID: candidate.snapshot.catalog.currentUser.id,
      events: candidate.snapshot.events,
      uuidGenerator: candidate.eventUUIDGenerator,
      clock: clock
    )
  }

  private func copyState(
    from repository: InMemoryEventRepository,
    to candidate: inout LocalAppStoreCandidate
  ) throws {
    let repositoryState = repository.persistentState()
    candidate.snapshot = try AppDomainSnapshot(
      catalog: candidate.snapshot.catalog,
      schedules: candidate.snapshot.schedules,
      participantBusyIntervals:
        candidate.snapshot.participantBusyIntervals,
      events: repositoryState.events
    )
    candidate.eventUUIDGenerator = repositoryState.uuidGenerator
  }
}
