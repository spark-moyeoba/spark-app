import Foundation

struct EventCreationInput: Hashable, Sendable {
  let groupID: UUID
  let creatorID: UUID
  let title: String
  let start: Date
  let end: Date
  let capacity: Int
  let participantIDs: [UUID]
  let requiredParticipantIDs: Set<UUID>
}

struct EventDetailsUpdateInput: Hashable, Sendable {
  let title: String
  let capacity: Int
}

struct EventRescheduleInput: Hashable, Sendable {
  let start: Date
  let end: Date
}

struct EventSnapshot: Hashable, Sendable {
  let events: [Event]
}

enum AttendanceChangeResult: Hashable, Sendable {
  case updated
  case capacityFull
}

enum EventRepositoryError: Error, Equatable, Sendable {
  case permissionDenied
  case emptyTitle
  case invalidInterval
  case invalidCapacity
  case eventHasNoParticipants
  case duplicateParticipant(UUID)
  case creatorNotParticipant
  case eventHasNoRequiredParticipants
  case requiredParticipantNotFound(UUID)
  case creatorNotRequired
  case eventNotFound(UUID)
  case eventNotUpcoming(UUID)
  case eventCancelled(UUID)
  case eventCapacityExceeded
  case currentUserNotParticipant
  case duplicateEventID(UUID)
  case generatedEventIDCollision(UUID)
  case waitlistCancellationRequired
  case capacityAvailable
  case alreadyWaitlisted
  case invalidWaitlistSourceStatus(AttendanceStatus)
  case notWaitlisted
}

@MainActor
protocol EventRepository: AnyObject {
  func snapshot() async throws -> EventSnapshot

  @discardableResult
  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws
}

@MainActor
final class InMemoryEventRepository: EventRepository {
  private let currentUserID: UUID
  private var events: [Event]
  private var uuidGenerator: UUIDGenerator
  private let clock: AppClock

  init(
    currentUserID: UUID,
    events: [Event] = [],
    uuidGenerator: UUIDGenerator = .system(),
    clock: AppClock = .system()
  ) throws {
    var eventIDs: Set<UUID> = []
    for event in events {
      guard eventIDs.insert(event.id).inserted else {
        throw EventRepositoryError.duplicateEventID(event.id)
      }
    }

    self.currentUserID = currentUserID
    self.events = events
    self.uuidGenerator = uuidGenerator
    self.clock = clock
  }

  func snapshot() async throws -> EventSnapshot {
    EventSnapshot(events: sortedEvents())
  }

  @discardableResult
  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    try authorize(actingUserID)
    guard input.creatorID == actingUserID else {
      throw EventRepositoryError.permissionDenied
    }
    try Self.validate(input)

    let id = try uuidGenerator.next()
    guard !events.contains(where: { $0.id == id }) else {
      throw EventRepositoryError.generatedEventIDCollision(id)
    }
    let participants = input.participantIDs.map { participantID in
      EventParticipant(
        userID: participantID,
        status: participantID == input.creatorID ? .attending : .pending
      )
    }
    let event = try Event(
      id: id,
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      start: input.start,
      end: input.end,
      capacity: input.capacity,
      participants: participants,
      requiredParticipantIDs: input.requiredParticipantIDs
    )
    events.append(event)
    return event
  }

  @discardableResult
  func updateDetails(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) async throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    try requireActive(event)
    try requireUpcoming(event, at: clock.now())
    try Self.validate(input, attendingCount: event.attendingCount)

    guard event.title != input.title || event.capacity != input.capacity else {
      return event
    }

    let updatedEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: input.title,
      start: event.start,
      end: event.end,
      capacity: input.capacity,
      participants: event.participants,
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: event.waitlist
    )
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    try requireActive(event)
    let now = clock.now()
    try requireUpcoming(event, at: now)
    try Self.validate(input)
    guard input.start >= now else {
      throw EventRepositoryError.eventNotUpcoming(event.id)
    }

    guard event.start != input.start || event.end != input.end else {
      return event
    }

    let participants = event.participants.map { participant in
      EventParticipant(
        userID: participant.userID,
        status: participant.userID == event.creatorID ? .attending : .pending
      )
    }
    let updatedEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      start: input.start,
      end: input.end,
      capacity: event.capacity,
      participants: participants,
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: []
    )
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func cancel(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    guard event.lifecycle == .active else {
      return event
    }
    try requireUpcoming(event, at: clock.now())

    let participants = event.participants.map { participant in
      guard participant.status == .waitlisted else { return participant }
      return EventParticipant(userID: participant.userID, status: .pending)
    }
    let cancelledEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: .cancelled,
      title: event.title,
      start: event.start,
      end: event.end,
      capacity: event.capacity,
      participants: participants,
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: []
    )
    events[index] = cancelledEvent
    return cancelledEvent
  }

  func respond(
    to eventID: UUID,
    with response: AttendanceResponse,
    actingUserID: UUID
  ) async throws -> AttendanceChangeResult {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    guard let participant = event.participant(withID: currentUserID) else {
      throw EventRepositoryError.currentUserNotParticipant
    }
    guard participant.status != .waitlisted else {
      throw EventRepositoryError.waitlistCancellationRequired
    }

    if response == .attending,
      participant.status != .attending,
      event.isAtCapacity
    {
      return .capacityFull
    }

    let updatedEvent = try replacingCurrentUser(
      in: event,
      status: response.status,
      waitlist: event.waitlist
    )
    events[index] = updatedEvent
    return .updated
  }

  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    guard let participant = event.participant(withID: currentUserID) else {
      throw EventRepositoryError.currentUserNotParticipant
    }

    if participant.status == .waitlisted {
      throw EventRepositoryError.alreadyWaitlisted
    }
    guard participant.status != .attending else {
      throw EventRepositoryError.invalidWaitlistSourceStatus(
        participant.status
      )
    }
    guard event.isAtCapacity else {
      throw EventRepositoryError.capacityAvailable
    }

    let updatedEvent = try replacingCurrentUser(
      in: event,
      status: .waitlisted,
      waitlist: event.waitlist + [
        WaitlistEntry(participantID: currentUserID),
      ]
    )
    events[index] = updatedEvent
  }

  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    guard let participant = event.participant(withID: currentUserID) else {
      throw EventRepositoryError.currentUserNotParticipant
    }
    guard participant.status == .waitlisted else {
      throw EventRepositoryError.notWaitlisted
    }

    let updatedEvent = try replacingCurrentUser(
      in: event,
      status: .pending,
      waitlist: event.waitlist.filter {
        $0.participantID != currentUserID
      }
    )
    events[index] = updatedEvent
  }

  private func authorize(_ actingUserID: UUID) throws {
    guard actingUserID == currentUserID else {
      throw EventRepositoryError.permissionDenied
    }
  }

  private func eventIndex(for eventID: UUID) throws -> Int {
    guard let index = events.firstIndex(where: { $0.id == eventID }) else {
      throw EventRepositoryError.eventNotFound(eventID)
    }
    return index
  }

  private func authorizeCreator(
    of event: Event,
    actingUserID: UUID
  ) throws {
    guard event.creatorID == actingUserID else {
      throw EventRepositoryError.permissionDenied
    }
  }

  private func requireActive(_ event: Event) throws {
    guard event.lifecycle == .active else {
      throw EventRepositoryError.eventCancelled(event.id)
    }
  }

  private func requireUpcoming(_ event: Event, at now: Date) throws {
    guard event.start >= now else {
      throw EventRepositoryError.eventNotUpcoming(event.id)
    }
  }

  private func replacingCurrentUser(
    in event: Event,
    status: AttendanceStatus,
    waitlist: [WaitlistEntry]
  ) throws -> Event {
    let participants = event.participants.map { participant in
      guard participant.userID == currentUserID else {
        return participant
      }
      return EventParticipant(userID: participant.userID, status: status)
    }

    return try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      start: event.start,
      end: event.end,
      capacity: event.capacity,
      participants: participants,
      requiredParticipantIDs: event.requiredParticipantIDs,
      waitlist: waitlist
    )
  }

  private func sortedEvents() -> [Event] {
    events.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      if $0.end != $1.end {
        return $0.end < $1.end
      }
      return $0.id.uuidString < $1.id.uuidString
    }
  }

  private static func validate(_ input: EventCreationInput) throws {
    guard !input.title.trimmingCharacters(
      in: .whitespacesAndNewlines
    ).isEmpty else {
      throw EventRepositoryError.emptyTitle
    }
    guard input.start.timeIntervalSinceReferenceDate.isFinite,
      input.end.timeIntervalSinceReferenceDate.isFinite,
      input.start < input.end
    else {
      throw EventRepositoryError.invalidInterval
    }
    guard input.capacity > 0 else {
      throw EventRepositoryError.invalidCapacity
    }
    guard !input.participantIDs.isEmpty else {
      throw EventRepositoryError.eventHasNoParticipants
    }

    var participantIDs: Set<UUID> = []
    for participantID in input.participantIDs {
      guard participantIDs.insert(participantID).inserted else {
        throw EventRepositoryError.duplicateParticipant(participantID)
      }
    }
    guard participantIDs.contains(input.creatorID) else {
      throw EventRepositoryError.creatorNotParticipant
    }
    guard !input.requiredParticipantIDs.isEmpty else {
      throw EventRepositoryError.eventHasNoRequiredParticipants
    }
    for requiredParticipantID in input.requiredParticipantIDs.sorted(
      by: { $0.uuidString < $1.uuidString }
    ) {
      guard participantIDs.contains(requiredParticipantID) else {
        throw EventRepositoryError.requiredParticipantNotFound(
          requiredParticipantID
        )
      }
    }
    guard input.requiredParticipantIDs.contains(input.creatorID) else {
      throw EventRepositoryError.creatorNotRequired
    }
  }

  private static func validate(
    _ input: EventDetailsUpdateInput,
    attendingCount: Int
  ) throws {
    guard !input.title.trimmingCharacters(
      in: .whitespacesAndNewlines
    ).isEmpty else {
      throw EventRepositoryError.emptyTitle
    }
    guard input.capacity > 0 else {
      throw EventRepositoryError.invalidCapacity
    }
    guard input.capacity >= attendingCount else {
      throw EventRepositoryError.eventCapacityExceeded
    }
  }

  private static func validate(_ input: EventRescheduleInput) throws {
    guard input.start.timeIntervalSinceReferenceDate.isFinite,
      input.end.timeIntervalSinceReferenceDate.isFinite,
      input.start < input.end
    else {
      throw EventRepositoryError.invalidInterval
    }
  }
}
