import Foundation

enum ScheduleDeleteScope { case single, week, all }
enum ScheduleSeries {
  static func related(to selected: ScheduleBlock, in all: [ScheduleBlock]) -> [ScheduleBlock] {
    if let series = selected.seriesID { return all.filter { $0.seriesID == series } }
    // Old versions did not store recurrence membership. Only offer an explicitly
    // labelled match, never silently rewrite or infer durable series IDs.
    let calendar = MoyeobaTime.seoulCalendar()
    let components: Set<Calendar.Component> = [.weekday, .hour, .minute, .second]
    let match = calendar.dateComponents(components, from: selected.start)
    return all.filter {
      $0.seriesID == nil && $0.title == selected.title && $0.ownerID == selected.ownerID &&
      calendar.dateComponents(components, from: $0.start) == match &&
      $0.end.timeIntervalSince($0.start) == selected.end.timeIntervalSince(selected.start)
    }
  }
  static func selected(_ all: [ScheduleBlock], date: Date, scope: ScheduleDeleteScope) -> [ScheduleBlock] {
    guard scope == .week else { return all }
    let week = MoyeobaTime.seoulCalendar().dateInterval(of: .weekOfYear, for: date)!
    return all.filter { $0.start >= week.start && $0.start < week.end }
  }
}

enum HomeCalendarRange: String, CaseIterable {
  case today = "오늘", week = "오늘부터 일주일", month = "한 달"
  func interval(containing selected: Date, now: Date) -> DateInterval {
    let calendar = MoyeobaTime.seoulCalendar()
    if self == .month { return calendar.dateInterval(of: .month, for: selected)! }
    let start = calendar.startOfDay(for: now)
    return DateInterval(start: start, end: CalendarPage.adding(.day, value: self == .week ? 7 : 1, to: start))
  }
}

struct HomeAgendaItem: Identifiable {
  let id: String
  let title: String
  let start: Date
  let end: Date
  let event: LiveEvent?
  var isPersonal: Bool { event == nil }
}
