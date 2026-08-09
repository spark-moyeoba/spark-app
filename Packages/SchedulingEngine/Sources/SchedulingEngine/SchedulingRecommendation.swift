import Foundation

extension SchedulingEngine {
  public func recommendations(
    for request: RecommendationRequest
  ) throws -> RecommendationResult {
    try validate(request)

    let avoidanceIntervals = Self.mergeAvoidanceIntervals(
      request.avoidanceIntervals
    )
    let uniqueInputs = Self.removingDuplicateIntervals(
      from: request.candidates
    )
    let scoredCandidates = uniqueInputs.enumerated().map {
      index,
      input in
      ScoredCandidate(
        input: input,
        originalIndex: index,
        avoidanceOverlapMinutes: Self.overlapMinutes(
          input.candidate.interval,
          avoidanceIntervals
        )
      )
    }
    let sortedCandidates = scoredCandidates.sorted {
      Self.isOrderedBefore($0, $1, timeOrdering: request.timeOrdering)
    }
    let rankedCandidates = sortedCandidates.map { scoredCandidate in
      RankedCandidate(
        candidate: scoredCandidate.input.candidate,
        localStartMinute: scoredCandidate.input.localStartMinute,
        avoidanceOverlapMinutes: scoredCandidate.avoidanceOverlapMinutes,
        facts: Self.facts(
          for: scoredCandidate,
          among: scoredCandidates,
          hasAvoidancePreference: !request.avoidanceIntervals.isEmpty,
          timeOrdering: request.timeOrdering
        )
      )
    }

    return RecommendationResult(
      rankedCandidates: rankedCandidates,
      topCandidates: Self.diverseTopCandidates(from: rankedCandidates)
    )
  }

  private func validate(_ request: RecommendationRequest) throws {
    for (index, input) in request.candidates.enumerated() {
      guard Self.isValidRecommendationCandidate(input.candidate) else {
        throw SchedulingInputError.invalidRecommendationCandidate(
          index: index
        )
      }
      guard (0..<24 * 60).contains(input.localStartMinute) else {
        throw SchedulingInputError.invalidLocalStartMinute(
          candidateIndex: index,
          minute: input.localStartMinute
        )
      }
    }

    for (index, interval) in request.avoidanceIntervals.enumerated() {
      guard Self.isValidDayScopedInterval(interval) else {
        throw SchedulingInputError.invalidAvoidanceInterval(index: index)
      }
    }
  }

  private static func removingDuplicateIntervals(
    from inputs: [CandidateRankingInput]
  ) -> [CandidateRankingInput] {
    var seenIntervals: Set<SchedulingInterval> = []
    return inputs.filter {
      seenIntervals.insert($0.candidate.interval).inserted
    }
  }

  private static func mergeAvoidanceIntervals(
    _ intervals: [SchedulingInterval]
  ) -> [SchedulingInterval] {
    let sortedIntervals = intervals.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      return $0.end < $1.end
    }

    var mergedIntervals: [SchedulingInterval] = []
    for interval in sortedIntervals {
      guard let lastInterval = mergedIntervals.last else {
        mergedIntervals.append(interval)
        continue
      }

      if interval.start <= lastInterval.end {
        mergedIntervals[mergedIntervals.count - 1] = SchedulingInterval(
          start: lastInterval.start,
          end: max(lastInterval.end, interval.end)
        )
      } else {
        mergedIntervals.append(interval)
      }
    }

    return mergedIntervals
  }

  private static func overlapMinutes(
    _ candidateInterval: SchedulingInterval,
    _ avoidanceIntervals: [SchedulingInterval]
  ) -> Int {
    let overlapSeconds = avoidanceIntervals.reduce(0.0) { total, interval in
      let overlapStart = max(candidateInterval.start, interval.start)
      let overlapEnd = min(candidateInterval.end, interval.end)
      return total + max(0, overlapEnd.timeIntervalSince(overlapStart))
    }
    return Int(overlapSeconds / 60)
  }

  private static func isOrderedBefore(
    _ lhs: ScoredCandidate,
    _ rhs: ScoredCandidate,
    timeOrdering: TimeOrdering
  ) -> Bool {
    let lhsCandidate = lhs.input.candidate
    let rhsCandidate = rhs.input.candidate

    if lhsCandidate.availableParticipantCount
      != rhsCandidate.availableParticipantCount
    {
      return lhsCandidate.availableParticipantCount
        > rhsCandidate.availableParticipantCount
    }

    if lhs.avoidanceOverlapMinutes != rhs.avoidanceOverlapMinutes {
      return lhs.avoidanceOverlapMinutes < rhs.avoidanceOverlapMinutes
    }

    switch timeOrdering {
    case .standard:
      break
    case .earlier:
      if lhs.input.localStartMinute != rhs.input.localStartMinute {
        return lhs.input.localStartMinute < rhs.input.localStartMinute
      }
    case .later:
      if lhs.input.localStartMinute != rhs.input.localStartMinute {
        return lhs.input.localStartMinute > rhs.input.localStartMinute
      }
    }

    if lhsCandidate.interval.start != rhsCandidate.interval.start {
      return lhsCandidate.interval.start < rhsCandidate.interval.start
    }

    return lhs.originalIndex < rhs.originalIndex
  }

  private static func facts(
    for scoredCandidate: ScoredCandidate,
    among candidates: [ScoredCandidate],
    hasAvoidancePreference: Bool,
    timeOrdering: TimeOrdering
  ) -> [RecommendationFact] {
    let candidate = scoredCandidate.input.candidate
    var facts: [RecommendationFact] = [
      .availableParticipants(
        count: candidate.availableParticipantCount,
        total: candidate.totalParticipantCount
      ),
    ]

    if candidate.requiredParticipantCount > 0 {
      facts.append(.allRequiredParticipantsAvailable)
    }

    if hasAvoidancePreference {
      facts.append(
        .avoidedWindowOverlapMinutes(
          scoredCandidate.avoidanceOverlapMinutes
        )
      )
    }

    let equivalentCandidates = candidates.filter {
      $0.originalIndex != scoredCandidate.originalIndex
        && $0.input.candidate.availableParticipantCount
          == candidate.availableParticipantCount
        && $0.avoidanceOverlapMinutes
          == scoredCandidate.avoidanceOverlapMinutes
    }

    switch timeOrdering {
    case .standard:
      break
    case .earlier:
      if equivalentCandidates.contains(where: {
        isEarlier(scoredCandidate.input, than: $0.input)
      }) {
        facts.append(.earlierAmongEquivalentCandidates)
      }
    case .later:
      if equivalentCandidates.contains(where: {
        isLater(scoredCandidate.input, than: $0.input)
      }) {
        facts.append(.laterAmongEquivalentCandidates)
      }
    }

    return facts
  }

  private static func isEarlier(
    _ lhs: CandidateRankingInput,
    than rhs: CandidateRankingInput
  ) -> Bool {
    lhs.localStartMinute < rhs.localStartMinute
  }

  private static func isLater(
    _ lhs: CandidateRankingInput,
    than rhs: CandidateRankingInput
  ) -> Bool {
    lhs.localStartMinute > rhs.localStartMinute
  }

  private static func isValidRecommendationCandidate(
    _ candidate: FeasibleCandidate
  ) -> Bool {
    let availableParticipantIDs = Set(candidate.availableParticipantIDs)
    return isValidDayScopedInterval(candidate.interval)
      && isSlotAligned(candidate.interval.start)
      && isSlotAligned(candidate.interval.end)
      && candidate.interval.end.timeIntervalSince(candidate.interval.start)
        >= TimeInterval(SchedulingEngine.slotMinutes * 60)
      && availableParticipantIDs.count
        == candidate.availableParticipantIDs.count
      && candidate.totalParticipantCount >= 0
      && candidate.requiredParticipantCount >= 0
      && candidate.availableParticipantCount
        <= candidate.totalParticipantCount
      && candidate.requiredParticipantCount
        <= candidate.availableParticipantCount
  }

  private static func isValidDayScopedInterval(
    _ interval: SchedulingInterval
  ) -> Bool {
    isValid(interval) && hasDayScopedSpan(interval)
  }

  private static func diverseTopCandidates(
    from rankedCandidates: [RankedCandidate]
  ) -> [RankedCandidate] {
    guard let firstCandidate = rankedCandidates.first else {
      return []
    }

    var selectedCandidates = [firstCandidate]
    appendDiverseCandidates(
      from: rankedCandidates,
      to: &selectedCandidates,
      minimumStartDifference: 60 * 60
    )
    appendDiverseCandidates(
      from: rankedCandidates,
      to: &selectedCandidates,
      minimumStartDifference: 30 * 60
    )
    return selectedCandidates
  }

  private static func appendDiverseCandidates(
    from rankedCandidates: [RankedCandidate],
    to selectedCandidates: inout [RankedCandidate],
    minimumStartDifference: TimeInterval
  ) {
    for candidate in rankedCandidates where selectedCandidates.count < 3 {
      guard !selectedCandidates.contains(candidate) else {
        continue
      }

      let isDiverse = selectedCandidates.allSatisfy { selectedCandidate in
        abs(
          candidate.candidate.interval.start.timeIntervalSince(
            selectedCandidate.candidate.interval.start
          )
        ) >= minimumStartDifference
      }
      if isDiverse {
        selectedCandidates.append(candidate)
      }
    }
  }
}

private struct ScoredCandidate {
  let input: CandidateRankingInput
  let originalIndex: Int
  let avoidanceOverlapMinutes: Int
}
