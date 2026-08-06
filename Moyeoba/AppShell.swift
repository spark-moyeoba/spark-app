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
  @State private var selectedTab: AppTab

  init(
    environment: AppEnvironment,
    initialTab: AppTab = .home
  ) {
    self.environment = environment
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

      ProfileTabRoot(catalog: environment.catalog)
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
  }
}

struct SnapshotFailureView: View {
  var body: some View {
    ContentUnavailableView(
      "불러오지 못했어요",
      systemImage: "exclamationmark.triangle",
      description: Text("다른 탭을 확인한 뒤 다시 돌아와 주세요.")
    )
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

  private static func dateAndTime(_ date: Date) -> String {
    formatter("M월 d일 (E) HH:mm").string(from: date)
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
