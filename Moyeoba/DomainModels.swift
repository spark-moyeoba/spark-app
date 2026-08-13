import Foundation

enum DomainValidationError: Error, Equatable, Sendable {
  case emptyDisplayName
  case emptyEmailAddress
  case emptyGroupName
  case groupHasNoMembers
  case groupHasNoOrganizer
  case duplicateGroupMember(UUID)
  case emptyScheduleTitle
  case invalidScheduleInterval
  case emptyEventTitle
  case invalidEventInterval
  case invalidEventCapacity
  case eventHasNoParticipants
  case duplicateEventParticipant(UUID)
  case creatorNotParticipant
  case eventHasNoRequiredParticipants
  case requiredParticipantNotFound(UUID)
  case creatorNotRequired
  case eventCapacityExceeded
  case waitlistParticipantNotFound(UUID)
  case duplicateWaitlistEntry(UUID)
  case waitlistStatusMismatch(UUID)
  case invalidWaitlistRequestedAt(UUID)
  case invalidWaitlistOfferExpiration(UUID)
  case waitlistEntriesOutOfOrder
  case eventCapacityReservationsExceeded
  case cancelledEventHasWaitlist
  case cancelledEventHasWaitlistedParticipant(UUID)
}

struct UserProfile: Identifiable, Hashable, Sendable {
  let id: UUID
  let displayName: String
  let emailAddress: String
  let isVerified: Bool

  init(
    id: UUID,
    displayName: String,
    emailAddress: String,
    isVerified: Bool
  ) throws {
    guard !displayName.isBlank else {
      throw DomainValidationError.emptyDisplayName
    }
    guard !emailAddress.isBlank else {
      throw DomainValidationError.emptyEmailAddress
    }

    self.id = id
    self.displayName = displayName
    self.emailAddress = emailAddress
    self.isVerified = isVerified
  }
}

enum GroupMemberRole: Hashable, Sendable {
  case organizer
  case member
}

struct GroupMember: Hashable, Sendable {
  let userID: UUID
  let role: GroupMemberRole
}

struct Group: Identifiable, Hashable, Sendable {
  let id: UUID
  let name: String
  let members: [GroupMember]

  var memberIDs: [UUID] {
    members.map(\.userID)
  }

  init(id: UUID, name: String, members: [GroupMember]) throws {
    guard !name.isBlank else {
      throw DomainValidationError.emptyGroupName
    }
    guard !members.isEmpty else {
      throw DomainValidationError.groupHasNoMembers
    }
    guard members.contains(where: { $0.role == .organizer }) else {
      throw DomainValidationError.groupHasNoOrganizer
    }

    var uniqueMemberIDs: Set<UUID> = []
    for member in members {
      guard uniqueMemberIDs.insert(member.userID).inserted else {
        throw DomainValidationError.duplicateGroupMember(member.userID)
      }
    }

    self.id = id
    self.name = name
    self.members = members
  }

  func role(of userID: UUID) -> GroupMemberRole? {
    members.first(where: { $0.userID == userID })?.role
  }
}

struct BusyInterval: Hashable, Sendable {
  let start: Date
  let end: Date

  init(start: Date, end: Date) throws {
    guard Self.isValid(start: start, end: end) else {
      throw DomainValidationError.invalidScheduleInterval
    }
    self.start = start
    self.end = end
  }

  private static func isValid(start: Date, end: Date) -> Bool {
    start.timeIntervalSinceReferenceDate.isFinite
      && end.timeIntervalSinceReferenceDate.isFinite
      && start < end
  }
}

struct ParticipantBusyIntervals: Hashable, Sendable {
  let participantID: UUID
  let intervals: [BusyInterval]
}

struct ScheduleBlock: Identifiable, Hashable, Sendable {
  let id: UUID
  let ownerID: UUID
  let title: String
  let start: Date
  let end: Date

  init(
    id: UUID,
    ownerID: UUID,
    title: String,
    start: Date,
    end: Date
  ) throws {
    guard !title.isBlank else {
      throw DomainValidationError.emptyScheduleTitle
    }
    guard start.timeIntervalSinceReferenceDate.isFinite,
      end.timeIntervalSinceReferenceDate.isFinite,
      start < end
    else {
      throw DomainValidationError.invalidScheduleInterval
    }

    self.id = id
    self.ownerID = ownerID
    self.title = title
    self.start = start
    self.end = end
  }

  var busyInterval: BusyInterval {
    // A ScheduleBlock cannot be constructed with an invalid interval.
    try! BusyInterval(start: start, end: end)
  }
}

enum AttendanceStatus: Hashable, Sendable {
  case pending
  case attending
  case declined
  case maybe
  case waitlisted
}

enum AttendanceResponse: Hashable, Sendable {
  case attending
  case declined
  case maybe

  var status: AttendanceStatus {
    switch self {
    case .attending:
      .attending
    case .declined:
      .declined
    case .maybe:
      .maybe
    }
  }
}

struct EventParticipant: Identifiable, Hashable, Sendable {
  let userID: UUID
  let status: AttendanceStatus

  var id: UUID { userID }
}

enum WaitlistEntryStatus: Hashable, Sendable {
  case requested
  case approved
  case offered(expiresAt: Date)

  var offerExpiresAt: Date? {
    guard case .offered(let expiresAt) = self else { return nil }
    return expiresAt
  }

  var isOffered: Bool {
    if case .offered = self { return true }
    return false
  }
}

struct WaitlistEntry: Hashable, Sendable {
  let participantID: UUID
  let requestedAt: Date
  let status: WaitlistEntryStatus

  init(
    participantID: UUID,
    requestedAt: Date,
    status: WaitlistEntryStatus = .requested
  ) {
    self.participantID = participantID
    self.requestedAt = requestedAt
    self.status = status
  }
}

enum EventLifecycle: Hashable, Sendable {
  case active
  case cancelled
}

struct Event: Identifiable, Hashable, Sendable {
  let id: UUID
  let groupID: UUID
  let creatorID: UUID
  let lifecycle: EventLifecycle
  let title: String
  let start: Date
  let end: Date
  let capacity: Int
  let participants: [EventParticipant]
  let requiredParticipantIDs: Set<UUID>
  let waitlist: [WaitlistEntry]

  init(
    id: UUID,
    groupID: UUID,
    creatorID: UUID,
    lifecycle: EventLifecycle = .active,
    title: String,
    start: Date,
    end: Date,
    capacity: Int,
    participants: [EventParticipant],
    requiredParticipantIDs: Set<UUID>,
    waitlist: [WaitlistEntry] = []
  ) throws {
    guard !title.isBlank else {
      throw DomainValidationError.emptyEventTitle
    }
    guard start.timeIntervalSinceReferenceDate.isFinite,
      end.timeIntervalSinceReferenceDate.isFinite,
      start < end
    else {
      throw DomainValidationError.invalidEventInterval
    }
    guard capacity > 0 else {
      throw DomainValidationError.invalidEventCapacity
    }
    guard !participants.isEmpty else {
      throw DomainValidationError.eventHasNoParticipants
    }

    var participantsByID: [UUID: EventParticipant] = [:]
    for participant in participants {
      guard participantsByID.updateValue(
        participant,
        forKey: participant.userID
      ) == nil else {
        throw DomainValidationError.duplicateEventParticipant(
          participant.userID
        )
      }
    }
    guard participantsByID[creatorID] != nil else {
      throw DomainValidationError.creatorNotParticipant
    }
    guard !requiredParticipantIDs.isEmpty else {
      throw DomainValidationError.eventHasNoRequiredParticipants
    }
    for requiredParticipantID in requiredParticipantIDs.sorted(
      by: { $0.uuidString < $1.uuidString }
    ) {
      guard participantsByID[requiredParticipantID] != nil else {
        throw DomainValidationError.requiredParticipantNotFound(
          requiredParticipantID
        )
      }
    }
    guard requiredParticipantIDs.contains(creatorID) else {
      throw DomainValidationError.creatorNotRequired
    }
    guard participants.count(where: { $0.status == .attending }) <= capacity
    else {
      throw DomainValidationError.eventCapacityExceeded
    }

    if lifecycle == .cancelled {
      guard waitlist.isEmpty else {
        throw DomainValidationError.cancelledEventHasWaitlist
      }
      if let waitlistedParticipant = participants.first(where: {
        $0.status == .waitlisted
      }) {
        throw DomainValidationError.cancelledEventHasWaitlistedParticipant(
          waitlistedParticipant.userID
        )
      }
    }

    var waitlistParticipantIDs: Set<UUID> = []
    for entry in waitlist {
      guard participantsByID[entry.participantID] != nil else {
        throw DomainValidationError.waitlistParticipantNotFound(
          entry.participantID
        )
      }
      guard waitlistParticipantIDs.insert(entry.participantID).inserted else {
        throw DomainValidationError.duplicateWaitlistEntry(
          entry.participantID
        )
      }
      guard entry.requestedAt.timeIntervalSinceReferenceDate.isFinite else {
        throw DomainValidationError.invalidWaitlistRequestedAt(
          entry.participantID
        )
      }
      if case .offered(let expiresAt) = entry.status {
        guard expiresAt.timeIntervalSinceReferenceDate.isFinite,
          expiresAt > entry.requestedAt
        else {
          throw DomainValidationError.invalidWaitlistOfferExpiration(
            entry.participantID
          )
        }
      }
    }

    let orderedWaitlist = waitlist.sorted(by: Self.waitlistOrder)
    guard orderedWaitlist == waitlist else {
      throw DomainValidationError.waitlistEntriesOutOfOrder
    }

    for participant in participants {
      let hasWaitlistEntry = waitlistParticipantIDs.contains(
        participant.userID
      )
      guard (participant.status == .waitlisted) == hasWaitlistEntry else {
        throw DomainValidationError.waitlistStatusMismatch(
          participant.userID
        )
      }
    }

    let activeOfferCount = waitlist.count(where: { $0.status.isOffered })
    guard participants.count(where: { $0.status == .attending })
      + activeOfferCount <= capacity
    else {
      throw DomainValidationError.eventCapacityReservationsExceeded
    }

    self.id = id
    self.groupID = groupID
    self.creatorID = creatorID
    self.lifecycle = lifecycle
    self.title = title
    self.start = start
    self.end = end
    self.capacity = capacity
    self.participants = participants
    self.requiredParticipantIDs = requiredParticipantIDs
    self.waitlist = waitlist
  }

  var attendingCount: Int {
    participants.count(where: { $0.status == .attending })
  }

  var activeOfferCount: Int {
    waitlist.count(where: { $0.status.isOffered })
  }

  var reservedSeatCount: Int {
    attendingCount + activeOfferCount
  }

  var availableSeatCount: Int {
    max(0, capacity - reservedSeatCount)
  }

  var isAtCapacity: Bool {
    reservedSeatCount >= capacity
  }

  func participant(withID userID: UUID) -> EventParticipant? {
    participants.first(where: { $0.userID == userID })
  }

  func waitlistEntry(for participantID: UUID) -> WaitlistEntry? {
    waitlist.first(where: { $0.participantID == participantID })
  }

  static func waitlistOrder(
    _ lhs: WaitlistEntry,
    _ rhs: WaitlistEntry
  ) -> Bool {
    if lhs.requestedAt != rhs.requestedAt {
      return lhs.requestedAt < rhs.requestedAt
    }
    return lhs.participantID.uuidString < rhs.participantID.uuidString
  }
}

private extension String {
  var isBlank: Bool {
    trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}
