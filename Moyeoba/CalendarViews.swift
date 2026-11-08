import Foundation
import SwiftUI

// Shared by Home and Schedule; all date boundaries use the app's Seoul calendar.
enum CalendarPage {
  static let weekdays = ["월", "화", "수", "목", "금", "토", "일"]

  static func adding(_ component: Calendar.Component, value: Int, to date: Date) -> Date {
    MoyeobaTime.seoulCalendar().date(byAdding: component, value: value, to: date)!
  }

  static func monthDays(containing date: Date) -> [Date?] {
    let calendar = MoyeobaTime.seoulCalendar()
    let start = calendar.dateInterval(of: .month, for: date)!.start
    let count = calendar.range(of: .day, in: .month, for: date)!.count
    let offset = (calendar.component(.weekday, from: start) + 5) % 7
    return Array(repeating: nil, count: offset)
      + (0..<count).map { adding(.day, value: $0, to: start) }
  }

  static func weekDays(containing date: Date) -> [Date] {
    let start = MoyeobaTime.seoulCalendar().dateInterval(of: .weekOfYear, for: date)!.start
    return (0..<7).map { adding(.day, value: $0, to: start) }
  }

  static func nextSevenDays(from date: Date) -> [Date] {
    let start = MoyeobaTime.seoulCalendar().startOfDay(for: date)
    return (0..<7).map { adding(.day, value: $0, to: start) }
  }

  static func sevenDayTitle(from date: Date) -> String {
    let calendar = MoyeobaTime.seoulCalendar()
    let first = calendar.dateComponents([.year, .month, .day], from: date)
    let last = calendar.dateComponents(
      [.year, .month, .day], from: nextSevenDays(from: date)[6])
    let end =
      first.year == last.year
      ? "\(last.month!)월 \(last.day!)일"
      : "\(last.year!)년 \(last.month!)월 \(last.day!)일"
    return "\(first.year!)년 \(first.month!)월 \(first.day!)일 – \(end)"
  }

  static func visibleHours(_ schedules: [ScheduleBlock], inWeekOf date: Date) -> Range<Int> {
    let placements = weekDays(containing: date).flatMap {
      ScheduleDayPlacement.layout(schedules, on: $0)
    }
    let first = min(8, Int((placements.map(\.startMinute).min() ?? 480) / 60))
    let last = max(18, Int(ceil((placements.map(\.endMinute).max() ?? 1080) / 60)))
    return first..<last
  }

  static func overlapsDay(start: Date, end: Date, day: Date) -> Bool {
    let startOfDay = MoyeobaTime.seoulCalendar().startOfDay(for: day)
    return start < adding(.day, value: 1, to: startOfDay) && end > startOfDay
  }

  static func monthTitle(_ date: Date) -> String {
    let parts = MoyeobaTime.seoulCalendar().dateComponents([.year, .month], from: date)
    return "\(parts.year!)년 \(parts.month!)월"
  }

  static func schedules(_ schedules: [ScheduleBlock], on day: Date) -> [ScheduleBlock] {
    schedules.filter { overlapsDay(start: $0.start, end: $0.end, day: day) }
  }

  static func markedDays(_ schedules: [ScheduleBlock], in month: Date) -> Set<Date> {
    Set(
      monthDays(containing: month).compactMap { $0 }.filter { day in
        schedules.contains { overlapsDay(start: $0.start, end: $0.end, day: day) }
      })
  }

  static func slotDate(day: Date, slot: Int) -> Date {
    adding(.minute, value: slot * 30, to: MoyeobaTime.seoulCalendar().startOfDay(for: day))
  }
}

struct ScheduleDayPlacement: Identifiable {
  let schedule: ScheduleBlock
  let startMinute: Double
  let endMinute: Double
  let lane: Int
  var laneCount: Int
  var id: UUID { schedule.id }

  static func layout(_ schedules: [ScheduleBlock], on day: Date) -> [Self] {
    let start = MoyeobaTime.seoulCalendar().startOfDay(for: day)
    let end = CalendarPage.adding(.day, value: 1, to: start)
    let visible = CalendarPage.schedules(schedules, on: day).sorted {
      if $0.start != $1.start { return $0.start < $1.start }
      return $0.id.uuidString < $1.id.uuidString
    }
    var placements: [Self] = []
    var laneEnds: [Date] = []
    var clusterStart = 0
    for schedule in visible {
      if !laneEnds.isEmpty, laneEnds.allSatisfy({ $0 <= schedule.start }) {
        for index in clusterStart..<placements.count {
          placements[index].laneCount = laneEnds.count
        }
        clusterStart = placements.count
        laneEnds.removeAll(keepingCapacity: true)
      }
      let lane = laneEnds.firstIndex(where: { $0 <= schedule.start }) ?? laneEnds.count
      if lane == laneEnds.count {
        laneEnds.append(schedule.end)
      } else {
        laneEnds[lane] = schedule.end
      }
      placements.append(
        Self(
          schedule: schedule,
          startMinute: max(0, schedule.start.timeIntervalSince(start) / 60),
          endMinute: min(1440, min(end, schedule.end).timeIntervalSince(start) / 60),
          lane: lane, laneCount: 1
        ))
    }
    for index in clusterStart..<placements.count {
      placements[index].laneCount = laneEnds.count
    }
    return placements
  }
}

struct WeekScheduleView: View {
  let selectedDate: Date
  let schedules: [ScheduleBlock]
  let drawing: Bool
  var today: Date = .distantPast
  let onEdit: (UUID) -> Void
  let onDraw: (Date, Date) -> Void
  @State private var drawnDay: Date?
  @State private var drawnSlots: ClosedRange<Int> = 0...0
  private let hourHeight: CGFloat = 42
  private var hours: Range<Int> { CalendarPage.visibleHours(schedules, inWeekOf: selectedDate) }

  var body: some View {
    VStack(spacing: 0) {
      HStack(spacing: 2) {
        Color.clear.frame(width: 32, height: 30)
        ForEach(Array(CalendarPage.weekDays(containing: selectedDate).enumerated()), id: \.offset) {
          index, day in
          VStack(spacing: 4) {
            Text(CalendarPage.weekdays[index])
            Text("\(MoyeobaTime.seoulCalendar().component(.day, from: day))")
          }
          .font(.caption.weight(MoyeobaTime.seoulCalendar().isDate(day, inSameDayAs: today) ? .bold : .regular))
          .padding(.vertical, 5)
          .frame(maxWidth: .infinity)
          .foregroundStyle(MoyeobaTime.seoulCalendar().isDate(day, inSameDayAs: today) ? Color.white : Color.primary)
          .background(MoyeobaTime.seoulCalendar().isDate(day, inSameDayAs: today) ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 8))
          .accessibilityLabel(MoyeobaDateText.dateIdentifier(day) + (MoyeobaTime.seoulCalendar().isDate(day, inSameDayAs: today) ? " 오늘" : ""))
        }
      }
      .padding(.bottom, 8)
      ScrollViewReader { proxy in
        ScrollView(.vertical) {
          HStack(alignment: .top, spacing: 2) {
            VStack(spacing: 0) {
              ForEach(hours, id: \.self) { hour in
                Text(String(format: "%02d", hour))
                  .font(.caption2)
                  .foregroundStyle(.secondary)
                  .frame(width: 32, height: hourHeight, alignment: .top)
                  .id(hour)
              }
              Text(String(format: "%02d", hours.upperBound))
                .font(.caption2).foregroundStyle(.secondary)
                .frame(width: 32, height: 16, alignment: .top)
            }
            ForEach(CalendarPage.weekDays(containing: selectedDate), id: \.self) { day in
              dayColumn(day)
            }
          }
        }
        .scrollDisabled(drawing)
        .onAppear { proxy.scrollTo(hours.lowerBound, anchor: .top) }
      }
      .frame(height: 436)
    }
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier("schedule.week.grid")
  }

  private func dayColumn(_ day: Date) -> some View {
    GeometryReader { geometry in
      ZStack(alignment: .topLeading) {
        VStack(spacing: 0) {
          ForEach(hours, id: \.self) { _ in
            Rectangle().fill(Color.secondary.opacity(0.15))
              .frame(height: 0.5)
              .frame(height: hourHeight, alignment: .top)
          }
        }
        .allowsHitTesting(false)
        ForEach(ScheduleDayPlacement.layout(schedules, on: day)) { placement in
          let width = geometry.size.width / CGFloat(placement.laneCount)
          Button {
            onEdit(placement.id)
          } label: {
            Text(placement.schedule.title)
              .font(.caption2)
              .lineLimit(3)
              .frame(
                width: max(1, width - 2),
                height: max(
                  18, CGFloat(placement.endMinute - placement.startMinute) / 60 * hourHeight),
                alignment: .topLeading
              )
              .background(Color.accentColor.opacity(0.2), in: RoundedRectangle(cornerRadius: 4))
          }
          .buttonStyle(.plain)
          .offset(
            x: CGFloat(placement.lane) * width,
            y: CGFloat(placement.startMinute / 60 - Double(hours.lowerBound)) * hourHeight
          )
          .accessibilityLabel(placement.schedule.title)
          .accessibilityValue(
            MoyeobaDateText.interval(start: placement.schedule.start, end: placement.schedule.end))
        }
        if drawing {
          if drawnDay == day {
            RoundedRectangle(cornerRadius: 4).fill(Color.accentColor.opacity(0.35))
              .frame(height: CGFloat(drawnSlots.count) * hourHeight / 2)
              .offset(y: CGFloat(drawnSlots.lowerBound - hours.lowerBound * 2) * hourHeight / 2)
              .allowsHitTesting(false)
          }
          Color.clear.contentShape(Rectangle())
            .gesture(
              DragGesture(minimumDistance: 0)
                .onChanged { value in
                  let first = slot(value.startLocation.y)
                  let last = slot(value.location.y)
                  drawnDay = day
                  drawnSlots = min(first, last)...max(first, last)
                }
                .onEnded { value in
                  let first = slot(value.startLocation.y)
                  let last = slot(value.location.y)
                  drawnDay = nil
                  onDraw(
                    CalendarPage.slotDate(day: day, slot: min(first, last)),
                    CalendarPage.slotDate(day: day, slot: max(first, last) + 1)
                  )
                }
            )
            .accessibilityLabel("\(MoyeobaDateText.dateIdentifier(day)) 정기 일정 입력")
            .accessibilityHint("요일과 시간을 폼에서 입력하려면 정기 일정 등록 버튼을 이용하세요.")
        }
      }
    }
    .frame(height: hourHeight * CGFloat(hours.count))
  }

  private func slot(_ position: CGFloat) -> Int {
    min(
      hours.upperBound * 2 - 1,
      max(hours.lowerBound * 2, hours.lowerBound * 2 + Int(position / (hourHeight / 2))))
  }
}

struct MonthCalendarView: View {
  @Binding var selectedDate: Date
  let today: () -> Date
  let markedDates: Set<Date>
  let identifier: String
  var rollingWeek = false

  private let columns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

  var body: some View {
    VStack(spacing: 12) {
      if rollingWeek {
        Text(CalendarPage.sevenDayTitle(from: today())).font(.headline)
          .frame(maxWidth: .infinity, alignment: .leading)
      } else {
        HStack {
          Button {
            selectedDate = CalendarPage.adding(.month, value: -1, to: selectedDate)
          } label: {
            Image(systemName: "chevron.left")
          }
          .accessibilityLabel("이전 달")
          .accessibilityIdentifier("\(identifier).previous")
          Spacer()
          Text(CalendarPage.monthTitle(selectedDate)).font(.headline)
          Spacer()
          Button {
            selectedDate = CalendarPage.adding(.month, value: 1, to: selectedDate)
          } label: {
            Image(systemName: "chevron.right")
          }
          .accessibilityLabel("다음 달")
          .accessibilityIdentifier("\(identifier).next")
          Button("오늘") { selectedDate = today() }
            .font(.subheadline)
        }
        .buttonStyle(.borderless)
      }
      LazyVGrid(columns: columns, spacing: 4) {
        ForEach(0..<7, id: \.self) { index in
          Text(
            CalendarPage.weekdays[
              rollingWeek
                ? (MoyeobaTime.seoulCalendar().component(.weekday, from: today()) + 5 + index) % 7
                : index]
          )
          .font(.caption).foregroundStyle(.secondary)
        }
        ForEach(
          Array(
            (rollingWeek
              ? CalendarPage.nextSevenDays(from: today()).map(Optional.some)
              : CalendarPage.monthDays(containing: selectedDate)).enumerated()), id: \.offset
        ) { _, day in
          if let day {
            dayButton(day)
          } else {
            Color.clear.frame(height: 44).accessibilityHidden(true)
          }
        }
      }
    }
    .padding(16)
    .background(.background, in: RoundedRectangle(cornerRadius: 16))
    .accessibilityElement(children: .contain)
    .accessibilityIdentifier(identifier)
  }

  private func dayButton(_ day: Date) -> some View {
    let calendar = MoyeobaTime.seoulCalendar()
    let selected = calendar.isDate(day, inSameDayAs: selectedDate)
    let marked = markedDates.contains(calendar.startOfDay(for: day))
    return Button {
      selectedDate = day
    } label: {
      VStack(spacing: 3) {
        Text("\(calendar.component(.day, from: day))")
          .font(.subheadline.weight(selected ? .bold : .regular))
        Circle().fill(marked ? (selected ? Color.white : Color.accentColor) : Color.clear)
          .frame(width: 4, height: 4)
      }
      .frame(maxWidth: .infinity, minHeight: 44)
      .foregroundStyle(selected ? Color.white : Color.primary)
      .background(
        selected ? Color.accentColor : Color.clear, in: RoundedRectangle(cornerRadius: 10))
    }
    .buttonStyle(.plain)
    .accessibilityLabel(MoyeobaDateText.dateIdentifier(day))
    .accessibilityValue(marked ? "일정 있음" : "일정 없음")
    .accessibilityAddTraits(selected ? .isSelected : [])
    .accessibilityIdentifier("\(identifier).day.\(MoyeobaDateText.dateIdentifier(day))")
  }
}
