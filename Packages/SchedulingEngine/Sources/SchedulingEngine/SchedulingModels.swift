import Foundation

public struct SchedulingInterval: Hashable, Sendable {
  public let start: Date
  public let end: Date

  public init(start: Date, end: Date) {
    self.start = start
    self.end = end
  }
}

public struct CandidateRange: Hashable, Sendable {
  public let id: String
  public let interval: SchedulingInterval

  public init(id: String, interval: SchedulingInterval) {
    self.id = id
    self.interval = interval
  }
}

public struct ParticipantAvailability: Hashable, Sendable {
  public let participantID: String
  public let busyIntervals: [SchedulingInterval]

  public init(
    participantID: String,
    busyIntervals: [SchedulingInterval]
  ) {
    self.participantID = participantID
    self.busyIntervals = busyIntervals
  }
}

public struct FeasibilityRequest: Hashable, Sendable {
  public let candidateRanges: [CandidateRange]
  public let durationMinutes: Int
  public let participantIDs: [String]
  public let requiredParticipantIDs: Set<String>
  public let availabilities: [ParticipantAvailability]

  public init(
    candidateRanges: [CandidateRange],
    durationMinutes: Int,
    participantIDs: [String],
    requiredParticipantIDs: Set<String>,
    availabilities: [ParticipantAvailability]
  ) {
    self.candidateRanges = candidateRanges
    self.durationMinutes = durationMinutes
    self.participantIDs = participantIDs
    self.requiredParticipantIDs = requiredParticipantIDs
    self.availabilities = availabilities
  }
}

public struct FeasibleCandidate: Hashable, Sendable {
  public let interval: SchedulingInterval
  public let sourceRangeID: String
  public let availableParticipantIDs: [String]
  public let totalParticipantCount: Int
  public let requiredParticipantCount: Int

  public var availableParticipantCount: Int {
    availableParticipantIDs.count
  }

  public init(
    interval: SchedulingInterval,
    sourceRangeID: String,
    availableParticipantIDs: [String],
    totalParticipantCount: Int,
    requiredParticipantCount: Int
  ) {
    self.interval = interval
    self.sourceRangeID = sourceRangeID
    self.availableParticipantIDs = availableParticipantIDs
    self.totalParticipantCount = totalParticipantCount
    self.requiredParticipantCount = requiredParticipantCount
  }
}

public enum NoCandidateReason: Hashable, Sendable {
  case noCandidateRanges
  case candidateRangeTooShort
  case requiredParticipantUnavailable
}

public enum FeasibilityResult: Equatable, Sendable {
  case candidates([FeasibleCandidate])
  case noCandidates(reasons: Set<NoCandidateReason>)
}

public enum SchedulingInputError: Error, Equatable, Sendable {
  case invalidDuration(minutes: Int)
  case invalidCandidateRange(id: String)
  case unalignedCandidateRange(id: String)
  case duplicateCandidateRangeID(String)
  case duplicateParticipantID(String)
  case duplicateAvailabilityParticipantID(String)
  case missingAvailability(participantID: String)
  case requiredParticipantNotSelected(participantID: String)
  case invalidBusyInterval(participantID: String, index: Int)
}
