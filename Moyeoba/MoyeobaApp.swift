import Foundation
import SwiftUI

@main
@MainActor
struct MoyeobaApp: App {
  private let environment: AppEnvironment
  private let preferredColorScheme: ColorScheme?

  init() {
    let clock = Self.launchClock()
    preferredColorScheme = Self.launchColorScheme()
    do {
      environment = try AppEnvironment.demo(
        scenario: Self.launchScenario(clock: clock),
        clock: clock
      )
    } catch {
      preconditionFailure("Failed to create the demo environment: \(error)")
    }
  }

  var body: some Scene {
    WindowGroup {
      AppShell(environment: environment)
        .preferredColorScheme(preferredColorScheme)
    }
  }

  private static func launchScenario(clock: AppClock) -> DemoScenario {
    #if DEBUG
      let processInfo = ProcessInfo.processInfo
      if processInfo.arguments.contains("--ui-testing") {
        switch processInfo.environment["MOYEOBA_SCENARIO"] {
        case "empty":
          return DemoScenarios.empty
        case "capacity-full":
          return DemoScenarios.capacityFull
        case "waitlisted":
          return DemoScenarios.currentUserWaitlisted
        case "waitlist-management":
          return DemoScenarios.waitlistManagement
        case "offered":
          return DemoScenarios.currentUserOffered
        case "offer-expired":
          return DemoScenarios.currentUserOfferExpired
        case "no-candidates":
          return DemoScenarios.noSchedulingCandidates
        default:
          return DemoScenarios.standard
        }
      }
    #endif
    return DemoScenarios.standard(relativeTo: clock.now())
  }

  private static func launchClock() -> AppClock {
    #if DEBUG
      guard ProcessInfo.processInfo.arguments.contains("--ui-testing") else {
        return .system()
      }
      return .fixed(MoyeobaTime.testReferenceDate)
    #else
      return .system()
    #endif
  }

  private static func launchColorScheme() -> ColorScheme? {
    #if DEBUG
      let processInfo = ProcessInfo.processInfo
      guard processInfo.arguments.contains("--ui-testing") else {
        return nil
      }
      switch processInfo.environment["MOYEOBA_APPEARANCE"] {
      case "light":
        return .light
      case "dark":
        return .dark
      default:
        return nil
      }
    #else
      return nil
    #endif
  }
}
