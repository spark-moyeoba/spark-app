import Foundation
import XCTest

@testable import SchedulingEngine

final class RecommendationTests: XCTestCase {
  private let engine = SchedulingEngine()

  func testRanksAvailableParticipantCountBeforePreferences() throws {
    let fewerParticipants = input(
      hour: 9,
      availableCount: 2,
      totalCount: 3
    )
    let moreParticipants = input(
      hour: 12,
      availableCount: 3,
      totalCount: 3
    )

    let result = try engine.recommendations(
      for: request(
        [fewerParticipants, moreParticipants],
        avoidance: [interval(12, 0, 13, 0)],
        ordering: .earlier
      )
    )

    XCTAssertEqual(
      result.rankedCandidates.map(\.candidate.interval.start),
      [date(12, 0), date(9, 0)]
    )
  }

  func testMergesAvoidanceIntervalsWithoutDoubleCountingOverlap() throws {
    let result = try engine.recommendations(
      for: request(
        [input(hour: 12), input(hour: 13)],
        avoidance: [
          interval(11, 45, 12, 30),
          interval(12, 15, 12, 45),
        ]
      )
    )

    XCTAssertEqual(result.rankedCandidates.count, 2)
    XCTAssertEqual(
      result.rankedCandidates.map(\.avoidanceOverlapMinutes),
      [0, 30]
    )
    XCTAssertEqual(
      result.rankedCandidates.map(\.candidate.interval.start),
      [date(13, 0), date(12, 0)]
    )
  }

  func testEarlyAndLateOrderingUsesLocalMinuteBeforeAbsoluteDate() throws {
    let firstDayEvening = input(
      day: 0,
      hour: 18,
      localStartMinute: 18 * 60
    )
    let nextDayMorning = input(
      day: 1,
      hour: 9,
      localStartMinute: 9 * 60
    )

    let earlyResult = try engine.recommendations(
      for: request(
        [firstDayEvening, nextDayMorning],
        ordering: .earlier
      )
    )
    XCTAssertEqual(
      earlyResult.rankedCandidates.first?.candidate.interval.start,
      date(day: 1, hour: 9, minute: 0)
    )

    let lateResult = try engine.recommendations(
      for: request(
        [nextDayMorning, firstDayEvening],
        ordering: .later
      )
    )
    XCTAssertEqual(
      lateResult.rankedCandidates.first?.candidate.interval.start,
      date(18, 0)
    )
  }

  func testEqualLocalMinuteUsesEarlierAbsoluteDate() throws {
    let nextDay = input(day: 1, hour: 9, localStartMinute: 9 * 60)
    let firstDay = input(day: 0, hour: 9, localStartMinute: 9 * 60)

    for ordering in [TimeOrdering.earlier, .later] {
      let result = try engine.recommendations(
        for: request([nextDay, firstDay], ordering: ordering)
      )
      XCTAssertEqual(
        result.rankedCandidates.first?.candidate.interval.start,
        date(9, 0)
      )
      XCTAssertFalse(
        result.rankedCandidates.flatMap(\.facts).contains(
          .earlierAmongEquivalentCandidates
        )
      )
      XCTAssertFalse(
        result.rankedCandidates.flatMap(\.facts).contains(
          .laterAmongEquivalentCandidates
        )
      )
    }
  }

  func testDefaultOrderingIsStableAndKeepsFirstDuplicate() throws {
    let later = input(hour: 10, sourceRangeID: "later")
    let firstDuplicate = input(hour: 9, sourceRangeID: "first")
    let secondDuplicate = input(hour: 9, sourceRangeID: "second")

    let result = try engine.recommendations(
      for: request([later, firstDuplicate, secondDuplicate])
    )

    XCTAssertEqual(result.rankedCandidates.count, 2)
    XCTAssertEqual(
      result.rankedCandidates.map(\.candidate.sourceRangeID),
      ["first", "later"]
    )
  }

  func testTopCandidatesPreferSixtyThenThirtyMinuteDiversity() throws {
    let result = try engine.recommendations(
      for: request([
        input(hour: 9, minute: 0),
        input(hour: 9, minute: 30),
        input(hour: 10, minute: 0),
        input(hour: 10, minute: 30),
      ])
    )

    XCTAssertEqual(
      result.topCandidates.map(\.candidate.interval.start),
      [date(9, 0), date(10, 0), date(9, 30)]
    )
    XCTAssertEqual(result.rankedCandidates.count, 4)
  }

  func testTopCandidatesReturnActualCountWhenFewerExist() throws {
    let result = try engine.recommendations(
      for: request([input(hour: 9), input(hour: 9, minute: 30)])
    )

    XCTAssertEqual(result.topCandidates.count, 2)
  }

  func testBuildsTypedFactsForSelectedPreferences() throws {
    let earlier = input(
      hour: 9,
      requiredCount: 1,
      localStartMinute: 9 * 60
    )
    let later = input(
      hour: 10,
      requiredCount: 1,
      localStartMinute: 10 * 60
    )

    let result = try engine.recommendations(
      for: request(
        [later, earlier],
        avoidance: [interval(12, 0, 13, 0)],
        ordering: .earlier
      )
    )
    let facts = try XCTUnwrap(result.rankedCandidates.first?.facts)

    XCTAssertEqual(facts, [
      .availableParticipants(count: 3, total: 3),
      .allRequiredParticipantsAvailable,
      .avoidedWindowOverlapMinutes(0),
      .earlierAmongEquivalentCandidates,
    ])
  }

  func testBuildsLaterFactAmongEquivalentCandidates() throws {
    let result = try engine.recommendations(
      for: request(
        [input(hour: 9), input(hour: 10)],
        ordering: .later
      )
    )

    XCTAssertTrue(
      try XCTUnwrap(result.rankedCandidates.first).facts.contains(
        .laterAmongEquivalentCandidates
      )
    )
  }

  func testEmptyCandidatesReturnsEmptyCollections() throws {
    let result = try engine.recommendations(for: request([]))

    XCTAssertTrue(result.rankedCandidates.isEmpty)
    XCTAssertTrue(result.topCandidates.isEmpty)
  }

  func testRejectsInvalidRecommendationInputs() {
    let invalidMinuteRequest = request([
      input(hour: 9, localStartMinute: 24 * 60),
    ])
    XCTAssertThrowsError(
      try engine.recommendations(for: invalidMinuteRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidLocalStartMinute(candidateIndex: 0, minute: 24 * 60)
      )
    }

    let invalidAvoidanceRequest = request(
      [input(hour: 9)],
      avoidance: [interval(13, 0, 12, 0)]
    )
    XCTAssertThrowsError(
      try engine.recommendations(for: invalidAvoidanceRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidAvoidanceInterval(index: 0)
      )
    }

    let unsafeInterval = SchedulingInterval(
      start: Date(timeIntervalSinceReferenceDate: 0),
      end: Date(timeIntervalSinceReferenceDate: .greatestFiniteMagnitude)
    )
    let unsafeCandidate = CandidateRankingInput(
      candidate: FeasibleCandidate(
        interval: unsafeInterval,
        sourceRangeID: "unsafe-span",
        availableParticipantIDs: [],
        totalParticipantCount: 0,
        requiredParticipantCount: 0
      ),
      localStartMinute: 0
    )
    let unsafeCandidateRequest = request(
      [unsafeCandidate],
      avoidance: [unsafeInterval]
    )
    XCTAssertThrowsError(
      try engine.recommendations(for: unsafeCandidateRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidRecommendationCandidate(index: 0)
      )
    }

    let duplicateAvailabilityCandidate = CandidateRankingInput(
      candidate: FeasibleCandidate(
        interval: interval(9, 0, 9, 30),
        sourceRangeID: "invalid-counts",
        availableParticipantIDs: ["participant", "participant"],
        totalParticipantCount: 1,
        requiredParticipantCount: 0
      ),
      localStartMinute: 9 * 60
    )
    XCTAssertThrowsError(
      try engine.recommendations(
        for: request([duplicateAvailabilityCandidate])
      )
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidRecommendationCandidate(index: 0)
      )
    }
  }

  private func request(
    _ candidates: [CandidateRankingInput],
    avoidance: [SchedulingInterval] = [],
    ordering: TimeOrdering = .standard
  ) -> RecommendationRequest {
    RecommendationRequest(
      candidates: candidates,
      avoidanceIntervals: avoidance,
      timeOrdering: ordering
    )
  }

  private func input(
    day: Int = 0,
    hour: Int,
    minute: Int = 0,
    availableCount: Int = 3,
    totalCount: Int = 3,
    requiredCount: Int = 0,
    localStartMinute: Int? = nil,
    sourceRangeID: String = "range"
  ) -> CandidateRankingInput {
    let start = date(day: day, hour: hour, minute: minute)
    let availableParticipantIDs = (0..<availableCount).map {
      "participant-\($0)"
    }
    return CandidateRankingInput(
      candidate: FeasibleCandidate(
        interval: SchedulingInterval(
          start: start,
          end: start.addingTimeInterval(30 * 60)
        ),
        sourceRangeID: sourceRangeID,
        availableParticipantIDs: availableParticipantIDs,
        totalParticipantCount: totalCount,
        requiredParticipantCount: requiredCount
      ),
      localStartMinute: localStartMinute ?? hour * 60 + minute
    )
  }

  private func interval(
    _ startHour: Int,
    _ startMinute: Int,
    _ endHour: Int,
    _ endMinute: Int
  ) -> SchedulingInterval {
    SchedulingInterval(
      start: date(startHour, startMinute),
      end: date(endHour, endMinute)
    )
  }

  private func date(_ hour: Int, _ minute: Int = 0) -> Date {
    date(day: 0, hour: hour, minute: minute)
  }

  private func date(day: Int, hour: Int, minute: Int) -> Date {
    Date(
      timeIntervalSinceReferenceDate: TimeInterval(
        day * 24 * 60 * 60 + hour * 60 * 60 + minute * 60
      )
    )
  }
}
