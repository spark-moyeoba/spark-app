import Foundation

public struct SchedulingEngine: Sendable {
  public static let slotMinutes = 30
  public static let bufferMinutes = 30

  private static let slotSeconds = TimeInterval(slotMinutes * 60)
  private static let bufferSeconds = TimeInterval(bufferMinutes * 60)

  public init() {}

  public func feasibleCandidates(
    for request: FeasibilityRequest
  ) throws -> FeasibilityResult {
    try validate(request)

    guard !request.candidateRanges.isEmpty else {
      return .noCandidates(reasons: [.noCandidateRanges])
    }

    let busyIntervals = normalizedBusyIntervals(
      from: request.availabilities
    )
    let duration = TimeInterval(request.durationMinutes * 60)
    var candidates: [FeasibleCandidate] = []
    var noCandidateReasons: Set<NoCandidateReason> = []
    var rejectedForRequiredParticipant = false

    for candidateRange in request.candidateRanges {
      guard candidateRange.interval.end.timeIntervalSince(
        candidateRange.interval.start
      ) >= duration else {
        noCandidateReasons.insert(.candidateRangeTooShort)
        continue
      }

      var candidateStart = candidateRange.interval.start

      while candidateStart.addingTimeInterval(duration)
        <= candidateRange.interval.end
      {
        let interval = SchedulingInterval(
          start: candidateStart,
          end: candidateStart.addingTimeInterval(duration)
        )
        let availableParticipantIDs = request.participantIDs.filter {
          participantID in
          !(busyIntervals[participantID] ?? []).contains {
            Self.overlaps(interval, $0)
          }
        }
        let availableParticipantIDSet = Set(availableParticipantIDs)

        if request.requiredParticipantIDs.isSubset(
          of: availableParticipantIDSet
        ) {
          candidates.append(
            FeasibleCandidate(
              interval: interval,
              sourceRangeID: candidateRange.id,
              availableParticipantIDs: availableParticipantIDs,
              totalParticipantCount: request.participantIDs.count,
              requiredParticipantCount: request.requiredParticipantIDs.count
            )
          )
        } else {
          rejectedForRequiredParticipant = true
        }

        candidateStart = candidateStart.addingTimeInterval(Self.slotSeconds)
      }
    }

    if candidates.isEmpty {
      if rejectedForRequiredParticipant {
        noCandidateReasons.insert(.requiredParticipantUnavailable)
      }
      return .noCandidates(reasons: noCandidateReasons)
    }

    return .candidates(candidates)
  }

  private func validate(_ request: FeasibilityRequest) throws {
    guard request.durationMinutes >= Self.slotMinutes,
      request.durationMinutes.isMultiple(of: Self.slotMinutes)
    else {
      throw SchedulingInputError.invalidDuration(
        minutes: request.durationMinutes
      )
    }

    var candidateRangeIDs: Set<String> = []
    for candidateRange in request.candidateRanges {
      guard candidateRangeIDs.insert(candidateRange.id).inserted else {
        throw SchedulingInputError.duplicateCandidateRangeID(
          candidateRange.id
        )
      }
      guard Self.isValid(candidateRange.interval) else {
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

  private static func isValid(_ interval: SchedulingInterval) -> Bool {
    interval.start.timeIntervalSinceReferenceDate.isFinite
      && interval.end.timeIntervalSinceReferenceDate.isFinite
      && interval.start < interval.end
  }

  private static func isSlotAligned(_ date: Date) -> Bool {
    let slot = date.timeIntervalSinceReferenceDate / slotSeconds
    return abs(slot.rounded() - slot) < 0.000_000_1
  }

  private static func overlaps(
    _ lhs: SchedulingInterval,
    _ rhs: SchedulingInterval
  ) -> Bool {
    lhs.start < rhs.end && rhs.start < lhs.end
  }
}
