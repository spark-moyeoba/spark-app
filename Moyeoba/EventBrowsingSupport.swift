import Foundation
import Observation
import SchedulingEngine
import SwiftUI
import UIKit

enum EventBrowsingRoute: Hashable {
  case detail(UUID)
  case group(UUID)
}

enum EventPresentation {
  static func attendanceText(
    for event: Event,
    currentUserID: UUID
  ) -> String {
    statusText(event.participant(withID: currentUserID)?.status)
  }

  static func statusText(_ status: AttendanceStatus?) -> String {
    switch status {
    case .attending:
      "참여 중"
    case .waitlisted:
      "대기 중"
    case nil:
      "미참여"
    }
  }

  static func statusSymbolName(_ status: AttendanceStatus?) -> String {
    switch status {
    case .attending:
      "checkmark.circle"
    case .waitlisted:
      "hourglass"
    case nil:
      "person.crop.circle"
    }
  }

  static func waitlistStateText(
    for event: Event,
    participantID: UUID
  ) -> String? {
    guard let entry = event.waitlistEntry(for: participantID) else {
      return nil
    }
    return waitlistStateText(entry.status)
  }

  static func waitlistStateText(_ status: WaitlistEntryStatus) -> String {
    switch status {
    case .requested:
      "승인 대기"
    case .approved:
      "승인됨 · 좌석 대기"
    case .offered(let expiresAt):
      "참석 제안 중, 응답 기한 \(MoyeobaDateText.dateAndTime(expiresAt))"
    }
  }

  static func waitlistStateSymbolName(_ status: WaitlistEntryStatus) -> String {
    switch status {
    case .requested:
      "clock"
    case .approved:
      "checkmark.seal"
    case .offered:
      "envelope"
    }
  }

  static func capacityText(for event: Event) -> String {
    guard let capacity = event.capacity else {
      return "참여 \(event.attendingCount)명 · 정원 없음"
    }
    return "참여 \(event.attendingCount)명, 제안 예약 \(event.activeOfferCount)명, 정원 \(capacity)명"
  }

  static func creatorName(
    for event: Event,
    catalog: DemoCatalog
  ) -> String {
    catalog.user(withID: event.creatorID)?.displayName ?? "알 수 없음"
  }

  static func creatorText(
    for event: Event,
    catalog: DemoCatalog,
    currentUserID: UUID
  ) -> String {
    if event.creatorID == currentUserID {
      return "내가 만든 모임"
    }
    return "주최자 \(creatorName(for: event, catalog: catalog))"
  }

  static func groupName(
    for event: Event,
    catalog: DemoCatalog
  ) -> String {
    catalog.groups.first(where: { $0.id == event.groupID })?.name
      ?? "알 수 없는 그룹"
  }

  static func accessibilitySummary(
    for event: Event,
    catalog: DemoCatalog,
    currentUserID: UUID
  ) -> String {
    var facts = [
      MoyeobaDateText.interval(start: event.start, end: event.end),
      "그룹 \(groupName(for: event, catalog: catalog))",
      "내 상태 \(attendanceText(for: event, currentUserID: currentUserID))",
    ]
    if let location = event.location {
      facts.insert("장소 \(location)", at: 1)
    }
    if let waitlistState = waitlistStateText(
      for: event,
      participantID: currentUserID
    ) {
      facts.insert("대기 상태 \(waitlistState)", at: 3)
    }
    if event.lifecycle == .cancelled {
      facts.insert("취소된 모임", at: 0)
    }
    return facts.joined(separator: ", ")
  }
}
enum EventBrowsingOrdering {
  static func sorted(_ events: [Event]) -> [Event] {
    events.sorted {
      if $0.start != $1.start {
        return $0.start < $1.start
      }
      if $0.end != $1.end {
        return $0.end < $1.end
      }
      return $0.id.uuidString < $1.id.uuidString
    }
  }
}

struct EventSnapshotFailureView: View {
  let description: String
  let accessibilityIdentifier: String
  let retry: () -> Void

  var body: some View {
    ContentUnavailableView {
      Label("불러오지 못했어요", systemImage: "exclamationmark.triangle")
    } description: {
      Text(description)
    } actions: {
      Button("다시 시도", action: retry)
        .buttonStyle(.borderedProminent)
        .accessibilityIdentifier("\(accessibilityIdentifier).retry")
    }
    .accessibilityIdentifier(accessibilityIdentifier)
  }
}

struct EventSummaryRow: View {
  @Environment(\.dynamicTypeSize) private var dynamicTypeSize

  let event: Event
  let catalog: DemoCatalog
  let currentUserID: UUID

  var body: some View {
    HStack(alignment: .center, spacing: 12) {
      VStack(alignment: .leading, spacing: 10) {
        Text(event.title)
          .font(.headline)
          .foregroundStyle(.primary)
          .multilineTextAlignment(.leading)
          .fixedSize(horizontal: false, vertical: true)

        HStack(spacing: 8) {
          Image(systemName: "clock")
            .accessibilityHidden(true)
          Text(MoyeobaDateText.interval(start: event.start, end: event.end))
            .fixedSize(horizontal: false, vertical: true)
        }

        participantSummaryLayout {
          groupLabel
          Spacer(minLength: 4)
          statusLabel
        }
      }

      Image(systemName: "chevron.right")
        .font(.caption.bold())
        .foregroundStyle(.tertiary)
        .accessibilityHidden(true)
    }
    .font(.subheadline)
    .foregroundStyle(.secondary)
    .padding(16)
    .frame(maxWidth: .infinity, alignment: .leading)
    .background(
      Color(uiColor: .secondarySystemGroupedBackground),
      in: RoundedRectangle(cornerRadius: 16)
    )
  }

  private var groupLabel: some View {
    HStack(spacing: 8) {
      Image(systemName: "person.3")
        .accessibilityHidden(true)
      Text(EventPresentation.groupName(for: event, catalog: catalog))
        .fixedSize(horizontal: false, vertical: true)
    }
  }

  private var participantSummaryLayout: AnyLayout {
    if dynamicTypeSize.isAccessibilitySize {
      AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
    } else {
      AnyLayout(HStackLayout(spacing: 10))
    }
  }

  private var statusLabel: some View {
    HStack(spacing: 6) {
      Image(systemName: statusSymbolName)
        .accessibilityHidden(true)
      Text(statusText)
    }
    .font(.caption.weight(.semibold))
    .foregroundStyle(statusColor)
    .padding(.horizontal, 9)
    .padding(.vertical, 6)
    .background(statusColor.opacity(0.12), in: Capsule())
    .fixedSize(horizontal: true, vertical: false)
  }

  private var statusText: String {
    if event.lifecycle == .cancelled {
      return "취소됨"
    }
    return EventPresentation.attendanceText(
      for: event,
      currentUserID: currentUserID
    )
  }

  private var statusSymbolName: String {
    if event.lifecycle == .cancelled {
      return "calendar.badge.exclamationmark"
    }
    return EventPresentation.statusSymbolName(
      event.participant(withID: currentUserID)?.status
    )
  }

  private var statusColor: Color {
    if event.lifecycle == .cancelled {
      return .red
    }
    switch event.participant(withID: currentUserID)?.status {
    case .attending:
      return .green
    case .waitlisted:
      return .orange
    case nil:
      return .secondary
    }
  }
}
