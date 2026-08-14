import Foundation
import SchedulingEngine

enum EventSearchHorizonPreset: String, CaseIterable, Hashable, Sendable {
  case todayIncludedThreeDays
  case todayIncludedOneWeek
  case todayIncludedTwoWeeks
  case custom

  var dayCount: Int? {
    switch self {
    case .todayIncludedThreeDays:
      3
    case .todayIncludedOneWeek:
      7
    case .todayIncludedTwoWeeks:
      14
    case .custom:
      nil
    }
  }
}

struct EventCandidateRangeDraft: Identifiable, Hashable, Sendable {
  let id: UUID
  var start: Date
  var end: Date
}

struct EventCandidateDayOverride: Identifiable, Hashable, Sendable {
  var id: Date { day }
  let day: Date
  var ranges: [EventCandidateRangeDraft]
}

enum EventAvailabilityOverrideStatus: String, CaseIterable, Hashable, Sendable {
  case automatic
  case available
  case unavailable

  var schedulingValue: AvailabilityOverrideStatus {
    switch self {
    case .automatic:
      .automatic
    case .available:
      .available
    case .unavailable:
      .unavailable
    }
  }
}

struct EventAvailabilityOverride: Identifiable, Hashable, Sendable {
  var id: Date { cellStart }
  let cellStart: Date
  var status: EventAvailabilityOverrideStatus
}

struct EventSchedulingScope: Hashable, Sendable {
  var searchStartDay: Date
  var preset: EventSearchHorizonPreset
  var latestCandidateEnd: Date
  var rangeOverrides: [EventCandidateDayOverride]
  var availabilityOverrides: [EventAvailabilityOverride]
}

struct EventSchedulingMaterialization: Hashable, Sendable {
  let searchStartDay: Date
  let searchThroughDay: Date?
  let evaluationNow: Date
  let notBefore: Date
  let candidateRanges: [CandidateRange]
  let availabilityOverrides: [AvailabilityOverrideCell]
}

enum EventSchedulingScopeError: Error, Equatable, Sendable {
  case invalidSearchStartDay
  case invalidLatestCandidateEnd
  case deadlineExpired
  case searchHorizonExceedsMaximumDays
  case duplicateRangeOverrideDay(Date)
  case invalidRangeOverride(UUID)
  case rangeOverrideCrossesSeoulDate(UUID)
  case unalignedRangeOverride(UUID)
  case duplicateAvailabilityOverrideCell(Date)
  case invalidAvailabilityOverrideCell(Date)
  case unalignedAvailabilityOverrideCell(Date)
}

struct EventSchedulingScopeMaterializer: Sendable {
  static let maximumDayCount = 14

  let calendar: Calendar

  init(calendar: Calendar = MoyeobaTime.seoulCalendar()) {
    self.calendar = calendar
  }

  func defaultScope(
    capturedNow: Date,
    preset: EventSearchHorizonPreset = .todayIncludedThreeDays
  ) -> EventSchedulingScope {
    let searchStartDay = calendar.startOfDay(for: capturedNow)
    guard
      let latestCandidateEnd = presetLatestCandidateEnd(
        preset: preset,
        searchStartDay: searchStartDay
      )
    else {
      preconditionFailure("A default scheduling preset must have a day count")
    }
    return EventSchedulingScope(
      searchStartDay: searchStartDay,
      preset: preset,
      latestCandidateEnd: latestCandidateEnd,
      rangeOverrides: [],
      availabilityOverrides: []
    )
  }

  func applying(
    preset: EventSearchHorizonPreset,
    to scope: EventSchedulingScope
  ) -> EventSchedulingScope {
    var updatedScope = scope
    updatedScope.preset = preset
    if let latestCandidateEnd = presetLatestCandidateEnd(
      preset: preset,
      searchStartDay: scope.searchStartDay
    ) {
      updatedScope.latestCandidateEnd = latestCandidateEnd
    }
    return pruningHorizonValues(updatedScope)
  }

  func refreshingForToday(
    _ scope: EventSchedulingScope,
    now: Date
  ) -> EventSchedulingScope {
    var refreshedScope = scope
    refreshedScope.searchStartDay = calendar.startOfDay(for: now)
    if let latestCandidateEnd = presetLatestCandidateEnd(
      preset: scope.preset,
      searchStartDay: refreshedScope.searchStartDay
    ) {
      refreshedScope.latestCandidateEnd = latestCandidateEnd
    }
    return pruningOutOfScopeValues(
      pruningHorizonValues(refreshedScope),
      evaluationNow: now
    )
  }

  func searchThroughDay(for scope: EventSchedulingScope) throws -> Date? {
    try validateBoundaryDates(scope)
    let capDay = calendar.startOfDay(for: scope.latestCandidateEnd)
    if scope.latestCandidateEnd == capDay {
      return calendar.date(byAdding: .day, value: -1, to: capDay)
    }
    return capDay
  }

  func materialize(
    _ scope: EventSchedulingScope,
    evaluationNow: Date
  ) throws -> EventSchedulingMaterialization {
    try validateBoundaryDates(scope)
    guard evaluationNow.timeIntervalSinceReferenceDate.isFinite else {
      throw EventSchedulingScopeError.invalidLatestCandidateEnd
    }

    let searchThroughDay = try searchThroughDay(for: scope)
    try validateHorizon(
      searchStartDay: scope.searchStartDay,
      searchThroughDay: searchThroughDay
    )
    let overridesByDay = try canonicalOverridesByDay(scope.rangeOverrides)
    let notBefore = ceilTo30Minutes(evaluationNow)
    let evaluationDay = calendar.startOfDay(for: evaluationNow)
    guard scope.latestCandidateEnd > notBefore else {
      throw EventSchedulingScopeError.deadlineExpired
    }
    var candidateRanges: [CandidateRange] = []

    if let searchThroughDay, searchThroughDay >= scope.searchStartDay {
      var day = max(scope.searchStartDay, evaluationDay)
      while day <= searchThroughDay {
        let rawRanges: [SchedulingInterval]
        if let overrideRanges = overridesByDay[day] {
          rawRanges = overrideRanges
        } else {
          rawRanges = [try defaultRange(on: day)]
        }

        for rawRange in rawRanges {
          let start =
            day == evaluationDay
            ? max(rawRange.start, notBefore)
            : rawRange.start
          guard start < rawRange.end else { continue }
          let interval = SchedulingInterval(start: start, end: rawRange.end)
          candidateRanges.append(
            CandidateRange(
              id: sourceRangeID(for: interval),
              interval: interval
            )
          )
        }

        guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day)
        else {
          throw EventSchedulingScopeError.invalidSearchStartDay
        }
        day = nextDay
      }
    }

    // Resume keeps the durable overrides intact, but cells that became past
    // since creation are no longer part of the effective scheduling problem.
    let effectiveAvailabilityOverrides = scope.availabilityOverrides.filter {
      $0.cellStart >= notBefore
    }
    let availabilityOverrides = try canonicalAvailabilityOverrides(
      effectiveAvailabilityOverrides,
      candidateRanges: candidateRanges,
      latestCandidateEnd: scope.latestCandidateEnd
    )
    return EventSchedulingMaterialization(
      searchStartDay: scope.searchStartDay,
      searchThroughDay: searchThroughDay,
      evaluationNow: evaluationNow,
      notBefore: notBefore,
      candidateRanges: candidateRanges,
      availabilityOverrides: availabilityOverrides
    )
  }

  func ceilTo30Minutes(_ date: Date) -> Date {
    let minuteStart =
      calendar.dateInterval(of: .minute, for: date)?.start
      ?? date
    let minute = calendar.component(.minute, from: minuteStart)
    if date == minuteStart, minute.isMultiple(of: SchedulingEngine.slotMinutes) {
      return date
    }
    let minutesToAdd =
      SchedulingEngine.slotMinutes
      - minute % SchedulingEngine.slotMinutes
    guard
      let boundary = calendar.date(
        byAdding: .minute,
        value: minutesToAdd,
        to: minuteStart
      )
    else {
      preconditionFailure("A finite date must have a next 30-minute boundary")
    }
    return boundary
  }

  func horizonDays(for scope: EventSchedulingScope) -> [Date] {
    guard let throughDay = try? searchThroughDay(for: scope),
      throughDay >= scope.searchStartDay
    else {
      return []
    }
    var days: [Date] = []
    var day = scope.searchStartDay
    while day <= throughDay, days.count < Self.maximumDayCount {
      days.append(day)
      guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day)
      else { break }
      day = nextDay
    }
    return days
  }

  func maximumCustomLatestCandidateEnd(
    searchStartDay: Date
  ) -> Date {
    guard
      let boundary = calendar.date(
        byAdding: .day,
        value: Self.maximumDayCount,
        to: searchStartDay
      )
    else {
      preconditionFailure("A 14-day horizon boundary must be constructible")
    }
    return boundary
  }

  func pruningOutOfScopeValues(
    _ scope: EventSchedulingScope,
    evaluationNow: Date
  ) -> EventSchedulingScope {
    var prunedScope = pruningHorizonValues(scope)
    var scopeWithoutAvailabilityOverrides = prunedScope
    scopeWithoutAvailabilityOverrides.availabilityOverrides = []
    guard
      let materialization = try? materialize(
        scopeWithoutAvailabilityOverrides,
        evaluationNow: evaluationNow
      )
    else {
      return prunedScope
    }
    return pruningAvailabilityOverrides(
      in: prunedScope,
      candidateRanges: materialization.candidateRanges
    )
  }

  func pruningOutOfScopeValues(
    _ scope: EventSchedulingScope,
    using materialization: EventSchedulingMaterialization
  ) -> EventSchedulingScope {
    pruningAvailabilityOverrides(
      in: pruningHorizonValues(scope),
      candidateRanges: materialization.candidateRanges
    )
  }

  private func pruningAvailabilityOverrides(
    in scope: EventSchedulingScope,
    candidateRanges: [CandidateRange]
  ) -> EventSchedulingScope {
    var prunedScope = scope
    let latestCandidateEnd = scope.latestCandidateEnd
    prunedScope.availabilityOverrides = prunedScope.availabilityOverrides.filter {
      availabilityOverride in
      availabilityOverride.cellStart < latestCandidateEnd
        && candidateRanges.contains(where: { range in
          range.interval.start <= availabilityOverride.cellStart
            && availabilityOverride.cellStart < range.interval.end
        })
    }
    return prunedScope
  }

  private func presetLatestCandidateEnd(
    preset: EventSearchHorizonPreset,
    searchStartDay: Date
  ) -> Date? {
    guard let dayCount = preset.dayCount,
      let lastDay = calendar.date(
        byAdding: .day,
        value: dayCount - 1,
        to: searchStartDay
      ),
      let end = calendar.date(
        bySettingHour: 18,
        minute: 0,
        second: 0,
        of: lastDay
      )
    else {
      return nil
    }
    return end
  }

  private func pruningHorizonValues(
    _ scope: EventSchedulingScope
  ) -> EventSchedulingScope {
    let resolvedThroughDay: Date?
    do {
      resolvedThroughDay = try searchThroughDay(for: scope)
    } catch {
      return scope
    }
    var prunedScope = scope
    guard let throughDay = resolvedThroughDay else {
      prunedScope.rangeOverrides = []
      prunedScope.availabilityOverrides = []
      return prunedScope
    }
    prunedScope.rangeOverrides = scope.rangeOverrides.filter {
      $0.day >= scope.searchStartDay
        && $0.day <= throughDay
    }
    prunedScope.availabilityOverrides = scope.availabilityOverrides.filter {
      let day = calendar.startOfDay(for: $0.cellStart)
      return day >= scope.searchStartDay
        && day <= throughDay
        && $0.cellStart < scope.latestCandidateEnd
    }
    return prunedScope
  }

  private func validateBoundaryDates(
    _ scope: EventSchedulingScope
  ) throws {
    guard scope.searchStartDay.timeIntervalSinceReferenceDate.isFinite,
      calendar.startOfDay(for: scope.searchStartDay) == scope.searchStartDay
    else {
      throw EventSchedulingScopeError.invalidSearchStartDay
    }
    guard scope.latestCandidateEnd.timeIntervalSinceReferenceDate.isFinite else {
      throw EventSchedulingScopeError.invalidLatestCandidateEnd
    }
  }

  private func validateHorizon(
    searchStartDay: Date,
    searchThroughDay: Date?
  ) throws {
    guard let searchThroughDay, searchThroughDay >= searchStartDay else {
      return
    }
    guard
      let dayDistance = calendar.dateComponents(
        [.day],
        from: searchStartDay,
        to: searchThroughDay
      ).day,
      dayDistance < Self.maximumDayCount
    else {
      throw EventSchedulingScopeError.searchHorizonExceedsMaximumDays
    }
  }

  private func defaultRange(on day: Date) throws -> SchedulingInterval {
    guard
      let start = calendar.date(
        bySettingHour: 9,
        minute: 0,
        second: 0,
        of: day
      ),
      let end = calendar.date(
        bySettingHour: 18,
        minute: 0,
        second: 0,
        of: day
      )
    else {
      throw EventSchedulingScopeError.invalidSearchStartDay
    }
    return SchedulingInterval(start: start, end: end)
  }

  private func canonicalOverridesByDay(
    _ overrides: [EventCandidateDayOverride]
  ) throws -> [Date: [SchedulingInterval]] {
    var result: [Date: [SchedulingInterval]] = [:]
    for override in overrides {
      let day = calendar.startOfDay(for: override.day)
      guard day == override.day else {
        throw EventSchedulingScopeError.invalidSearchStartDay
      }
      guard result[day] == nil else {
        throw EventSchedulingScopeError.duplicateRangeOverrideDay(day)
      }
      var ranges: [SchedulingInterval] = []
      for range in override.ranges {
        guard range.start.timeIntervalSinceReferenceDate.isFinite,
          range.end.timeIntervalSinceReferenceDate.isFinite,
          range.start < range.end
        else {
          throw EventSchedulingScopeError.invalidRangeOverride(range.id)
        }
        guard calendar.isDate(range.start, inSameDayAs: day),
          calendar.isDate(range.end, inSameDayAs: day)
        else {
          throw EventSchedulingScopeError.rangeOverrideCrossesSeoulDate(
            range.id
          )
        }
        guard isSlotAligned(range.start), isSlotAligned(range.end) else {
          throw EventSchedulingScopeError.unalignedRangeOverride(range.id)
        }
        ranges.append(SchedulingInterval(start: range.start, end: range.end))
      }
      result[day] = merge(ranges)
    }
    return result
  }

  private func canonicalAvailabilityOverrides(
    _ overrides: [EventAvailabilityOverride],
    candidateRanges: [CandidateRange],
    latestCandidateEnd: Date
  ) throws -> [AvailabilityOverrideCell] {
    var statusesByStart: [Date: EventAvailabilityOverrideStatus] = [:]
    for override in overrides {
      guard override.cellStart.timeIntervalSinceReferenceDate.isFinite else {
        throw EventSchedulingScopeError.invalidAvailabilityOverrideCell(
          override.cellStart
        )
      }
      guard isSlotAligned(override.cellStart) else {
        throw EventSchedulingScopeError.unalignedAvailabilityOverrideCell(
          override.cellStart
        )
      }
      guard
        statusesByStart.updateValue(
          override.status,
          forKey: override.cellStart
        ) == nil
      else {
        throw EventSchedulingScopeError.duplicateAvailabilityOverrideCell(
          override.cellStart
        )
      }
    }

    return statusesByStart.keys.sorted().compactMap { cellStart in
      guard cellStart < latestCandidateEnd,
        candidateRanges.contains(where: {
          $0.interval.start <= cellStart && cellStart < $0.interval.end
        }),
        let status = statusesByStart[cellStart],
        status != .automatic
      else {
        return nil
      }
      return AvailabilityOverrideCell(
        start: cellStart,
        status: status.schedulingValue
      )
    }
  }

  private func sourceRangeID(for interval: SchedulingInterval) -> String {
    let components = calendar.dateComponents(
      [.year, .month, .day, .hour, .minute],
      from: interval.start
    )
    let endComponents = calendar.dateComponents([.hour, .minute], from: interval.end)
    let startMinute = (components.hour ?? 0) * 60 + (components.minute ?? 0)
    let endMinute = (endComponents.hour ?? 0) * 60 + (endComponents.minute ?? 0)
    return String(
      format: "%04d%02d%02d-%04d-%04d",
      components.year ?? 0,
      components.month ?? 0,
      components.day ?? 0,
      startMinute,
      endMinute
    )
  }

  private func isSlotAligned(_ date: Date) -> Bool {
    date == ceilTo30Minutes(date)
  }

  private func merge(
    _ intervals: [SchedulingInterval]
  ) -> [SchedulingInterval] {
    let sorted = intervals.sorted {
      $0.start == $1.start ? $0.end < $1.end : $0.start < $1.start
    }
    var result: [SchedulingInterval] = []
    for interval in sorted {
      guard let last = result.last else {
        result.append(interval)
        continue
      }
      if interval.start <= last.end {
        result[result.count - 1] = SchedulingInterval(
          start: last.start,
          end: max(last.end, interval.end)
        )
      } else {
        result.append(interval)
      }
    }
    return result
  }
}
