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

public enum AvailabilityOverrideStatus: Hashable, Sendable {
  case automatic
  case available
  case unavailable
}

public struct AvailabilityOverrideCell: Hashable, Sendable {
  public let start: Date
  public let status: AvailabilityOverrideStatus

  public init(start: Date, status: AvailabilityOverrideStatus) {
    self.start = start
    self.status = status
  }
}

public struct ParticipantAvailabilityOverrides: Hashable, Sendable {
  public let participantID: String
  public let cells: [AvailabilityOverrideCell]

  public init(
    participantID: String,
    cells: [AvailabilityOverrideCell]
  ) {
    self.participantID = participantID
    self.cells = cells
  }
}

public struct FeasibilityRequest: Hashable, Sendable {
  public let candidateRanges: [CandidateRange]
  public let latestCandidateEnd: Date
  public let durationMinutes: Int
  public let participantIDs: [String]
  public let requiredParticipantIDs: Set<String>
  public let availabilities: [ParticipantAvailability]
  public let currentUserAvailabilityOverrides: ParticipantAvailabilityOverrides?

  public init(
    candidateRanges: [CandidateRange],
    latestCandidateEnd: Date = .distantFuture,
    durationMinutes: Int,
    participantIDs: [String],
    requiredParticipantIDs: Set<String>,
    availabilities: [ParticipantAvailability],
    currentUserAvailabilityOverrides: ParticipantAvailabilityOverrides? = nil
  ) {
    self.candidateRanges = candidateRanges
    self.latestCandidateEnd = latestCandidateEnd
    self.durationMinutes = durationMinutes
    self.participantIDs = participantIDs
    self.requiredParticipantIDs = requiredParticipantIDs
    self.availabilities = availabilities
    self.currentUserAvailabilityOverrides = currentUserAvailabilityOverrides
  }
}

public struct CandidateEvaluation: Hashable, Sendable {
  public let interval: SchedulingInterval
  public let sourceRangeID: String
  public let availableParticipantIDs: [String]
  public let unavailableRequiredParticipantIDs: [String]
  public let totalParticipantCount: Int
  public let requiredParticipantCount: Int

  public var availableParticipantCount: Int {
    availableParticipantIDs.count
  }

  public var isSelectable: Bool {
    unavailableRequiredParticipantIDs.isEmpty
  }

  // 평가 결과는 engine의 enumeration만 만들 수 있다. 외부 생성이 열리면
  // required 검증을 거치지 않은 candidate로 거짓 recommendation fact가
  // 만들어질 수 있다.
  init(
    interval: SchedulingInterval,
    sourceRangeID: String,
    availableParticipantIDs: [String],
    unavailableRequiredParticipantIDs: [String],
    totalParticipantCount: Int,
    requiredParticipantCount: Int
  ) {
    self.interval = interval
    self.sourceRangeID = sourceRangeID
    self.availableParticipantIDs = availableParticipantIDs
    self.unavailableRequiredParticipantIDs = unavailableRequiredParticipantIDs
    self.totalParticipantCount = totalParticipantCount
    self.requiredParticipantCount = requiredParticipantCount
  }

  public var feasibleCandidate: FeasibleCandidate? {
    guard isSelectable else { return nil }
    return FeasibleCandidate(
      interval: interval,
      sourceRangeID: sourceRangeID,
      availableParticipantIDs: availableParticipantIDs,
      totalParticipantCount: totalParticipantCount,
      requiredParticipantCount: requiredParticipantCount
    )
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

  // selectable 평가에서만 파생되도록 생성 경계를 module 내부로 좁힌다.
  init(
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
  case searchHorizonTooShort
  case requiredParticipantUnavailable
}

public struct FeasibilityResult: Equatable, Sendable {
  public let evaluations: [CandidateEvaluation]
  public let selectableCandidates: [FeasibleCandidate]
  public let noCandidateReasons: Set<NoCandidateReason>

  public init(
    evaluations: [CandidateEvaluation],
    selectableCandidates: [FeasibleCandidate],
    noCandidateReasons: Set<NoCandidateReason> = []
  ) {
    self.evaluations = evaluations
    self.selectableCandidates = selectableCandidates
    self.noCandidateReasons = noCandidateReasons
  }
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
  case invalidLatestCandidateEnd
  case invalidCandidateRange(id: String)
  case unalignedCandidateRange(id: String)
  case duplicateCandidateRangeID(String)
  case duplicateParticipantID(String)
  case duplicateAvailabilityParticipantID(String)
  case missingAvailability(participantID: String)
  case requiredParticipantNotSelected(participantID: String)
  case invalidBusyInterval(participantID: String, index: Int)
  case availabilityOverrideParticipantNotSelected(String)
  case invalidAvailabilityOverrideCell(index: Int)
  case unalignedAvailabilityOverrideCell(index: Int)
  case duplicateAvailabilityOverrideCell(Date)
  case invalidAvoidanceInterval(index: Int)
  case invalidRecommendationCandidate(index: Int)
  case invalidLocalStartMinute(candidateIndex: Int, minute: Int)
}
