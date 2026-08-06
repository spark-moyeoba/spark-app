import Foundation
import SwiftUI

@main
@MainActor
struct MoyeobaApp: App {
  private let environment: AppEnvironment

  init() {
    let clock = Self.launchClock()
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
}
