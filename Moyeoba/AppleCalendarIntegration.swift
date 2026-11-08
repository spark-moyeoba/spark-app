import EventKit
import EventKitUI
import Foundation
import SchedulingEngine
import SwiftUI

enum AppleCalendarAuthorization: Hashable, Sendable {
  case notDetermined
  case denied
  case restricted
  case writeOnly
  case fullAccess
}

enum AppleCalendarSourceState: Equatable, Sendable {
  case notIncluded
  case requestingAccess
  case ready
  case fetching
  case included
  case unavailable(AppleCalendarAuthorization)
  case fetchFailed(usingManualFallback: Bool)
}

struct AppleCalendarQueryRange: Hashable, Sendable {
  let start: Date
  let end: Date

  init?(start: Date, end: Date) {
    guard start.timeIntervalSinceReferenceDate.isFinite,
      end.timeIntervalSinceReferenceDate.isFinite,
      start < end
    else {
      return nil
    }
    self.start = start
    self.end = end
  }
}

enum AppleCalendarQueryPlanner {
  static func queryRanges(
    for candidateRanges: [SchedulingInterval],
    bufferMinutes: Int = SchedulingEngine.bufferMinutes
  ) -> [AppleCalendarQueryRange] {
    let buffer = TimeInterval(bufferMinutes * 60)
    let expanded = candidateRanges.compactMap { interval in
      AppleCalendarQueryRange(
        start: interval.start.addingTimeInterval(-buffer),
        end: interval.end.addingTimeInterval(buffer)
      )
    }.sorted {
      if $0.start != $1.start { return $0.start < $1.start }
      return $0.end < $1.end
    }

    var merged: [AppleCalendarQueryRange] = []
    for range in expanded {
      guard let last = merged.last else {
        merged.append(range)
        continue
      }
      guard range.start <= last.end else {
        merged.append(range)
        continue
      }
      merged[merged.count - 1] = AppleCalendarQueryRange(
        start: last.start,
        end: max(last.end, range.end)
      )!
    }
    return merged
  }
}

enum AppleCalendarEventAvailability: Hashable, Sendable {
  case free
  case tentative
  case busy
  case unavailable
  case notSupported
}

/// A privacy-minimized projection made immediately at the EventKit boundary.
/// It intentionally has no title, location, notes, attendees, or identifier.
struct AppleCalendarEventProjection: Hashable, Sendable {
  let start: Date
  let end: Date
  let isCancelled: Bool
  let availability: AppleCalendarEventAvailability
}

enum AppleCalendarBusyProjectionAdapter {
  static func busyIntervals(
    from events: [AppleCalendarEventProjection],
    clippedTo queryRange: AppleCalendarQueryRange
  ) -> [BusyInterval] {
    let projected = events.compactMap { event -> BusyInterval? in
      guard !event.isCancelled, event.availability != .free else {
        return nil
      }
      return try? BusyInterval(
        start: max(event.start, queryRange.start),
        end: min(event.end, queryRange.end)
      )
    }
    return merged(projected)
  }

  static func merged(_ intervals: [BusyInterval]) -> [BusyInterval] {
    let sorted = intervals.sorted {
      if $0.start != $1.start { return $0.start < $1.start }
      return $0.end < $1.end
    }
    var result: [BusyInterval] = []
    for interval in sorted {
      guard let last = result.last else {
        result.append(interval)
        continue
      }
      guard interval.start <= last.end else {
        result.append(interval)
        continue
      }
      result[result.count - 1] = try! BusyInterval(
        start: last.start,
        end: max(last.end, interval.end)
      )
    }
    return result
  }
}

enum AppleCalendarBusyProviderError: Error, Equatable, Sendable {
  case authorizationChanged
}

@MainActor
protocol AppleCalendarBusyProviding: AnyObject {
  func authorizationStatus() -> AppleCalendarAuthorization
  func requestFullAccess() async throws -> AppleCalendarAuthorization
  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval]
}

private actor AppleCalendarEventQueryActor {
  private let eventStore = EKEventStore()

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) throws -> [BusyInterval] {
    var intervals: [BusyInterval] = []
    for queryRange in queryRanges {
      try Task.checkCancellation()
      let predicate = eventStore.predicateForEvents(
        withStart: queryRange.start,
        end: queryRange.end,
        calendars: nil
      )
      let projections = eventStore.events(matching: predicate).filter { event in
        // App-owned mirrors are already represented by local schedules/server
        // attendance. Including them here would block an event's own reschedule.
        !(event.url?.scheme == "moyeoba" && event.url?.host == "calendar")
      }.map { event in
        AppleCalendarEventProjection(
          start: event.startDate,
          end: event.endDate,
          isCancelled: event.status == .canceled,
          availability: Self.availability(from: event.availability)
        )
      }
      intervals.append(
        contentsOf: AppleCalendarBusyProjectionAdapter.busyIntervals(
          from: projections,
          clippedTo: queryRange
        )
      )
    }
    return AppleCalendarBusyProjectionAdapter.merged(intervals)
  }

  private static func availability(
    from availability: EKEventAvailability
  ) -> AppleCalendarEventAvailability {
    switch availability {
    case .free:
      .free
    case .tentative:
      .tentative
    case .busy:
      .busy
    case .unavailable:
      .unavailable
    case .notSupported:
      .notSupported
    @unknown default:
      .busy
    }
  }
}

@MainActor
final class SystemAppleCalendarBusyProvider: AppleCalendarBusyProviding {
  static let storeChangedNotification = Notification.Name.EKEventStoreChanged

  private let eventStore: EKEventStore
  private let queryActor = AppleCalendarEventQueryActor()

  init(eventStore: EKEventStore = EKEventStore()) {
    self.eventStore = eventStore
  }

  func authorizationStatus() -> AppleCalendarAuthorization {
    Self.authorization(
      from: EKEventStore.authorizationStatus(for: .event)
    )
  }

  func requestFullAccess() async throws -> AppleCalendarAuthorization {
    _ = try await eventStore.requestFullAccessToEvents()
    return authorizationStatus()
  }

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval] {
    guard authorizationStatus() == .fullAccess else {
      throw AppleCalendarBusyProviderError.authorizationChanged
    }

    let intervals = try await queryActor.busyIntervals(in: queryRanges)
    guard authorizationStatus() == .fullAccess else {
      throw AppleCalendarBusyProviderError.authorizationChanged
    }
    return intervals
  }

  private static func authorization(
    from status: EKAuthorizationStatus
  ) -> AppleCalendarAuthorization {
    switch status {
    case .notDetermined:
      .notDetermined
    case .restricted:
      .restricted
    case .denied:
      .denied
    case .writeOnly:
      .writeOnly
    case .fullAccess, .authorized:
      .fullAccess
    @unknown default:
      .denied
    }
  }

}

@MainActor
final class DisconnectedAppleCalendarBusyProvider:
  AppleCalendarBusyProviding
{
  func authorizationStatus() -> AppleCalendarAuthorization {
    .notDetermined
  }

  func requestFullAccess() async throws -> AppleCalendarAuthorization {
    .notDetermined
  }

  func busyIntervals(
    in queryRanges: [AppleCalendarQueryRange]
  ) async throws -> [BusyInterval] {
    []
  }
}

enum AppleCalendarAvailabilityMerger {
  static func merging(
    _ calendarBusyIntervals: [BusyInterval],
    into snapshot: ScheduleSnapshot,
    currentUserID: UUID
  ) -> ScheduleSnapshot {
    var participants = snapshot.participantBusyIntervals
    if let index = participants.firstIndex(where: {
      $0.participantID == currentUserID
    }) {
      participants[index] = ParticipantBusyIntervals(
        participantID: currentUserID,
        intervals: AppleCalendarBusyProjectionAdapter.merged(
          participants[index].intervals + calendarBusyIntervals
        )
      )
    } else {
      participants.append(
        ParticipantBusyIntervals(
          participantID: currentUserID,
          intervals: AppleCalendarBusyProjectionAdapter.merged(
            calendarBusyIntervals
          )
        )
      )
    }
    participants.sort { $0.participantID.uuidString < $1.participantID.uuidString }
    return ScheduleSnapshot(
      currentUserID: snapshot.currentUserID,
      currentUserSchedules: snapshot.currentUserSchedules,
      participantBusyIntervals: participants
    )
  }
}

struct CalendarExportDraft: Hashable, Sendable {
  let title: String
  let start: Date
  let end: Date

  init(schedule: ScheduleBlock) {
    title = schedule.title
    start = schedule.start
    end = schedule.end
  }

  init(event: Event) {
    title = event.title
    start = event.start
    end = event.end
  }
}

@MainActor
struct CalendarEventEditorSheet: UIViewControllerRepresentable {
  let draft: CalendarExportDraft
  let onFinish: () -> Void

  func makeCoordinator() -> Coordinator {
    Coordinator(onFinish: onFinish)
  }

  func makeUIViewController(
    context: Context
  ) -> EKEventEditViewController {
    let eventStore = EKEventStore()
    let event = EKEvent(eventStore: eventStore)
    event.title = draft.title
    event.startDate = draft.start
    event.endDate = draft.end

    let editor = EKEventEditViewController()
    editor.eventStore = eventStore
    editor.event = event
    editor.editViewDelegate = context.coordinator
    return editor
  }

  func updateUIViewController(
    _ uiViewController: EKEventEditViewController,
    context: Context
  ) {}

  @MainActor
  final class Coordinator: NSObject, EKEventEditViewDelegate {
    private let onFinish: () -> Void

    init(onFinish: @escaping () -> Void) {
      self.onFinish = onFinish
    }

    func eventEditViewController(
      _ controller: EKEventEditViewController,
      didCompleteWith action: EKEventEditViewAction
    ) {
      onFinish()
    }
  }
}

enum EventSharePayload {
  static func text(for event: Event, catalog: DemoCatalog) -> String {
    let groupName = EventPresentation.groupName(for: event, catalog: catalog)
    return [
      event.title,
      MoyeobaDateText.interval(start: event.start, end: event.end),
      "그룹: \(groupName)",
    ].joined(separator: "\n")
  }
}
