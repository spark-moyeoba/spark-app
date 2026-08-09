import Foundation
import XCTest

@testable import SchedulingEngine

final class FeasibilityTests: XCTestCase {
  private let engine = SchedulingEngine()

  func testGeneratesThirtyMinuteSlotsAndCountsAvailability() throws {
    let request = makeRequest(
      ranges: [range("morning", 9, 0, 11, 0)],
      durationMinutes: 60,
      participants: ["host", "guest"],
      required: ["host"],
      busy: [
        availability("host"),
        availability("guest", [interval(10, 30, 11, 0)]),
      ]
    )

    let candidates = try XCTUnwrap(
      try engine.feasibleCandidates(for: request).candidates
    )

    XCTAssertEqual(candidates.map(\.interval.start), [
      date(9, 0), date(9, 30), date(10, 0),
    ])
    XCTAssertEqual(candidates.map(\.availableParticipantCount), [2, 1, 1])
    XCTAssertEqual(candidates.map(\.totalParticipantCount), [2, 2, 2])
    XCTAssertEqual(candidates.map(\.requiredParticipantCount), [1, 1, 1])
  }

  func testBufferUsesHalfOpenBoundaryOverlap() throws {
    let request = makeRequest(
      ranges: [range("day", 9, 0, 12, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: ["host"],
      busy: [availability("host", [interval(10, 0, 11, 0)])]
    )

    let candidates = try XCTUnwrap(
      try engine.feasibleCandidates(for: request).candidates
    )

    XCTAssertEqual(candidates.map(\.interval.start), [date(9, 0), date(11, 30)])
  }

  func testSortsAndMergesBusyIntervalsBeforeApplyingBuffer() throws {
    let request = makeRequest(
      ranges: [range("day", 8, 0, 14, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: ["host"],
      busy: [
        availability("host", [
          interval(11, 0, 12, 0),
          interval(9, 0, 10, 30),
          interval(10, 0, 11, 0),
        ]),
      ]
    )

    let candidates = try XCTUnwrap(
      try engine.feasibleCandidates(for: request).candidates
    )

    XCTAssertEqual(candidates.map(\.interval.start), [
      date(8, 0), date(12, 30), date(13, 0), date(13, 30),
    ])
  }

  func testNonRequiredBusyParticipantDoesNotRemoveCandidate() throws {
    let request = makeRequest(
      ranges: [range("lunch", 12, 0, 13, 0)],
      durationMinutes: 60,
      participants: ["host", "guest"],
      required: ["host"],
      busy: [
        availability("host"),
        availability("guest", [interval(11, 0, 14, 0)]),
      ]
    )

    let candidate = try XCTUnwrap(
      try engine.feasibleCandidates(for: request).candidates?.first
    )

    XCTAssertEqual(candidate.availableParticipantIDs, ["host"])
  }

  func testNoCandidateReasonsCanDescribeMultipleCauses() throws {
    let request = makeRequest(
      ranges: [
        range("short", 9, 0, 9, 30),
        range("blocked", 10, 0, 11, 0),
      ],
      durationMinutes: 60,
      participants: ["host"],
      required: ["host"],
      busy: [availability("host", [interval(9, 0, 12, 0)])]
    )

    let result = try engine.feasibleCandidates(for: request)

    XCTAssertTrue(result.selectableCandidates.isEmpty)
    XCTAssertEqual(result.evaluations.count, 1)
    XCTAssertEqual(
      result.noCandidateReasons,
      [.candidateRangeTooShort, .requiredParticipantUnavailable]
    )
  }

  func testNoCandidateRangesIsAValidResult() throws {
    let request = makeRequest(
      ranges: [],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host")]
    )

    let result = try engine.feasibleCandidates(for: request)

    XCTAssertTrue(result.evaluations.isEmpty)
    XCTAssertTrue(result.selectableCandidates.isEmpty)
    XCTAssertEqual(result.noCandidateReasons, [.noCandidateRanges])
  }

  func testRejectsInvalidDuration() {
    for invalidDuration in [0, 15, 45] {
      let request = makeRequest(
        ranges: [range("day", 9, 0, 10, 0)],
        durationMinutes: invalidDuration,
        participants: [],
        required: [],
        busy: []
      )

      XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
        XCTAssertEqual(
          $0 as? SchedulingInputError,
          .invalidDuration(minutes: invalidDuration)
        )
      }
    }
  }

  func testRejectsInvalidAndUnalignedCandidateRanges() {
    let invalidRangeRequest = makeRequest(
      ranges: [range("invalid", 10, 0, 9, 0)],
      durationMinutes: 30,
      participants: [],
      required: [],
      busy: []
    )
    XCTAssertThrowsError(
      try engine.feasibleCandidates(for: invalidRangeRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidCandidateRange(id: "invalid")
      )
    }

    let unalignedRangeRequest = makeRequest(
      ranges: [
        CandidateRange(
          id: "unaligned",
          interval: SchedulingInterval(
            start: date(9, 10),
            end: date(10, 0)
          )
        ),
      ],
      durationMinutes: 30,
      participants: [],
      required: [],
      busy: []
    )
    XCTAssertThrowsError(
      try engine.feasibleCandidates(for: unalignedRangeRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .unalignedCandidateRange(id: "unaligned")
      )
    }
  }

  func testRejectsFiniteDateThatCannotAdvanceByOneSlot() {
    let unsafeReferenceTime = 1.0e20
    let start = Date(timeIntervalSinceReferenceDate: unsafeReferenceTime)
    let end = Date(timeIntervalSinceReferenceDate: unsafeReferenceTime.nextUp)
    let request = FeasibilityRequest(
      candidateRanges: [
        CandidateRange(
          id: "unsafe-date-precision",
          interval: SchedulingInterval(start: start, end: end)
        ),
      ],
      durationMinutes: 30,
      participantIDs: [],
      requiredParticipantIDs: [],
      availabilities: []
    )

    XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidCandidateRange(id: "unsafe-date-precision")
      )
    }
  }

  func testRejectsFiniteDateThatAdvancesByAnImpreciseSlot() {
    let unsafeReferenceTime = 1_800.0 * Double(1 << 49)
    let start = Date(timeIntervalSinceReferenceDate: unsafeReferenceTime)
    let end = start.addingTimeInterval(16 * 60 * 60)
    let request = FeasibilityRequest(
      candidateRanges: [
        CandidateRange(
          id: "imprecise-date",
          interval: SchedulingInterval(start: start, end: end)
        ),
      ],
      durationMinutes: 30,
      participantIDs: [],
      requiredParticipantIDs: [],
      availabilities: []
    )

    XCTAssertEqual(
      start.addingTimeInterval(30 * 60).timeIntervalSince(start),
      1_792
    )
    XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidCandidateRange(id: "imprecise-date")
      )
    }
  }

  func testPreservesSubMillisecondSlotAlignmentTolerance() throws {
    let offset = 0.000_1
    let result = try engine.feasibleCandidates(
      for: makeRequest(
        ranges: [
          CandidateRange(
            id: "tolerated-precision",
            interval: SchedulingInterval(
              start: date(9, 0).addingTimeInterval(offset),
              end: date(10, 0).addingTimeInterval(offset)
            )
          ),
        ],
        durationMinutes: 30,
        participants: [],
        required: [],
        busy: []
      )
    )

    let candidates = result.selectableCandidates
    XCTAssertFalse(candidates.isEmpty)
  }

  func testLatestCandidateEndIsAGlobalInclusiveCap() throws {
    let request = makeRequest(
      ranges: [
        range("first", 9, 0, 11, 0),
        range("second", 12, 0, 14, 0),
      ],
      latestCandidateEnd: date(12, 30),
      durationMinutes: 30,
      participants: ["host"],
      required: ["host"],
      busy: [availability("host")]
    )

    let result = try engine.feasibleCandidates(for: request)

    XCTAssertEqual(result.evaluations.map(\.interval.end), [
      date(9, 30), date(10, 0), date(10, 30), date(11, 0), date(12, 30),
    ])
    XCTAssertTrue(
      result.evaluations.allSatisfy { $0.interval.end <= date(12, 30) }
    )
  }

  func testUnalignedLatestCandidateEndAllowsOnlyEarlierAlignedEnd() throws {
    let result = try engine.feasibleCandidates(
      for: makeRequest(
        ranges: [range("day", 9, 0, 11, 0)],
        latestCandidateEnd: date(10, 10),
        durationMinutes: 30,
        participants: ["host"],
        required: ["host"],
        busy: [availability("host")]
      )
    )

    XCTAssertEqual(result.evaluations.map(\.interval.end), [
      date(9, 30), date(10, 0),
    ])
  }

  func testDistinguishesRangeTooShortFromSearchHorizonTooShort() throws {
    let result = try engine.feasibleCandidates(
      for: makeRequest(
        ranges: [
          range("short", 8, 0, 8, 30),
          range("capped", 9, 0, 11, 0),
        ],
        latestCandidateEnd: date(9, 30),
        durationMinutes: 60,
        participants: ["host"],
        required: ["host"],
        busy: [availability("host")]
      )
    )

    XCTAssertTrue(result.evaluations.isEmpty)
    XCTAssertEqual(
      result.noCandidateReasons,
      [.candidateRangeTooShort, .searchHorizonTooShort]
    )
  }

  func testPreservesRequiredUnavailableEvaluationsForTimeline() throws {
    let result = try engine.feasibleCandidates(
      for: makeRequest(
        ranges: [range("day", 9, 0, 10, 0)],
        latestCandidateEnd: date(10, 0),
        durationMinutes: 30,
        participants: ["host", "guest"],
        required: ["host", "guest"],
        busy: [
          availability("host"),
          availability("guest", [interval(8, 0, 11, 0)]),
        ]
      )
    )

    XCTAssertEqual(result.evaluations.count, 2)
    XCTAssertTrue(result.selectableCandidates.isEmpty)
    XCTAssertTrue(result.evaluations.allSatisfy { !$0.isSelectable })
    XCTAssertEqual(
      result.evaluations.map(\.unavailableRequiredParticipantIDs),
      [["guest"], ["guest"]]
    )
    XCTAssertEqual(
      result.noCandidateReasons,
      [.requiredParticipantUnavailable]
    )
  }

  func testCurrentUserCellOverridesApplyAfterAutomaticBuffer() throws {
    let request = makeRequest(
      ranges: [range("day", 9, 0, 11, 0)],
      latestCandidateEnd: date(11, 0),
      durationMinutes: 30,
      participants: ["host"],
      required: ["host"],
      busy: [availability("host", [interval(10, 0, 10, 30)])],
      overrides: ParticipantAvailabilityOverrides(
        participantID: "host",
        cells: [
          AvailabilityOverrideCell(start: date(9, 30), status: .available),
          AvailabilityOverrideCell(start: date(10, 0), status: .available),
          AvailabilityOverrideCell(start: date(10, 30), status: .unavailable),
        ]
      )
    )

    let result = try engine.feasibleCandidates(for: request)

    XCTAssertEqual(result.selectableCandidates.map(\.interval.start), [
      date(9, 0), date(9, 30), date(10, 0),
    ])
    XCTAssertFalse(
      result.evaluations.first(where: { $0.interval.start == date(10, 30) })!
        .isSelectable
    )
  }

  func testAvailableOverrideMasksOnlyItsOwnCellForLongCandidate() throws {
    let result = try engine.feasibleCandidates(
      for: makeRequest(
        ranges: [range("day", 9, 30, 10, 30)],
        latestCandidateEnd: date(10, 30),
        durationMinutes: 60,
        participants: ["host"],
        required: ["host"],
        busy: [availability("host", [interval(10, 0, 10, 30)])],
        overrides: ParticipantAvailabilityOverrides(
          participantID: "host",
          cells: [
            AvailabilityOverrideCell(start: date(9, 30), status: .available)
          ]
        )
      )
    )

    XCTAssertTrue(result.selectableCandidates.isEmpty)
  }

  func testRejectsInvalidLatestCandidateEndAndOverrideCells() {
    var request = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      latestCandidateEnd: Date(timeIntervalSinceReferenceDate: .infinity),
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host")]
    )
    XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
      XCTAssertEqual($0 as? SchedulingInputError, .invalidLatestCandidateEnd)
    }

    request = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host")],
      overrides: ParticipantAvailabilityOverrides(
        participantID: "host",
        cells: [
          AvailabilityOverrideCell(start: date(9, 10), status: .available)
        ]
      )
    )
    XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .unalignedAvailabilityOverrideCell(index: 0)
      )
    }
  }

  func testRejectsInvalidBusyInterval() {
    let request = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host", [interval(11, 0, 10, 0)])]
    )

    XCTAssertThrowsError(try engine.feasibleCandidates(for: request)) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .invalidBusyInterval(participantID: "host", index: 0)
      )
    }
  }

  func testDistinguishesEmptyAvailabilityFromMissingParticipant() throws {
    let validRequest = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host")]
    )
    XCTAssertNotNil(
      try engine.feasibleCandidates(for: validRequest).candidates
    )

    let missingRequest = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: []
    )
    XCTAssertThrowsError(try engine.feasibleCandidates(for: missingRequest)) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .missingAvailability(participantID: "host")
      )
    }
  }

  func testRejectsDuplicateAndInvalidParticipantInputs() {
    let duplicateParticipantRequest = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host", "host"],
      required: [],
      busy: [availability("host")]
    )
    XCTAssertThrowsError(
      try engine.feasibleCandidates(for: duplicateParticipantRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .duplicateParticipantID("host")
      )
    }

    let duplicateAvailabilityRequest = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: [],
      busy: [availability("host"), availability("host")]
    )
    XCTAssertThrowsError(
      try engine.feasibleCandidates(for: duplicateAvailabilityRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .duplicateAvailabilityParticipantID("host")
      )
    }

    let requiredNotSelectedRequest = makeRequest(
      ranges: [range("day", 9, 0, 10, 0)],
      durationMinutes: 30,
      participants: ["host"],
      required: ["guest"],
      busy: [availability("host")]
    )
    XCTAssertThrowsError(
      try engine.feasibleCandidates(for: requiredNotSelectedRequest)
    ) {
      XCTAssertEqual(
        $0 as? SchedulingInputError,
        .requiredParticipantNotSelected(participantID: "guest")
      )
    }
  }

  private func makeRequest(
    ranges: [CandidateRange],
    latestCandidateEnd: Date = .distantFuture,
    durationMinutes: Int,
    participants: [String],
    required: Set<String>,
    busy: [ParticipantAvailability],
    overrides: ParticipantAvailabilityOverrides? = nil
  ) -> FeasibilityRequest {
    FeasibilityRequest(
      candidateRanges: ranges,
      latestCandidateEnd: latestCandidateEnd,
      durationMinutes: durationMinutes,
      participantIDs: participants,
      requiredParticipantIDs: required,
      availabilities: busy,
      currentUserAvailabilityOverrides: overrides
    )
  }

  private func range(
    _ id: String,
    _ startHour: Int,
    _ startMinute: Int,
    _ endHour: Int,
    _ endMinute: Int
  ) -> CandidateRange {
    CandidateRange(
      id: id,
      interval: interval(startHour, startMinute, endHour, endMinute)
    )
  }

  private func availability(
    _ participantID: String,
    _ busyIntervals: [SchedulingInterval] = []
  ) -> ParticipantAvailability {
    ParticipantAvailability(
      participantID: participantID,
      busyIntervals: busyIntervals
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

  private func date(_ hour: Int, _ minute: Int) -> Date {
    Date(
      timeIntervalSinceReferenceDate: TimeInterval(
        hour * 60 * 60 + minute * 60
      )
    )
  }
}

private extension FeasibilityResult {
  var candidates: [FeasibleCandidate]? {
    selectableCandidates.isEmpty ? nil : selectableCandidates
  }
}
