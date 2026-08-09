import Foundation

enum DomainValidationError: Error, Equatable, Sendable {
  case emptyDisplayName
  case emptyEmailAddress
  case emptyGroupName
  case groupHasNoMembers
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

struct Group: Identifiable, Hashable, Sendable {
  let id: UUID
  let name: String
  let memberIDs: [UUID]

  init(id: UUID, name: String, memberIDs: [UUID]) throws {
    guard !name.isBlank else {
      throw DomainValidationError.emptyGroupName
    }
    guard !memberIDs.isEmpty else {
      throw DomainValidationError.groupHasNoMembers
    }

    var uniqueMemberIDs: Set<UUID> = []
    for memberID in memberIDs {
      guard uniqueMemberIDs.insert(memberID).inserted else {
        throw DomainValidationError.duplicateGroupMember(memberID)
      }
    }

    self.id = id
    self.name = name
    self.memberIDs = memberIDs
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

struct WaitlistEntry: Hashable, Sendable {
  let participantID: UUID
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

  var isAtCapacity: Bool {
    attendingCount >= capacity
  }

  func participant(withID userID: UUID) -> EventParticipant? {
    participants.first(where: { $0.userID == userID })
  }
}

private extension String {
  var isBlank: Bool {
    trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
  }
}
