import Foundation
import SwiftUI

enum AppTab: Hashable {
  case home
  case schedule
  case events
  case profile
}

enum SnapshotPhase<Value: Equatable>: Equatable {
  case idle
  case loading
  case loaded(Value)
  case failed
}

@MainActor
struct AppShell: View {
  private let environment: AppEnvironment
  private let onResetRequest: (() -> Void)?
  @State private var selectedTab: AppTab

  init(
    environment: AppEnvironment,
    initialTab: AppTab = .home,
    onResetRequest: (() -> Void)? = nil
  ) {
    self.environment = environment
    self.onResetRequest = onResetRequest
    _selectedTab = State(initialValue: initialTab)
  }

  var body: some View {
    TabView(selection: $selectedTab) {
      HomeTabRoot(
        environment: environment,
        isSelected: selectedTab == .home
      )
      .tabItem {
        Label("홈", systemImage: "house")
          .accessibilityIdentifier("tab.home")
      }
      .tag(AppTab.home)

      ScheduleTabRoot(
        environment: environment,
        isSelected: selectedTab == .schedule
      )
      .tabItem {
        Label("일정", systemImage: "calendar")
          .accessibilityIdentifier("tab.schedule")
      }
      .tag(AppTab.schedule)

      EventsTabRoot(
        environment: environment,
        isSelected: selectedTab == .events
      )
      .tabItem {
        Label("모임", systemImage: "person.3")
          .accessibilityIdentifier("tab.events")
      }
      .tag(AppTab.events)

      ProfileTabRoot(
        catalog: environment.catalog,
        onResetRequest: onResetRequest
      )
      .tabItem {
        Label("내 정보", systemImage: "person.crop.circle")
          .accessibilityIdentifier("tab.profile")
      }
      .tag(AppTab.profile)
    }
  }
}

struct SnapshotLoadingView: View {
  var body: some View {
    ProgressView("불러오는 중")
      .frame(maxWidth: .infinity, maxHeight: .infinity)
      .accessibilityIdentifier("snapshot.loading")
  }
}

enum MoyeobaDateText {
  static func interval(start: Date, end: Date) -> String {
    let calendar = MoyeobaTime.seoulCalendar()
    if calendar.isDate(start, inSameDayAs: end) {
      return "\(dateAndTime(start))–\(time(end))"
    }
    return "\(dateAndTime(start))–\(dateAndTime(end))"
  }

  static func dateAndTime(_ date: Date) -> String {
    formatter("M월 d일 (E) HH:mm").string(from: date)
  }

  static func monthYear(_ date: Date) -> String {
    formatter("yyyy년 M월").string(from: date)
  }

  static func fullDate(_ date: Date) -> String {
    formatter("M월 d일 EEEE").string(from: date)
  }

  static func shortWeekday(_ date: Date) -> String {
    formatter("E").string(from: date)
  }

  static func dayNumber(_ date: Date) -> String {
    formatter("d").string(from: date)
  }

  static func dateIdentifier(_ date: Date) -> String {
    let components = MoyeobaTime.seoulCalendar().dateComponents(
      [.year, .month, .day],
      from: date
    )
    guard let year = components.year,
      let month = components.month,
      let day = components.day
    else {
      preconditionFailure("A valid Seoul date must have date components")
    }
    return String(format: "%04d-%02d-%02d", year, month, day)
  }

  private static func time(_ date: Date) -> String {
    formatter("HH:mm").string(from: date)
  }

  private static func formatter(_ format: String) -> DateFormatter {
    let formatter = DateFormatter()
    formatter.calendar = MoyeobaTime.seoulCalendar()
    formatter.locale = Locale(identifier: "ko_KR")
    formatter.timeZone = MoyeobaTime.seoulCalendar().timeZone
    formatter.dateFormat = format
    return formatter
  }
}
