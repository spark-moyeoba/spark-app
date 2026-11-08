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
  case eventCreatorNotInGroup(eventID: UUID, creatorID: UUID)
  case eventParticipantNotFound(UUID)
  case eventParticipantNotInGroup(eventID: UUID, participantID: UUID)
  case duplicateSchedulingSessionID(UUID)
  case schedulingSessionGroupNotFound(UUID)
  case schedulingSessionCreatorNotFound(UUID)
  case schedulingSessionCreatorNotInGroup(
    sessionID: UUID,
    creatorID: UUID
  )
  case schedulingSessionTargetNotFound(UUID)
  case schedulingSessionTargetNotInGroup(
    sessionID: UUID,
    participantID: UUID
  )
  case schedulingSessionHasNoTargetOrganizer(UUID)
  case schedulingSessionRescheduleEventNotFound(UUID)
  case schedulingSessionRescheduleEventMismatch(UUID)
  case duplicateCoordinatingRescheduleSession(UUID)
  case coordinatingSessionReschedulesCancelledEvent(
    sessionID: UUID,
    eventID: UUID
  )
  case schedulingSessionConfirmedEventNotFound(UUID)
  case schedulingSessionConfirmedEventMismatch(UUID)
}

struct AppDomainSnapshot: Hashable, Sendable {
  let catalog: DemoCatalog
  let schedules: [ScheduleBlock]
  let participantBusyIntervals: [ParticipantBusyIntervals]
  let events: [Event]
  let schedulingSessions: [SchedulingSession]

  init(
    catalog: DemoCatalog,
    schedules: [ScheduleBlock],
    participantBusyIntervals: [ParticipantBusyIntervals],
    events: [Event],
    schedulingSessions: [SchedulingSession] = []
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
    var eventsByID: [UUID: Event] = [:]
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
      guard groupMemberIDs.contains(event.creatorID) else {
        throw AppDomainSnapshotValidationError.eventCreatorNotInGroup(
          eventID: event.id,
          creatorID: event.creatorID
        )
      }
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
      eventsByID[event.id] = event
    }

    var schedulingSessionIDs: Set<UUID> = []
    var coordinatingRescheduleEventIDs: Set<UUID> = []
    for session in schedulingSessions {
      guard schedulingSessionIDs.insert(session.id).inserted else {
        throw
          AppDomainSnapshotValidationError
          .duplicateSchedulingSessionID(session.id)
      }
      guard let group = groupsByID[session.groupID] else {
        throw
          AppDomainSnapshotValidationError
          .schedulingSessionGroupNotFound(session.groupID)
      }
      guard userIDs.contains(session.creatorID) else {
        throw
          AppDomainSnapshotValidationError
          .schedulingSessionCreatorNotFound(session.creatorID)
      }
      let memberIDs = Set(group.memberIDs)
      guard memberIDs.contains(session.creatorID) else {
        throw
          AppDomainSnapshotValidationError
          .schedulingSessionCreatorNotInGroup(
            sessionID: session.id,
            creatorID: session.creatorID
          )
      }
      for participantID in session.targetParticipantIDs {
        guard userIDs.contains(participantID) else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionTargetNotFound(participantID)
        }
        guard memberIDs.contains(participantID) else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionTargetNotInGroup(
              sessionID: session.id,
              participantID: participantID
            )
        }
      }
      if session.attendancePolicy == .allOrganizers {
        let organizerIDs = Set(
          group.members.compactMap { member in
            member.role == .organizer ? member.userID : nil
          })
        guard
          !organizerIDs.isDisjoint(
            with: Set(session.targetParticipantIDs)
          )
        else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionHasNoTargetOrganizer(session.id)
        }
      }
      if let eventID = session.rescheduleOf {
        guard let event = eventsByID[eventID] else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionRescheduleEventNotFound(eventID)
        }
        guard event.groupID == session.groupID,
          event.creatorID == session.creatorID
        else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionRescheduleEventMismatch(eventID)
        }
        if session.status == .coordinating {
          guard coordinatingRescheduleEventIDs.insert(eventID).inserted else {
            throw
              AppDomainSnapshotValidationError
              .duplicateCoordinatingRescheduleSession(eventID)
          }
          guard event.lifecycle == .active else {
            throw
              AppDomainSnapshotValidationError
              .coordinatingSessionReschedulesCancelledEvent(
                sessionID: session.id,
                eventID: eventID
              )
          }
        }
      }
      if case .confirmed(let eventID) = session.status {
        guard let event = eventsByID[eventID] else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionConfirmedEventNotFound(eventID)
        }
        guard event.groupID == session.groupID,
          event.creatorID == session.creatorID,
          session.rescheduleOf == nil || session.rescheduleOf == eventID
        else {
          throw
            AppDomainSnapshotValidationError
            .schedulingSessionConfirmedEventMismatch(eventID)
        }
      }
    }

    self.catalog = canonicalCatalog
    self.schedules = schedules.sorted { Self.uuidOrder($0.id, $1.id) }
    self.participantBusyIntervals = participantBusyIntervals.sorted {
      Self.uuidOrder($0.participantID, $1.participantID)
    }
    self.events = events.sorted { Self.uuidOrder($0.id, $1.id) }
    self.schedulingSessions = schedulingSessions.sorted {
      Self.uuidOrder($0.id, $1.id)
    }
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

enum SchemaVersionMismatch: Equatable, Sendable {
  case olderThanSupported
  case newerThanSupported
}

enum AppSnapshotLoadOutcome: Equatable, Sendable {
  case missing
  case loaded(AppDomainSnapshot)
  case corrupt(AppSnapshotCorruption)
  case unsupportedVersion(Int, SchemaVersionMismatch)
  case readFailure(AppSnapshotReadFailure)
}

enum AppSnapshotCommitError: Error, Equatable, Sendable {
  case encoding
  case oversizedSnapshot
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
  case unsupportedVersion(Int, SchemaVersionMismatch)
}

protocol AppSnapshotCoding {
  func encode(_ snapshot: AppDomainSnapshot) throws -> Data
  func decode(_ data: Data) -> AppSnapshotDecodingOutcome
}

// The concrete codec, atomic file adapter, shared store, and repository facades
// follow below. Domain types intentionally do not conform to Codable.

// MARK: - Explicit V2 wire schema

struct AppSnapshotV2Codec: AppSnapshotCoding {
  fileprivate static let schemaVersion = 2

  func encode(_ snapshot: AppDomainSnapshot) throws -> Data {
    let dto = try PersistedAppSnapshotV2(snapshot: snapshot)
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
    guard version == Self.schemaVersion else {
      return .unsupportedVersion(
        version,
        version < Self.schemaVersion
          ? .olderThanSupported
          : .newerThanSupported
      )
    }

    let dto: PersistedAppSnapshotV2
    do {
      dto = try JSONDecoder().decode(PersistedAppSnapshotV2.self, from: data)
    } catch {
      return .corrupt(.malformedRecord)
    }

    do {
      return .loaded(try dto.domainSnapshot())
    } catch V2MappingError.malformedRecord {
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

    // JSONDecoder accepts 2.0 and 2e0 as Int. V2 requires an integer token,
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

private enum V2MappingError: Error {
  case malformedRecord
  case domainInvalid
}

private enum CanonicalV2Scalar {
  static func uuid(_ value: UUID) -> String {
    value.uuidString.lowercased()
  }

  static func uuid(_ value: String) throws -> UUID {
    guard let uuid = UUID(uuidString: value), self.uuid(uuid) == value else {
      throw V2MappingError.malformedRecord
    }
    return uuid
  }

  static func date(_ value: Date) throws -> String {
    let seconds = value.timeIntervalSinceReferenceDate
    guard seconds.isFinite else {
      throw V2MappingError.domainInvalid
    }
    let encoded = String(seconds)
    guard let decoded = Double(encoded),
      decoded.bitPattern == seconds.bitPattern
    else {
      throw V2MappingError.domainInvalid
    }
    return encoded
  }

  static func date(_ value: String) throws -> Date {
    guard let seconds = Double(value), seconds.isFinite,
      String(seconds) == value
    else {
      throw V2MappingError.malformedRecord
    }
    let date = Date(timeIntervalSinceReferenceDate: seconds)
    guard
      date.timeIntervalSinceReferenceDate.bitPattern
        == seconds.bitPattern
    else {
      throw V2MappingError.malformedRecord
    }
    return date
  }
}

private struct PersistedAppSnapshotV2: Codable {
  let schemaVersion: Int
  let currentUserID: String
  let users: [PersistedUserV2]
  let groups: [PersistedGroupV2]
  let schedules: [PersistedScheduleV2]
  let participantBusyIntervals: [PersistedParticipantBusyIntervalsV2]
  let events: [PersistedEventV2]
  let sessions: [PersistedSchedulingSessionV2]

  init(snapshot: AppDomainSnapshot) throws {
    schemaVersion = AppSnapshotV2Codec.schemaVersion
    currentUserID = CanonicalV2Scalar.uuid(snapshot.catalog.currentUser.id)
    users = snapshot.catalog.users.map(PersistedUserV2.init)
    groups = snapshot.catalog.groups.map(PersistedGroupV2.init)
    schedules = try snapshot.schedules.map(PersistedScheduleV2.init)
    participantBusyIntervals = try snapshot.participantBusyIntervals.map(
      PersistedParticipantBusyIntervalsV2.init
    )
    events = try snapshot.events.map(PersistedEventV2.init)
    sessions = try snapshot.schedulingSessions.map(
      PersistedSchedulingSessionV2.init
    )
  }

  func domainSnapshot() throws -> AppDomainSnapshot {
    guard schemaVersion == AppSnapshotV2Codec.schemaVersion else {
      throw V2MappingError.malformedRecord
    }
    let mappedUsers = try users.map { try $0.domainValue() }
    let mappedGroups = try groups.map { try $0.domainValue() }
    let mappedCurrentUserID = try CanonicalV2Scalar.uuid(currentUserID)
    guard
      let currentUser = mappedUsers.first(where: {
        $0.id == mappedCurrentUserID
      })
    else {
      throw V2MappingError.domainInvalid
    }

    let catalog: DemoCatalog
    do {
      catalog = try DemoCatalog(
        currentUser: currentUser,
        users: mappedUsers,
        groups: mappedGroups
      )
    } catch {
      throw V2MappingError.domainInvalid
    }

    let mappedSchedules = try schedules.map { try $0.domainValue() }
    let mappedBusyIntervals = try participantBusyIntervals.map {
      try $0.domainValue()
    }
    let mappedEvents = try events.map { try $0.domainValue() }
    let mappedSessions = try sessions.map { try $0.domainValue() }
    do {
      return try AppDomainSnapshot(
        catalog: catalog,
        schedules: mappedSchedules,
        participantBusyIntervals: mappedBusyIntervals,
        events: mappedEvents,
        schedulingSessions: mappedSessions
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedUserV2: Codable {
  let id: String
  let displayName: String
  let emailAddress: String
  let isVerified: Bool

  init(_ user: UserProfile) {
    id = CanonicalV2Scalar.uuid(user.id)
    displayName = user.displayName
    emailAddress = user.emailAddress
    isVerified = user.isVerified
  }

  func domainValue() throws -> UserProfile {
    let mappedID = try CanonicalV2Scalar.uuid(id)
    do {
      return try UserProfile(
        id: mappedID,
        displayName: displayName,
        emailAddress: emailAddress,
        isVerified: isVerified
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedGroupV2: Codable {
  let id: String
  let name: String
  let members: [PersistedGroupMemberV2]

  init(_ group: Group) {
    id = CanonicalV2Scalar.uuid(group.id)
    name = group.name
    members = group.members.map(PersistedGroupMemberV2.init)
  }

  func domainValue() throws -> Group {
    let mappedID = try CanonicalV2Scalar.uuid(id)
    let mappedMembers = try members.map { try $0.domainValue() }
    do {
      return try Group(
        id: mappedID,
        name: name,
        members: mappedMembers
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedGroupMemberV2: Codable {
  let userID: String
  let role: String

  init(_ member: GroupMember) {
    userID = CanonicalV2Scalar.uuid(member.userID)
    switch member.role {
    case .organizer:
      role = "organizer"
    case .member:
      role = "member"
    }
  }

  func domainValue() throws -> GroupMember {
    let mappedRole: GroupMemberRole
    switch role {
    case "organizer":
      mappedRole = .organizer
    case "member":
      mappedRole = .member
    default:
      throw V2MappingError.malformedRecord
    }
    return GroupMember(
      userID: try CanonicalV2Scalar.uuid(userID),
      role: mappedRole
    )
  }
}

private struct PersistedScheduleV2: Codable {
  let id: String
  let ownerID: String
  let title: String
  let start: String
  let end: String

  init(_ schedule: ScheduleBlock) throws {
    id = CanonicalV2Scalar.uuid(schedule.id)
    ownerID = CanonicalV2Scalar.uuid(schedule.ownerID)
    title = schedule.title
    start = try CanonicalV2Scalar.date(schedule.start)
    end = try CanonicalV2Scalar.date(schedule.end)
  }

  func domainValue() throws -> ScheduleBlock {
    let mappedID = try CanonicalV2Scalar.uuid(id)
    let mappedOwnerID = try CanonicalV2Scalar.uuid(ownerID)
    let mappedStart = try CanonicalV2Scalar.date(start)
    let mappedEnd = try CanonicalV2Scalar.date(end)
    do {
      return try ScheduleBlock(
        id: mappedID,
        ownerID: mappedOwnerID,
        title: title,
        start: mappedStart,
        end: mappedEnd
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedParticipantBusyIntervalsV2: Codable {
  let participantID: String
  let intervals: [PersistedBusyIntervalV2]

  init(_ record: ParticipantBusyIntervals) throws {
    participantID = CanonicalV2Scalar.uuid(record.participantID)
    intervals = try record.intervals.map(PersistedBusyIntervalV2.init)
  }

  func domainValue() throws -> ParticipantBusyIntervals {
    ParticipantBusyIntervals(
      participantID: try CanonicalV2Scalar.uuid(participantID),
      intervals: try intervals.map { try $0.domainValue() }
    )
  }
}

private struct PersistedBusyIntervalV2: Codable {
  let start: String
  let end: String

  init(_ interval: BusyInterval) throws {
    start = try CanonicalV2Scalar.date(interval.start)
    end = try CanonicalV2Scalar.date(interval.end)
  }

  func domainValue() throws -> BusyInterval {
    let mappedStart = try CanonicalV2Scalar.date(start)
    let mappedEnd = try CanonicalV2Scalar.date(end)
    do {
      return try BusyInterval(start: mappedStart, end: mappedEnd)
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedEventV2: Codable {
  let id: String
  let groupID: String
  let creatorID: String
  let lifecycle: String
  let title: String
  let location: String?
  let start: String
  let end: String
  let capacity: Int?
  let participants: [PersistedEventParticipantV2]
  let waitlist: [PersistedWaitlistEntryV2]

  init(_ event: Event) throws {
    id = CanonicalV2Scalar.uuid(event.id)
    groupID = CanonicalV2Scalar.uuid(event.groupID)
    creatorID = CanonicalV2Scalar.uuid(event.creatorID)
    switch event.lifecycle {
    case .active:
      lifecycle = "active"
    case .cancelled:
      lifecycle = "cancelled"
    }
    title = event.title
    location = event.location
    start = try CanonicalV2Scalar.date(event.start)
    end = try CanonicalV2Scalar.date(event.end)
    capacity = event.capacity
    participants = event.participants.map(PersistedEventParticipantV2.init)
    // Waitlist order is durable domain state. Never sort it in the mapper.
    waitlist = try event.waitlist.map(PersistedWaitlistEntryV2.init)
  }

  func domainValue() throws -> Event {
    let mappedID = try CanonicalV2Scalar.uuid(id)
    let mappedGroupID = try CanonicalV2Scalar.uuid(groupID)
    let mappedCreatorID = try CanonicalV2Scalar.uuid(creatorID)
    let mappedLifecycle: EventLifecycle
    switch lifecycle {
    case "active":
      mappedLifecycle = .active
    case "cancelled":
      mappedLifecycle = .cancelled
    default:
      throw V2MappingError.malformedRecord
    }
    let mappedStart = try CanonicalV2Scalar.date(start)
    let mappedEnd = try CanonicalV2Scalar.date(end)
    let mappedParticipants = try participants.map { try $0.domainValue() }
    let mappedWaitlist = try waitlist.map { try $0.domainValue() }
    do {
      return try Event(
        id: mappedID,
        groupID: mappedGroupID,
        creatorID: mappedCreatorID,
        lifecycle: mappedLifecycle,
        title: title,
        location: location,
        start: mappedStart,
        end: mappedEnd,
        capacity: capacity,
        participants: mappedParticipants,
        waitlist: mappedWaitlist
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedEventParticipantV2: Codable {
  let userID: String
  let status: String

  init(_ participant: EventParticipant) {
    userID = CanonicalV2Scalar.uuid(participant.userID)
    switch participant.status {
    case .attending:
      status = "attending"
    case .waitlisted:
      status = "waitlisted"
    }
  }

  func domainValue() throws -> EventParticipant {
    let mappedStatus: AttendanceStatus
    switch status {
    case "attending":
      mappedStatus = .attending
    case "waitlisted":
      mappedStatus = .waitlisted
    default:
      throw V2MappingError.malformedRecord
    }
    return EventParticipant(
      userID: try CanonicalV2Scalar.uuid(userID),
      status: mappedStatus
    )
  }
}

private struct PersistedWaitlistEntryV2: Codable {
  let participantID: String
  let requestedAt: String
  let status: String
  let offerExpiresAt: String?

  init(_ entry: WaitlistEntry) throws {
    participantID = CanonicalV2Scalar.uuid(entry.participantID)
    requestedAt = try CanonicalV2Scalar.date(entry.requestedAt)
    switch entry.status {
    case .requested:
      status = "requested"
      offerExpiresAt = nil
    case .approved:
      status = "approved"
      offerExpiresAt = nil
    case .offered(let expiresAt):
      status = "offered"
      offerExpiresAt = try CanonicalV2Scalar.date(expiresAt)
    }
  }

  func domainValue() throws -> WaitlistEntry {
    let mappedParticipantID = try CanonicalV2Scalar.uuid(participantID)
    let mappedRequestedAt = try CanonicalV2Scalar.date(requestedAt)
    let mappedStatus: WaitlistEntryStatus
    switch (status, offerExpiresAt) {
    case ("requested", nil):
      mappedStatus = .requested
    case ("approved", nil):
      mappedStatus = .approved
    case ("offered", .some(let rawExpiration)):
      mappedStatus = .offered(
        expiresAt: try CanonicalV2Scalar.date(rawExpiration)
      )
    case ("requested", .some), ("approved", .some), ("offered", nil):
      throw V2MappingError.malformedRecord
    default:
      throw V2MappingError.malformedRecord
    }
    return WaitlistEntry(
      participantID: mappedParticipantID,
      requestedAt: mappedRequestedAt,
      status: mappedStatus
    )
  }
}

private struct PersistedSchedulingSessionV2: Codable {
  let id: String
  let groupID: String
  let creatorID: String
  let title: String
  let status: String
  let confirmedEventID: String?
  let rescheduleOf: String?
  let durationMinutes: Int
  let attendancePolicy: String
  let targetParticipantIDs: [String]
  let searchStartDay: String
  let preset: String
  let latestCandidateEnd: String
  let rangeOverrides: [PersistedCandidateDayOverrideV2]
  let availabilityOverrides: [PersistedAvailabilityOverrideV2]
  let avoidancePresets: [String]
  let timeOrdering: String
  let capacity: Int?

  init(_ session: SchedulingSession) throws {
    id = CanonicalV2Scalar.uuid(session.id)
    groupID = CanonicalV2Scalar.uuid(session.groupID)
    creatorID = CanonicalV2Scalar.uuid(session.creatorID)
    title = session.title
    switch session.status {
    case .coordinating:
      status = "coordinating"
      confirmedEventID = nil
    case .confirmed(let eventID):
      status = "confirmed"
      confirmedEventID = CanonicalV2Scalar.uuid(eventID)
    case .cancelled:
      status = "cancelled"
      confirmedEventID = nil
    }
    rescheduleOf = session.rescheduleOf.map(CanonicalV2Scalar.uuid)
    durationMinutes = session.durationMinutes
    attendancePolicy = session.attendancePolicy.rawValue
    targetParticipantIDs = session.targetParticipantIDs.map(
      CanonicalV2Scalar.uuid
    )
    searchStartDay = try CanonicalV2Scalar.date(
      session.schedulingScope.searchStartDay
    )
    preset = session.schedulingScope.preset.rawValue
    latestCandidateEnd = try CanonicalV2Scalar.date(
      session.schedulingScope.latestCandidateEnd
    )
    rangeOverrides = try session.schedulingScope.rangeOverrides.map(
      PersistedCandidateDayOverrideV2.init
    )
    availabilityOverrides = try session.schedulingScope
      .availabilityOverrides.map(PersistedAvailabilityOverrideV2.init)
    avoidancePresets = session.avoidancePresets.map(\.rawValue).sorted()
    timeOrdering = session.timeOrdering.rawValue
    capacity = session.capacity
  }

  func domainValue() throws -> SchedulingSession {
    let mappedStatus: SchedulingSessionStatus
    switch (status, confirmedEventID) {
    case ("coordinating", nil):
      mappedStatus = .coordinating
    case ("confirmed", .some(let rawEventID)):
      mappedStatus = .confirmed(
        eventID: try CanonicalV2Scalar.uuid(rawEventID)
      )
    case ("cancelled", nil):
      mappedStatus = .cancelled
    case ("coordinating", .some), ("confirmed", nil),
      ("cancelled", .some):
      throw V2MappingError.malformedRecord
    default:
      throw V2MappingError.malformedRecord
    }
    guard
      let mappedAttendancePolicy = AttendancePolicy(
        rawValue: attendancePolicy
      ), let mappedPreset = EventSearchHorizonPreset(rawValue: preset),
      let mappedTimeOrdering = EventTimeOrdering(rawValue: timeOrdering)
    else {
      throw V2MappingError.malformedRecord
    }
    let mappedAvoidancePresets = try avoidancePresets.map { value in
      guard let preset = EventAvoidancePreset(rawValue: value) else {
        throw V2MappingError.malformedRecord
      }
      return preset
    }
    guard Set(mappedAvoidancePresets).count == mappedAvoidancePresets.count,
      mappedAvoidancePresets.map(\.rawValue).sorted() == avoidancePresets
    else {
      throw V2MappingError.malformedRecord
    }

    let scope = EventSchedulingScope(
      searchStartDay: try CanonicalV2Scalar.date(searchStartDay),
      preset: mappedPreset,
      latestCandidateEnd: try CanonicalV2Scalar.date(latestCandidateEnd),
      rangeOverrides: try rangeOverrides.map { try $0.domainValue() },
      availabilityOverrides: try availabilityOverrides.map {
        try $0.domainValue()
      }
    )
    do {
      return try SchedulingSession(
        id: try CanonicalV2Scalar.uuid(id),
        groupID: try CanonicalV2Scalar.uuid(groupID),
        creatorID: try CanonicalV2Scalar.uuid(creatorID),
        title: title,
        status: mappedStatus,
        rescheduleOf: try rescheduleOf.map(CanonicalV2Scalar.uuid),
        durationMinutes: durationMinutes,
        attendancePolicy: mappedAttendancePolicy,
        targetParticipantIDs: try targetParticipantIDs.map(
          CanonicalV2Scalar.uuid
        ),
        schedulingScope: scope,
        avoidancePresets: Set(mappedAvoidancePresets),
        timeOrdering: mappedTimeOrdering,
        capacity: capacity
      )
    } catch {
      throw V2MappingError.domainInvalid
    }
  }
}

private struct PersistedCandidateDayOverrideV2: Codable {
  let day: String
  let ranges: [PersistedCandidateRangeV2]

  init(_ override: EventCandidateDayOverride) throws {
    day = try CanonicalV2Scalar.date(override.day)
    ranges = try override.ranges.map(PersistedCandidateRangeV2.init)
  }

  func domainValue() throws -> EventCandidateDayOverride {
    EventCandidateDayOverride(
      day: try CanonicalV2Scalar.date(day),
      ranges: try ranges.map { try $0.domainValue() }
    )
  }
}

private struct PersistedCandidateRangeV2: Codable {
  let id: String
  let start: String
  let end: String

  init(_ range: EventCandidateRangeDraft) throws {
    id = CanonicalV2Scalar.uuid(range.id)
    start = try CanonicalV2Scalar.date(range.start)
    end = try CanonicalV2Scalar.date(range.end)
  }

  func domainValue() throws -> EventCandidateRangeDraft {
    EventCandidateRangeDraft(
      id: try CanonicalV2Scalar.uuid(id),
      start: try CanonicalV2Scalar.date(start),
      end: try CanonicalV2Scalar.date(end)
    )
  }
}

private struct PersistedAvailabilityOverrideV2: Codable {
  let cellStart: String
  let status: String

  init(_ override: EventAvailabilityOverride) throws {
    cellStart = try CanonicalV2Scalar.date(override.cellStart)
    status = override.status.rawValue
  }

  func domainValue() throws -> EventAvailabilityOverride {
    guard
      let mappedStatus = EventAvailabilityOverrideStatus(rawValue: status)
    else {
      throw V2MappingError.malformedRecord
    }
    return EventAvailabilityOverride(
      cellStart: try CanonicalV2Scalar.date(cellStart),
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
          FileProtectionType.completeUntilFirstUserAuthentication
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
    codec: any AppSnapshotCoding = AppSnapshotV2Codec(),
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
    case .unsupportedVersion(let version, let mismatch):
      return .unsupportedVersion(version, mismatch)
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

    guard data.count <= Self.maximumSnapshotByteCount else {
      throw AppSnapshotCommitError.oversizedSnapshot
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
    let contents =
      (try? FileManager.default.contentsOfDirectory(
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
  var schedulingSessionUUIDGenerator: UUIDGenerator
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
    eventUUIDGenerator: UUIDGenerator = .system(),
    schedulingSessionUUIDGenerator: UUIDGenerator = .system()
  ) {
    state = LocalAppStoreCandidate(
      snapshot: snapshot,
      scheduleUUIDGenerator: scheduleUUIDGenerator,
      eventUUIDGenerator: eventUUIDGenerator,
      schedulingSessionUUIDGenerator: schedulingSessionUUIDGenerator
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
      events: candidate.snapshot.events,
      schedulingSessions: candidate.snapshot.schedulingSessions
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

  func createBatch(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) async throws -> [ScheduleBlock] {
    try store.transaction { candidate in
      let repository = try Self.candidateRepository(
        snapshot: candidate.snapshot, uuidGenerator: candidate.scheduleUUIDGenerator
      )
      let created = try repository.createBatchSynchronously(inputs, actingUserID: actingUserID)
      try Self.copyState(from: repository, to: &candidate)
      return created
    }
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
      events: candidate.snapshot.events,
      schedulingSessions: candidate.snapshot.schedulingSessions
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
      let sessions = candidate.snapshot.schedulingSessions.map { session in
        guard session.status == .coordinating,
          session.rescheduleOf == eventID
        else {
          return session
        }
        return session.replacing(status: .cancelled)
      }
      try copyState(
        from: repository,
        to: &candidate,
        schedulingSessions: sessions
      )
      return event
    }
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let result = try repository.joinSynchronously(
        eventID: eventID,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return result
    }
  }

  @discardableResult
  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try store.transaction { candidate in
      let repository = try candidateRepository(candidate)
      let event = try repository.leaveSynchronously(
        eventID: eventID,
        actingUserID: actingUserID
      )
      try copyState(from: repository, to: &candidate)
      return event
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
      groups: candidate.snapshot.catalog.groups,
      events: candidate.snapshot.events,
      uuidGenerator: candidate.eventUUIDGenerator,
      clock: clock
    )
  }

  private func copyState(
    from repository: InMemoryEventRepository,
    to candidate: inout LocalAppStoreCandidate,
    schedulingSessions: [SchedulingSession]? = nil
  ) throws {
    let repositoryState = repository.persistentState()
    candidate.snapshot = try AppDomainSnapshot(
      catalog: candidate.snapshot.catalog,
      schedules: candidate.snapshot.schedules,
      participantBusyIntervals:
        candidate.snapshot.participantBusyIntervals,
      events: repositoryState.events,
      schedulingSessions:
        schedulingSessions ?? candidate.snapshot.schedulingSessions
    )
    candidate.eventUUIDGenerator = repositoryState.uuidGenerator
  }
}
