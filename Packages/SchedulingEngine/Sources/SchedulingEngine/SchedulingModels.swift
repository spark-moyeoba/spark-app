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

public enum TimeOrdering: Hashable, Sendable {
  case standard
  case earlier
  case later
}

public struct CandidateRankingInput: Hashable, Sendable {
  public let candidate: FeasibleCandidate
  public let localStartMinute: Int

  public init(
    candidate: FeasibleCandidate,
    localStartMinute: Int
  ) {
    self.candidate = candidate
    self.localStartMinute = localStartMinute
  }
}

public struct RecommendationRequest: Hashable, Sendable {
  public let candidates: [CandidateRankingInput]
  public let avoidanceIntervals: [SchedulingInterval]
  public let timeOrdering: TimeOrdering

  public init(
    candidates: [CandidateRankingInput],
    avoidanceIntervals: [SchedulingInterval],
    timeOrdering: TimeOrdering
  ) {
    self.candidates = candidates
    self.avoidanceIntervals = avoidanceIntervals
    self.timeOrdering = timeOrdering
  }
}

public enum RecommendationFact: Hashable, Sendable {
  case availableParticipants(count: Int, total: Int)
  case allRequiredParticipantsAvailable
  case avoidedWindowOverlapMinutes(Int)
  case earlierAmongEquivalentCandidates
  case laterAmongEquivalentCandidates
}

public struct RankedCandidate: Hashable, Sendable {
  public let candidate: FeasibleCandidate
  public let localStartMinute: Int
  public let avoidanceOverlapMinutes: Int
  public let facts: [RecommendationFact]

  public init(
    candidate: FeasibleCandidate,
    localStartMinute: Int,
    avoidanceOverlapMinutes: Int,
    facts: [RecommendationFact]
  ) {
    self.candidate = candidate
    self.localStartMinute = localStartMinute
    self.avoidanceOverlapMinutes = avoidanceOverlapMinutes
    self.facts = facts
  }
}

public struct RecommendationResult: Equatable, Sendable {
  public let rankedCandidates: [RankedCandidate]
  public let topCandidates: [RankedCandidate]

  public init(
    rankedCandidates: [RankedCandidate],
    topCandidates: [RankedCandidate]
  ) {
    self.rankedCandidates = rankedCandidates
    self.topCandidates = topCandidates
  }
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
  case invalidAvoidanceInterval(index: Int)
  case invalidRecommendationCandidate(index: Int)
  case invalidLocalStartMinute(candidateIndex: Int, minute: Int)
}
