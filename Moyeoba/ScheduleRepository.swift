import Foundation

struct ScheduleBlockInput: Hashable, Sendable {
  let title: String
  let start: Date
  let end: Date
  var seriesID: UUID? = nil
}

struct ScheduleSnapshot: Hashable, Sendable {
  let currentUserID: UUID
  let currentUserSchedules: [ScheduleBlock]
  let participantBusyIntervals: [ParticipantBusyIntervals]

  // Event attendance is a derived source, never a duplicate stored Schedule.
  func includingEvents(_ events: [Event], excluding eventID: UUID? = nil) -> Self {
    let activeEvents = events.filter { $0.lifecycle == .active && $0.id != eventID }
    return Self(
      currentUserID: currentUserID,
      currentUserSchedules: currentUserSchedules,
      participantBusyIntervals: participantBusyIntervals.map { record in
        let intervals = activeEvents.compactMap { event -> BusyInterval? in
          guard event.participants.contains(where: {
            $0.userID == record.participantID && $0.status == .attending
          }) else { return nil }
          return try? BusyInterval(start: event.start, end: event.end)
        }
        return ParticipantBusyIntervals(
          participantID: record.participantID,
          intervals: record.intervals + intervals
        )
      }
    )
  }
}

enum ScheduleRepositoryError: Error, Equatable, Sendable {
  case permissionDenied
  case emptyTitle
  case invalidInterval
  case scheduleNotFound(UUID)
  case participantNotFound(UUID)
  case duplicateScheduleID(UUID)
  case invalidScheduleOwner(scheduleID: UUID)
  case duplicateParticipantBusyIntervals(UUID)
  case currentUserBusyIntervalsMustBeDerived
  case generatedScheduleIDCollision(UUID)
}

struct InMemoryScheduleRepositoryState: Sendable {
  let schedules: [ScheduleBlock]
  let uuidGenerator: UUIDGenerator
}

@MainActor
protocol ScheduleRepository: AnyObject {
  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID>
  ) async throws -> ScheduleSnapshot

  @discardableResult
  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock

  func createBatch(
    _ inputs: [ScheduleBlockInput],
    actingUserID: UUID
  ) async throws -> [ScheduleBlock]

  @discardableResult
  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock

  func delete(id: UUID, actingUserID: UUID) async throws
}

@MainActor
protocol ScheduleBatchDeleting: ScheduleRepository {
  func deleteBatch(ids: Set<UUID>, actingUserID: UUID) async throws
}

@MainActor
final class InMemoryScheduleRepository: ScheduleBatchDeleting {
  private let currentUserID: UUID
  private var schedules: [ScheduleBlock]
  private let busyIntervalsByParticipantID: [UUID: [BusyInterval]]
  private var uuidGenerator: UUIDGenerator

  init(
    currentUserID: UUID,
    schedules: [ScheduleBlock] = [],
    participantBusyIntervals: [ParticipantBusyIntervals] = [],
    uuidGenerator: UUIDGenerator = .system()
  ) throws {
    var scheduleIDs: Set<UUID> = []
    for schedule in schedules {
      guard scheduleIDs.insert(schedule.id).inserted else {
        throw ScheduleRepositoryError.duplicateScheduleID(schedule.id)
      }
      guard schedule.ownerID == currentUserID else {
        throw ScheduleRepositoryError.invalidScheduleOwner(
          scheduleID: schedule.id
        )
      }
    }

    var intervalsByParticipantID: [UUID: [BusyInterval]] = [:]
    for participantBusyInterval in participantBusyIntervals {
      guard participantBusyInterval.participantID != currentUserID else {
        throw ScheduleRepositoryError.currentUserBusyIntervalsMustBeDerived
      }
      guard
        intervalsByParticipantID.updateValue(
          participantBusyInterval.intervals,
          forKey: participantBusyInterval.participantID
        ) == nil
      else {
        throw ScheduleRepositoryError.duplicateParticipantBusyIntervals(
          participantBusyInterval.participantID
        )
      }
    }

    self.currentUserID = currentUserID
    self.schedules = schedules
    self.busyIntervalsByParticipantID = intervalsByParticipantID
    self.uuidGenerator = uuidGenerator
  }

  func snapshot(
    includingBusyIntervalsFor participantIDs: Set<UUID> = []
  ) async throws -> ScheduleSnapshot {
    try snapshotSynchronously(
      includingBusyIntervalsFor: participantIDs
    )
  }

  func snapshotSynchronously(
    includingBusyIntervalsFor participantIDs: Set<UUID> = []
  ) throws -> ScheduleSnapshot {
    let requestedParticipantIDs = participantIDs.sorted {
      $0.uuidString < $1.uuidString
    }
    var participantBusyIntervals: [ParticipantBusyIntervals] = []

    for participantID in requestedParticipantIDs {
      if participantID == currentUserID {
        participantBusyIntervals.append(
          ParticipantBusyIntervals(
            participantID: participantID,
            intervals: sortedSchedules().map(\.busyInterval)
          )
        )
        continue
      }

      guard let intervals = busyIntervalsByParticipantID[participantID] else {
        throw ScheduleRepositoryError.participantNotFound(participantID)
      }
      participantBusyIntervals.append(
        ParticipantBusyIntervals(
          participantID: participantID,
          intervals: Self.sorted(intervals)
        )
      )
    }

    return ScheduleSnapshot(
      currentUserID: currentUserID,
      currentUserSchedules: sortedSchedules(),
      participantBusyIntervals: participantBusyIntervals
    )
  }

  @discardableResult
  func create(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    try createSynchronously(input, actingUserID: actingUserID)
  }

  func createSynchronously(
    _ input: ScheduleBlockInput,
    actingUserID: UUID
  ) throws -> ScheduleBlock {
    try authorize(actingUserID)
    try Self.validate(input)

    let id = try uuidGenerator.next()
    guard !schedules.contains(where: { $0.id == id }) else {
      throw ScheduleRepositoryError.generatedScheduleIDCollision(id)
    }
    let schedule = try ScheduleBlock(
      id: id,
      ownerID: currentUserID,
      title: input.title,
      start: input.start,
      end: input.end,
      seriesID: input.seriesID
    )
    schedules.append(schedule)
    return schedule
  }

  func createBatch(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) async throws -> [ScheduleBlock] {
    try createBatchSynchronously(inputs, actingUserID: actingUserID)
  }

  func createBatchSynchronously(
    _ inputs: [ScheduleBlockInput], actingUserID: UUID
  ) throws -> [ScheduleBlock] {
    try authorize(actingUserID)
    let candidate = try InMemoryScheduleRepository(
      currentUserID: currentUserID, schedules: schedules,
      uuidGenerator: uuidGenerator
    )
    let created = try inputs.map {
      try candidate.createSynchronously($0, actingUserID: actingUserID)
    }
    let state = candidate.persistentState()
    schedules = state.schedules
    uuidGenerator = state.uuidGenerator
    return created
  }

  @discardableResult
  func update(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) async throws -> ScheduleBlock {
    try updateSynchronously(
      id: id,
      input: input,
      actingUserID: actingUserID
    )
  }

  func updateSynchronously(
    id: UUID,
    input: ScheduleBlockInput,
    actingUserID: UUID
  ) throws -> ScheduleBlock {
    try authorize(actingUserID)
    guard let index = schedules.firstIndex(where: { $0.id == id }) else {
      throw ScheduleRepositoryError.scheduleNotFound(id)
    }
    try Self.validate(input)

    let existingSchedule = schedules[index]
    let updatedSchedule = try ScheduleBlock(
      id: existingSchedule.id,
      ownerID: existingSchedule.ownerID,
      title: input.title,
      start: input.start,
      end: input.end,
      seriesID: existingSchedule.seriesID
    )
    schedules[index] = updatedSchedule
    return updatedSchedule
  }

  func delete(id: UUID, actingUserID: UUID) async throws {
    try deleteSynchronously(id: id, actingUserID: actingUserID)
  }

  func deleteSynchronously(id: UUID, actingUserID: UUID) throws {
    try authorize(actingUserID)
    guard let index = schedules.firstIndex(where: { $0.id == id }) else {
      throw ScheduleRepositoryError.scheduleNotFound(id)
    }
    schedules.remove(at: index)
  }

  func deleteBatch(ids: Set<UUID>, actingUserID: UUID) async throws {
    try deleteBatchSynchronously(ids: ids, actingUserID: actingUserID)
  }

  func insertSynchronously(id: UUID, input: ScheduleBlockInput, actingUserID: UUID) throws {
    try authorize(actingUserID); try Self.validate(input)
    guard !schedules.contains(where: { $0.id == id }) else { throw ScheduleRepositoryError.generatedScheduleIDCollision(id) }
    schedules.append(try ScheduleBlock(id: id, ownerID: currentUserID, title: input.title, start: input.start, end: input.end, seriesID: input.seriesID))
  }

  func deleteBatchSynchronously(ids: Set<UUID>, actingUserID: UUID) throws {
    try authorize(actingUserID)
    if let missing = ids.subtracting(Set(schedules.map(\.id))).first {
      throw ScheduleRepositoryError.scheduleNotFound(missing)
    }
    schedules.removeAll { ids.contains($0.id) }
  }

  func persistentState() -> InMemoryScheduleRepositoryState {
    InMemoryScheduleRepositoryState(
      schedules: schedules,
      uuidGenerator: uuidGenerator
    )
  }

  private func authorize(_ actingUserID: UUID) throws {
    guard actingUserID == currentUserID else {
      throw ScheduleRepositoryError.permissionDenied
    }
  }

  private func sortedSchedules() -> [ScheduleBlock] {
    schedules.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      if $0.end != $1.end {
        return $0.end < $1.end
      }
      return $0.id.uuidString < $1.id.uuidString
    }
  }

  private static func sorted(
    _ intervals: [BusyInterval]
  ) -> [BusyInterval] {
    intervals.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      return $0.end < $1.end
    }
  }

  private static func validate(_ input: ScheduleBlockInput) throws {
    guard
      !input.title.trimmingCharacters(
        in: .whitespacesAndNewlines
      ).isEmpty
    else {
      throw ScheduleRepositoryError.emptyTitle
    }
    guard input.start.timeIntervalSinceReferenceDate.isFinite,
      input.end.timeIntervalSinceReferenceDate.isFinite,
      input.start < input.end
    else {
      throw ScheduleRepositoryError.invalidInterval
    }
  }
}
