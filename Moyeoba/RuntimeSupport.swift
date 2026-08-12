import Foundation

enum MoyeobaTime {
  // Calendar는 값 타입이라 호출자가 mutate해도 캐시가 오염되지 않는다.
  private static let seoulCalendarValue: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    guard let timeZone = TimeZone(identifier: "Asia/Seoul") else {
      preconditionFailure("Asia/Seoul must be available")
    }
    calendar.timeZone = timeZone
    calendar.firstWeekday = 2
    calendar.minimumDaysInFirstWeek = 4
    return calendar
  }()

  static func seoulCalendar() -> Calendar {
    seoulCalendarValue
  }

  static let testReferenceDate: Date = {
    let calendar = seoulCalendar()
    guard let date = calendar.date(
      from: DateComponents(
        timeZone: calendar.timeZone,
        year: 2026,
        month: 3,
        day: 2,
        hour: 9
      )
    ) else {
      preconditionFailure("The fixed test date must be constructible")
    }
    return date
  }()
}

struct AppClock: Sendable {
  private let nowValue: @Sendable () -> Date
  private let sleepUntilValue: @Sendable (Date) async throws -> Void

  static func system() -> AppClock {
    AppClock(
      nowValue: { Date() },
      sleepUntilValue: { deadline in
        let nanoseconds = UInt64(
          max(0, deadline.timeIntervalSinceNow) * 1_000_000_000
        )
        try await Task.sleep(nanoseconds: nanoseconds)
      }
    )
  }

  static func fixed(_ date: Date) -> AppClock {
    AppClock(
      nowValue: { date },
      sleepUntilValue: { _ in
        try await Task.sleep(nanoseconds: .max)
      }
    )
  }

  static func custom(
    now: @escaping @Sendable () -> Date,
    sleepUntil: @escaping @Sendable (Date) async throws -> Void
  ) -> AppClock {
    AppClock(nowValue: now, sleepUntilValue: sleepUntil)
  }

  func now() -> Date {
    nowValue()
  }

  func sleep(until deadline: Date) async throws {
    try await sleepUntilValue(deadline)
  }
}

enum UUIDGenerationError: Error, Equatable, Sendable {
  case sequenceExhausted
}

struct UUIDGenerator: Sendable {
  private enum Storage: Sendable {
    case system
    case deterministic(values: [UUID], nextIndex: Int)
  }

  private var storage: Storage

  static func system() -> UUIDGenerator {
    UUIDGenerator(storage: .system)
  }

  static func deterministic(_ values: [UUID]) -> UUIDGenerator {
    UUIDGenerator(storage: .deterministic(values: values, nextIndex: 0))
  }

  mutating func next() throws -> UUID {
    switch storage {
    case .system:
      return UUID()
    case let .deterministic(values, nextIndex):
      guard values.indices.contains(nextIndex) else {
        throw UUIDGenerationError.sequenceExhausted
      }
      storage = .deterministic(
        values: values,
        nextIndex: nextIndex + 1
      )
      return values[nextIndex]
    }
  }
}
