import Foundation

struct EventCreationInput: Hashable, Sendable {
  let groupID: UUID
  let creatorID: UUID
  let title: String
  let location: String?
  let start: Date
  let end: Date
  let capacity: Int?
}

struct EventDetailsUpdateInput: Hashable, Sendable {
  let title: String
  let location: String?
  let capacity: Int?
}

struct EventRescheduleInput: Hashable, Sendable {
  let start: Date
  let end: Date
}

struct EventSnapshot: Hashable, Sendable {
  let events: [Event]
}

enum EventJoinResult: Hashable, Sendable {
  case joined(Event)
  case capacityFull(Event)

  var event: Event {
    switch self {
    case .joined(let event), .capacityFull(let event):
      event
    }
  }
}

enum WaitlistReviewDecision: Hashable, Sendable {
  case approve
  case reject
}

enum WaitlistOfferResponse: Hashable, Sendable {
  case accept
  case decline
}

enum WaitlistOfferResolution: Hashable, Sendable {
  case accepted
  case declined
  case expired
}

struct WaitlistOfferResponseResult: Hashable, Sendable {
  let resolution: WaitlistOfferResolution
  let event: Event
}

enum EventRepositoryError: Error, Equatable, Sendable {
  case permissionDenied
  case emptyTitle
  case invalidInterval
  case startInPast
  case invalidCapacity
  case duplicateGroupID(UUID)
  case groupNotFound(UUID)
  case currentUserNotGroupMember(UUID)
  case eventCreatorNotGroupMember(eventID: UUID, creatorID: UUID)
  case participantNotGroupMember(eventID: UUID, participantID: UUID)
  case eventNotFound(UUID)
  case eventNotUpcoming(UUID)
  case eventEnded(UUID)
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
  case waitlistEntryNotFound(UUID)
  case waitlistOfferNotAvailable
}

struct InMemoryEventRepositoryState: Sendable {
  let events: [Event]
  let uuidGenerator: UUIDGenerator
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

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult

  @discardableResult
  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event

  @discardableResult
  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult
}

@MainActor
final class InMemoryEventRepository: EventRepository {
  private let currentUserID: UUID
  private let groupsByID: [UUID: Group]
  private var events: [Event]
  private var uuidGenerator: UUIDGenerator
  private let clock: AppClock

  init(
    currentUserID: UUID,
    groups: [Group],
    events: [Event] = [],
    uuidGenerator: UUIDGenerator = .system(),
    clock: AppClock = .system()
  ) throws {
    var groupsByID: [UUID: Group] = [:]
    for group in groups {
      guard groupsByID.updateValue(group, forKey: group.id) == nil else {
        throw EventRepositoryError.duplicateGroupID(group.id)
      }
    }
    var eventIDs: Set<UUID> = []
    for event in events {
      guard eventIDs.insert(event.id).inserted else {
        throw EventRepositoryError.duplicateEventID(event.id)
      }
      guard let group = groupsByID[event.groupID] else {
        throw EventRepositoryError.groupNotFound(event.groupID)
      }
      guard group.memberIDs.contains(event.creatorID) else {
        throw EventRepositoryError.eventCreatorNotGroupMember(
          eventID: event.id,
          creatorID: event.creatorID
        )
      }
      if let participant = event.participants.first(where: {
        !group.memberIDs.contains($0.userID)
      }) {
        throw EventRepositoryError.participantNotGroupMember(
          eventID: event.id,
          participantID: participant.userID
        )
      }
    }

    self.currentUserID = currentUserID
    self.groupsByID = groupsByID
    self.events = events
    self.uuidGenerator = uuidGenerator
    self.clock = clock
  }

  func snapshot() async throws -> EventSnapshot {
    try snapshotSynchronously()
  }

  func snapshotSynchronously() throws -> EventSnapshot {
    let now = clock.now()
    let reconciledEvents = try events.map { event in
      try Self.reconcileWaitlist(in: event, at: now)
    }
    events = reconciledEvents
    return EventSnapshot(events: sortedEvents())
  }

  @discardableResult
  func create(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) async throws -> Event {
    try createSynchronously(input, actingUserID: actingUserID)
  }

  func createSynchronously(
    _ input: EventCreationInput,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    guard input.creatorID == actingUserID else {
      throw EventRepositoryError.permissionDenied
    }
    try Self.validate(input)
    guard let group = groupsByID[input.groupID] else {
      throw EventRepositoryError.groupNotFound(input.groupID)
    }
    guard group.memberIDs.contains(actingUserID) else {
      throw EventRepositoryError.currentUserNotGroupMember(input.groupID)
    }
    guard input.start >= clock.now() else {
      throw EventRepositoryError.startInPast
    }

    let id = try uuidGenerator.next()
    guard !events.contains(where: { $0.id == id }) else {
      throw EventRepositoryError.generatedEventIDCollision(id)
    }
    let event = try Event(
      id: id,
      groupID: input.groupID,
      creatorID: input.creatorID,
      title: input.title,
      location: input.location,
      start: input.start,
      end: input.end,
      capacity: input.capacity,
      participants: [
        EventParticipant(userID: input.creatorID, status: .attending)
      ]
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
    try updateDetailsSynchronously(
      for: eventID,
      with: input,
      actingUserID: actingUserID
    )
  }

  func updateDetailsSynchronously(
    for eventID: UUID,
    with input: EventDetailsUpdateInput,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    try requireActive(event)
    let now = clock.now()
    try requireUpcoming(event, at: now)
    try Self.validate(input)

    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      if let capacity = input.capacity {
        guard capacity >= reconciledEvent.reservedSeatCount else {
          throw EventRepositoryError.eventCapacityExceeded
        }
        return try Self.replacingState(
          in: reconciledEvent,
          title: input.title,
          location: .some(input.location),
          capacity: .some(capacity)
        )
      }

      let participants = reconciledEvent.participants.map { participant in
        guard participant.status == .waitlisted else { return participant }
        return EventParticipant(
          userID: participant.userID,
          status: .attending
        )
      }
      return try Self.replacingState(
        in: reconciledEvent,
        title: input.title,
        location: .some(input.location),
        capacity: .some(nil),
        participants: participants,
        waitlist: []
      )
    }
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func reschedule(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) async throws -> Event {
    try rescheduleSynchronously(
      eventID: eventID,
      to: input,
      actingUserID: actingUserID
    )
  }

  func rescheduleSynchronously(
    eventID: UUID,
    to input: EventRescheduleInput,
    actingUserID: UUID
  ) throws -> Event {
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

    let participants = event.participants.filter { $0.status == .attending }
    let updatedEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: event.title,
      location: event.location,
      start: input.start,
      end: input.end,
      capacity: event.capacity,
      participants: participants,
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
    try cancelSynchronously(
      eventID: eventID,
      actingUserID: actingUserID
    )
  }

  func cancelSynchronously(
    eventID: UUID,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    guard event.lifecycle == .active else {
      return event
    }
    try requireUpcoming(event, at: clock.now())

    let participants = event.participants.filter { $0.status == .attending }
    let cancelledEvent = try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: .cancelled,
      title: event.title,
      location: event.location,
      start: event.start,
      end: event.end,
      capacity: event.capacity,
      participants: participants,
      waitlist: []
    )
    events[index] = cancelledEvent
    return cancelledEvent
  }

  func join(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> EventJoinResult {
    try joinSynchronously(
      eventID: eventID,
      actingUserID: actingUserID
    )
  }

  func joinSynchronously(
    eventID: UUID,
    actingUserID: UUID
  ) throws -> EventJoinResult {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    try requireGroupMembership(of: event, actingUserID: actingUserID)
    let now = clock.now()
    try requireNotEnded(event, at: now)
    var joined = true
    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      if let participant = reconciledEvent.participant(withID: actingUserID) {
        guard participant.status != .waitlisted else {
          throw EventRepositoryError.waitlistCancellationRequired
        }
        return reconciledEvent
      }

      guard !reconciledEvent.isAtCapacity else {
        joined = false
        return reconciledEvent
      }

      return try Self.replacingState(
        in: reconciledEvent,
        participants: reconciledEvent.participants + [
          EventParticipant(userID: actingUserID, status: .attending)
        ]
      )
    }
    events[index] = updatedEvent
    return joined ? .joined(updatedEvent) : .capacityFull(updatedEvent)
  }

  @discardableResult
  func leave(
    eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try leaveSynchronously(
      eventID: eventID,
      actingUserID: actingUserID
    )
  }

  func leaveSynchronously(
    eventID: UUID,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    try requireGroupMembership(of: event, actingUserID: actingUserID)
    let now = clock.now()
    try requireNotEnded(event, at: now)
    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      guard
        let participant = reconciledEvent.participant(
          withID: actingUserID
        )
      else {
        return reconciledEvent
      }
      guard participant.status != .waitlisted else {
        throw EventRepositoryError.waitlistCancellationRequired
      }
      return try Self.removingParticipant(
        from: reconciledEvent,
        participantID: actingUserID,
        waitlist: reconciledEvent.waitlist
      )
    }
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func joinWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try joinWaitlistSynchronously(
      for: eventID,
      actingUserID: actingUserID
    )
  }

  func joinWaitlistSynchronously(
    for eventID: UUID,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    try requireGroupMembership(of: event, actingUserID: actingUserID)
    let now = clock.now()
    try requireNotEnded(event, at: now)
    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      if let participant = reconciledEvent.participant(withID: actingUserID) {
        if participant.status == .waitlisted {
          throw EventRepositoryError.alreadyWaitlisted
        }
        throw EventRepositoryError.invalidWaitlistSourceStatus(
          participant.status
        )
      }
      guard reconciledEvent.isAtCapacity else {
        throw EventRepositoryError.capacityAvailable
      }

      let entry = WaitlistEntry(
        participantID: actingUserID,
        requestedAt: now
      )
      let waitlist = (reconciledEvent.waitlist + [entry]).sorted(
        by: Event.waitlistOrder
      )
      return try Self.replacingState(
        in: reconciledEvent,
        participants: reconciledEvent.participants + [
          EventParticipant(userID: actingUserID, status: .waitlisted)
        ],
        waitlist: waitlist
      )
    }
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func leaveWaitlist(
    for eventID: UUID,
    actingUserID: UUID
  ) async throws -> Event {
    try leaveWaitlistSynchronously(
      for: eventID,
      actingUserID: actingUserID
    )
  }

  func leaveWaitlistSynchronously(
    for eventID: UUID,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    try requireGroupMembership(of: event, actingUserID: actingUserID)
    let now = clock.now()
    try requireNotEnded(event, at: now)
    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      guard
        let participant = reconciledEvent.participant(
          withID: actingUserID
        )
      else {
        throw EventRepositoryError.currentUserNotParticipant
      }
      guard participant.status == .waitlisted else {
        throw EventRepositoryError.notWaitlisted
      }

      return try Self.removingParticipant(
        from: reconciledEvent,
        participantID: actingUserID,
        waitlist: reconciledEvent.waitlist.filter {
          $0.participantID != actingUserID
        }
      )
    }
    events[index] = updatedEvent
    return updatedEvent
  }

  @discardableResult
  func reviewWaitlist(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) async throws -> Event {
    try reviewWaitlistSynchronously(
      for: eventID,
      participantID: participantID,
      decision: decision,
      actingUserID: actingUserID
    )
  }

  func reviewWaitlistSynchronously(
    for eventID: UUID,
    participantID: UUID,
    decision: WaitlistReviewDecision,
    actingUserID: UUID
  ) throws -> Event {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try authorizeCreator(of: event, actingUserID: actingUserID)
    try requireActive(event)
    let now = clock.now()
    try requireNotEnded(event, at: now)

    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      guard reconciledEvent.participant(withID: participantID) != nil else {
        throw EventRepositoryError.currentUserNotParticipant
      }
      guard
        let entry = reconciledEvent.waitlistEntry(
          for: participantID
        )
      else {
        if decision == .reject {
          return reconciledEvent
        }
        throw EventRepositoryError.waitlistEntryNotFound(participantID)
      }

      switch decision {
      case .approve:
        guard entry.status == .requested else {
          return reconciledEvent
        }
        let waitlist = reconciledEvent.waitlist.map { candidate in
          guard candidate.participantID == participantID else {
            return candidate
          }
          return WaitlistEntry(
            participantID: candidate.participantID,
            requestedAt: candidate.requestedAt,
            status: .approved
          )
        }
        return try Self.replacingState(
          in: reconciledEvent,
          waitlist: waitlist
        )
      case .reject:
        return try Self.removingParticipant(
          from: reconciledEvent,
          participantID: participantID,
          waitlist: reconciledEvent.waitlist.filter {
            $0.participantID != participantID
          }
        )
      }
    }
    events[index] = updatedEvent
    return updatedEvent
  }

  func respondToWaitlistOffer(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) async throws -> WaitlistOfferResponseResult {
    try respondToWaitlistOfferSynchronously(
      for: eventID,
      with: response,
      actingUserID: actingUserID
    )
  }

  func respondToWaitlistOfferSynchronously(
    for eventID: UUID,
    with response: WaitlistOfferResponse,
    actingUserID: UUID
  ) throws -> WaitlistOfferResponseResult {
    try authorize(actingUserID)
    let index = try eventIndex(for: eventID)
    let event = events[index]
    try requireActive(event)
    try requireGroupMembership(of: event, actingUserID: actingUserID)
    let now = clock.now()
    try requireNotEnded(event, at: now)
    let originalEntry = event.waitlistEntry(for: actingUserID)
    var resolution: WaitlistOfferResolution?

    let updatedEvent = try Self.applyingWaitlistLifecycle(
      to: event,
      at: now
    ) { reconciledEvent in
      if case .offered(let expiresAt) = originalEntry?.status,
        now >= expiresAt
      {
        resolution = .expired
        return reconciledEvent
      }

      guard
        let entry = reconciledEvent.waitlistEntry(
          for: actingUserID
        ), case .offered = entry.status
      else {
        if response == .accept,
          reconciledEvent.participant(withID: actingUserID)?.status
            == .attending
        {
          resolution = .accepted
          return reconciledEvent
        }
        throw EventRepositoryError.waitlistOfferNotAvailable
      }

      switch response {
      case .accept:
        resolution = .accepted
        return try Self.replacingParticipant(
          in: reconciledEvent,
          participantID: actingUserID,
          status: .attending,
          waitlist: reconciledEvent.waitlist.filter {
            $0.participantID != actingUserID
          }
        )
      case .decline:
        resolution = .declined
        return try Self.removingParticipant(
          from: reconciledEvent,
          participantID: actingUserID,
          waitlist: reconciledEvent.waitlist.filter {
            $0.participantID != actingUserID
          }
        )
      }
    }
    guard let resolution else {
      preconditionFailure("A waitlist offer response must produce a resolution")
    }
    events[index] = updatedEvent
    return WaitlistOfferResponseResult(
      resolution: resolution,
      event: updatedEvent
    )
  }

  func persistentState() -> InMemoryEventRepositoryState {
    InMemoryEventRepositoryState(
      events: events,
      uuidGenerator: uuidGenerator
    )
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

  private func requireGroupMembership(
    of event: Event,
    actingUserID: UUID
  ) throws {
    guard let group = groupsByID[event.groupID] else {
      throw EventRepositoryError.groupNotFound(event.groupID)
    }
    guard group.memberIDs.contains(actingUserID) else {
      throw EventRepositoryError.currentUserNotGroupMember(event.groupID)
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

  // 참가자/waitlist command는 진행 중 Event까지 허용하고 종료 후만 차단한다.
  private func requireNotEnded(_ event: Event, at now: Date) throws {
    guard event.end > now else {
      throw EventRepositoryError.eventEnded(event.id)
    }
  }

  private static func replacingParticipant(
    in event: Event,
    participantID: UUID,
    status: AttendanceStatus,
    waitlist: [WaitlistEntry]
  ) throws -> Event {
    let participants = event.participants.map { participant in
      guard participant.userID == participantID else {
        return participant
      }
      return EventParticipant(userID: participant.userID, status: status)
    }

    return try replacingState(
      in: event,
      participants: participants,
      waitlist: waitlist
    )
  }

  private static func removingParticipant(
    from event: Event,
    participantID: UUID,
    waitlist: [WaitlistEntry]
  ) throws -> Event {
    try replacingState(
      in: event,
      participants: event.participants.filter {
        $0.userID != participantID
      },
      waitlist: waitlist
    )
  }

  private static func replacingState(
    in event: Event,
    title: String? = nil,
    location: String?? = nil,
    capacity: Int?? = nil,
    participants: [EventParticipant]? = nil,
    waitlist: [WaitlistEntry]? = nil
  ) throws -> Event {
    try Event(
      id: event.id,
      groupID: event.groupID,
      creatorID: event.creatorID,
      lifecycle: event.lifecycle,
      title: title ?? event.title,
      location: location ?? event.location,
      start: event.start,
      end: event.end,
      capacity: capacity ?? event.capacity,
      participants: participants ?? event.participants,
      waitlist: waitlist ?? event.waitlist
    )
  }

  private static func applyingWaitlistLifecycle(
    to event: Event,
    at now: Date,
    action: (Event) throws -> Event
  ) throws -> Event {
    let withoutExpiredOffers = try expireOffers(in: event, at: now)
    let actionResult = try action(withoutExpiredOffers)
    return try offerApprovedEntries(in: actionResult, at: now)
  }

  private static func reconcileWaitlist(
    in event: Event,
    at now: Date
  ) throws -> Event {
    guard event.lifecycle == .active else { return event }
    return try applyingWaitlistLifecycle(to: event, at: now) { $0 }
  }

  private static func expireOffers(
    in event: Event,
    at now: Date
  ) throws -> Event {
    let expiredParticipantIDs = Set(
      event.waitlist.compactMap { entry -> UUID? in
        guard case .offered(let expiresAt) = entry.status,
          now >= expiresAt
        else { return nil }
        return entry.participantID
      }
    )
    guard !expiredParticipantIDs.isEmpty else { return event }

    let participants = event.participants.filter {
      !expiredParticipantIDs.contains($0.userID)
    }
    return try replacingState(
      in: event,
      participants: participants,
      waitlist: event.waitlist.filter {
        !expiredParticipantIDs.contains($0.participantID)
      }
    )
  }

  private static func offerApprovedEntries(
    in event: Event,
    at now: Date
  ) throws -> Event {
    guard var remainingSeatCount = event.availableSeatCount else {
      return event
    }
    guard remainingSeatCount > 0 else { return event }

    let expiresAt = now.addingTimeInterval(24 * 60 * 60)
    var didCreateOffer = false
    let waitlist = event.waitlist.map { entry in
      guard remainingSeatCount > 0, entry.status == .approved else {
        return entry
      }
      remainingSeatCount -= 1
      didCreateOffer = true
      return WaitlistEntry(
        participantID: entry.participantID,
        requestedAt: entry.requestedAt,
        status: .offered(expiresAt: expiresAt)
      )
    }
    guard didCreateOffer else { return event }
    return try replacingState(in: event, waitlist: waitlist)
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
    guard
      !input.title.trimmingCharacters(
        in: .whitespacesAndNewlines
      ).isEmpty
    else {
      throw EventRepositoryError.emptyTitle
    }
    guard input.start.timeIntervalSinceReferenceDate.isFinite,
      input.end.timeIntervalSinceReferenceDate.isFinite,
      input.start < input.end
    else {
      throw EventRepositoryError.invalidInterval
    }
    if let capacity = input.capacity, capacity <= 0 {
      throw EventRepositoryError.invalidCapacity
    }
  }

  private static func validate(_ input: EventDetailsUpdateInput) throws {
    guard
      !input.title.trimmingCharacters(
        in: .whitespacesAndNewlines
      ).isEmpty
    else {
      throw EventRepositoryError.emptyTitle
    }
    if let capacity = input.capacity, capacity <= 0 {
      throw EventRepositoryError.invalidCapacity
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
