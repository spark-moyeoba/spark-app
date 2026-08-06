import Foundation

enum MoyeobaTime {
  static func seoulCalendar() -> Calendar {
    var calendar = Calendar(identifier: .gregorian)
    guard let timeZone = TimeZone(identifier: "Asia/Seoul") else {
      preconditionFailure("Asia/Seoul must be available")
    }
    calendar.timeZone = timeZone
    calendar.firstWeekday = 2
    calendar.minimumDaysInFirstWeek = 4
    return calendar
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
  private enum Storage: Sendable {
    case system
    case fixed(Date)
  }

  private let storage: Storage

  static func system() -> AppClock {
    AppClock(storage: .system)
  }

  static func fixed(_ date: Date) -> AppClock {
    AppClock(storage: .fixed(date))
  }

  func now() -> Date {
    switch storage {
    case .system:
      Date()
    case let .fixed(date):
      date
    }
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
