import Foundation

public struct SchedulingEngine: Sendable {
  public static let slotMinutes = 30
  public static let bufferMinutes = 30

  static let slotSeconds = TimeInterval(slotMinutes * 60)
  static let slotAlignmentToleranceSeconds = slotSeconds * 0.000_000_1
  static let maximumDayScopedIntervalSeconds = TimeInterval(24 * 60 * 60)

  private static let bufferSeconds = TimeInterval(bufferMinutes * 60)

  public init() {}

  public func feasibleCandidates(
    for request: FeasibilityRequest
  ) throws -> FeasibilityResult {
    try validate(request)

    guard !request.candidateRanges.isEmpty else {
      return FeasibilityResult(
        evaluations: [],
        selectableCandidates: [],
        noCandidateReasons: [.noCandidateRanges]
      )
    }

    let busyIntervals = normalizedBusyIntervals(
      from: request.availabilities
    )
    let availabilityOverrides = Dictionary(
      uniqueKeysWithValues: request.currentUserAvailabilityOverrides?.cells.map {
        ($0.start, $0.status)
      } ?? []
    )
    let duration = TimeInterval(request.durationMinutes) * 60
    var evaluations: [CandidateEvaluation] = []
    var selectableCandidates: [FeasibleCandidate] = []
    var noCandidateReasons: Set<NoCandidateReason> = []
    var rejectedForRequiredParticipant = false

    for candidateRange in request.candidateRanges {
      let originalRangeDuration = candidateRange.interval.end.timeIntervalSince(
        candidateRange.interval.start
      )
      guard originalRangeDuration >= duration else {
        noCandidateReasons.insert(.candidateRangeTooShort)
        continue
      }

      let effectiveEnd = min(
        candidateRange.interval.end,
        request.latestCandidateEnd
      )
      guard effectiveEnd.timeIntervalSince(candidateRange.interval.start)
        >= duration
      else {
        noCandidateReasons.insert(.searchHorizonTooShort)
        continue
      }

      var candidateStart = candidateRange.interval.start

      while true {
        let candidateEnd = candidateStart.addingTimeInterval(duration)
        guard Self.isPreciseAdvance(
          from: candidateStart,
          to: candidateEnd,
          by: duration
        ), Self.isSlotAligned(candidateEnd) else {
          throw SchedulingInputError.invalidCandidateRange(
            id: candidateRange.id
          )
        }
        guard candidateEnd <= effectiveEnd else {
          break
        }

        let interval = SchedulingInterval(
          start: candidateStart,
          end: candidateEnd
        )
        let availableParticipantIDs = request.participantIDs.filter {
          participantID in
          isAvailable(
            participantID: participantID,
            during: interval,
            busyIntervals: busyIntervals[participantID] ?? [],
            overrideParticipantID:
              request.currentUserAvailabilityOverrides?.participantID,
            availabilityOverrides: availabilityOverrides
          )
        }
        let availableParticipantIDSet = Set(availableParticipantIDs)
        let unavailableRequiredParticipantIDs = request.requiredParticipantIDs
          .subtracting(availableParticipantIDSet)
          .sorted()
        let evaluation = CandidateEvaluation(
          interval: interval,
          sourceRangeID: candidateRange.id,
          availableParticipantIDs: availableParticipantIDs,
          unavailableRequiredParticipantIDs: unavailableRequiredParticipantIDs,
          totalParticipantCount: request.participantIDs.count,
          requiredParticipantCount: request.requiredParticipantIDs.count
        )
        evaluations.append(evaluation)

        if let candidate = evaluation.feasibleCandidate {
          selectableCandidates.append(candidate)
        } else {
          rejectedForRequiredParticipant = true
        }

        let nextCandidateStart = candidateStart.addingTimeInterval(
          Self.slotSeconds
        )
        guard Self.isPreciseAdvance(
          from: candidateStart,
          to: nextCandidateStart,
          by: Self.slotSeconds
        ), Self.isSlotAligned(nextCandidateStart) else {
          throw SchedulingInputError.invalidCandidateRange(
            id: candidateRange.id
          )
        }
        candidateStart = nextCandidateStart
      }
    }

    if selectableCandidates.isEmpty {
      if rejectedForRequiredParticipant {
        noCandidateReasons.insert(.requiredParticipantUnavailable)
      }
    }

    return FeasibilityResult(
      evaluations: evaluations,
      selectableCandidates: selectableCandidates,
      noCandidateReasons: selectableCandidates.isEmpty
        ? noCandidateReasons : []
    )
  }

  private func validate(_ request: FeasibilityRequest) throws {
    guard request.durationMinutes >= Self.slotMinutes,
      request.durationMinutes.isMultiple(of: Self.slotMinutes)
    else {
      throw SchedulingInputError.invalidDuration(
        minutes: request.durationMinutes
      )
    }

    guard request.latestCandidateEnd.timeIntervalSinceReferenceDate.isFinite
    else {
      throw SchedulingInputError.invalidLatestCandidateEnd
    }

    var candidateRangeIDs: Set<String> = []
    for candidateRange in request.candidateRanges {
      guard candidateRangeIDs.insert(candidateRange.id).inserted else {
        throw SchedulingInputError.duplicateCandidateRangeID(
          candidateRange.id
        )
      }
      guard Self.isValid(candidateRange.interval),
        Self.hasDayScopedSpan(candidateRange.interval),
        Self.canAdvanceSlot(from: candidateRange.interval.start)
      else {
        throw SchedulingInputError.invalidCandidateRange(
          id: candidateRange.id
        )
      }
      guard Self.isSlotAligned(candidateRange.interval.start),
        Self.isSlotAligned(candidateRange.interval.end)
      else {
        throw SchedulingInputError.unalignedCandidateRange(
          id: candidateRange.id
        )
      }
    }

    var selectedParticipantIDs: Set<String> = []
    for participantID in request.participantIDs {
      guard selectedParticipantIDs.insert(participantID).inserted else {
        throw SchedulingInputError.duplicateParticipantID(participantID)
      }
    }

    for requiredParticipantID in request.requiredParticipantIDs.sorted() {
      guard selectedParticipantIDs.contains(requiredParticipantID) else {
        throw SchedulingInputError.requiredParticipantNotSelected(
          participantID: requiredParticipantID
        )
      }
    }

    var availabilityParticipantIDs: Set<String> = []
    for availability in request.availabilities {
      guard availabilityParticipantIDs.insert(
        availability.participantID
      ).inserted else {
        throw SchedulingInputError.duplicateAvailabilityParticipantID(
          availability.participantID
        )
      }

      for (index, busyInterval) in availability.busyIntervals.enumerated() {
        guard Self.isValid(busyInterval) else {
          throw SchedulingInputError.invalidBusyInterval(
            participantID: availability.participantID,
            index: index
          )
        }
      }
    }

    for participantID in request.participantIDs {
      guard availabilityParticipantIDs.contains(participantID) else {
        throw SchedulingInputError.missingAvailability(
          participantID: participantID
        )
      }
    }

    if let overrides = request.currentUserAvailabilityOverrides {
      guard selectedParticipantIDs.contains(overrides.participantID) else {
        throw SchedulingInputError.availabilityOverrideParticipantNotSelected(
          overrides.participantID
        )
      }
      var cellStarts: Set<Date> = []
      for (index, cell) in overrides.cells.enumerated() {
        guard cell.start.timeIntervalSinceReferenceDate.isFinite,
          Self.canAdvanceSlot(from: cell.start)
        else {
          throw SchedulingInputError.invalidAvailabilityOverrideCell(
            index: index
          )
        }
        guard Self.isSlotAligned(cell.start) else {
          throw SchedulingInputError.unalignedAvailabilityOverrideCell(
            index: index
          )
        }
        guard cellStarts.insert(cell.start).inserted else {
          throw SchedulingInputError.duplicateAvailabilityOverrideCell(
            cell.start
          )
        }
      }
    }
  }

  private func isAvailable(
    participantID: String,
    during interval: SchedulingInterval,
    busyIntervals: [SchedulingInterval],
    overrideParticipantID: String?,
    availabilityOverrides: [Date: AvailabilityOverrideStatus]
  ) -> Bool {
    guard participantID == overrideParticipantID else {
      return !busyIntervals.contains { Self.overlaps(interval, $0) }
    }

    var cellStart = interval.start
    while cellStart < interval.end {
      let cellEnd = cellStart.addingTimeInterval(Self.slotSeconds)
      let status = availabilityOverrides[cellStart] ?? .automatic
      switch status {
      case .available:
        break
      case .unavailable:
        return false
      case .automatic:
        let cell = SchedulingInterval(start: cellStart, end: cellEnd)
        if busyIntervals.contains(where: { Self.overlaps(cell, $0) }) {
          return false
        }
      }
      cellStart = cellEnd
    }
    return true
  }

  private func normalizedBusyIntervals(
    from availabilities: [ParticipantAvailability]
  ) -> [String: [SchedulingInterval]] {
    Dictionary(
      uniqueKeysWithValues: availabilities.map { availability in
        let mergedIntervals = Self.merge(availability.busyIntervals)
        let bufferedIntervals = mergedIntervals.map { interval in
          SchedulingInterval(
            start: interval.start.addingTimeInterval(-Self.bufferSeconds),
            end: interval.end.addingTimeInterval(Self.bufferSeconds)
          )
        }
        return (
          availability.participantID,
          Self.merge(bufferedIntervals)
        )
      }
    )
  }

  private static func merge(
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

  static func isValid(_ interval: SchedulingInterval) -> Bool {
    interval.start.timeIntervalSinceReferenceDate.isFinite
      && interval.end.timeIntervalSinceReferenceDate.isFinite
      && interval.start < interval.end
  }

  static func isSlotAligned(_ date: Date) -> Bool {
    let remainder = date.timeIntervalSinceReferenceDate
      .truncatingRemainder(dividingBy: slotSeconds)
    let distanceToBoundary = min(
      abs(remainder),
      abs(slotSeconds - abs(remainder))
    )
    return remainder.isFinite
      && distanceToBoundary < slotAlignmentToleranceSeconds
  }

  static func hasDayScopedSpan(
    _ interval: SchedulingInterval
  ) -> Bool {
    let span = interval.end.timeIntervalSince(interval.start)
    return span.isFinite && span <= maximumDayScopedIntervalSeconds
  }

  private static func canAdvanceSlot(from date: Date) -> Bool {
    let nextDate = date.addingTimeInterval(slotSeconds)
    return isPreciseAdvance(from: date, to: nextDate, by: slotSeconds)
  }

  private static func isPreciseAdvance(
    from start: Date,
    to end: Date,
    by expectedInterval: TimeInterval
  ) -> Bool {
    let actualInterval = end.timeIntervalSince(start)
    return end.timeIntervalSinceReferenceDate.isFinite
      && actualInterval.isFinite
      && abs(actualInterval - expectedInterval)
        < slotAlignmentToleranceSeconds
  }

  private static func overlaps(
    _ lhs: SchedulingInterval,
    _ rhs: SchedulingInterval
  ) -> Bool {
    lhs.start < rhs.end && rhs.start < lhs.end
  }
}
