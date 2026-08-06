import Foundation
import SwiftUI

@main
@MainActor
struct MoyeobaApp: App {
  private let environment: AppEnvironment

  init() {
    do {
      environment = try AppEnvironment.demo(
        scenario: Self.launchScenario()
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

  private static func launchScenario() -> DemoScenario {
    #if DEBUG
      let processInfo = ProcessInfo.processInfo
      guard processInfo.arguments.contains("--ui-testing") else {
        return DemoScenarios.standard
      }

      switch processInfo.environment["MOYEOBA_SCENARIO"] {
      case "empty":
        return DemoScenarios.empty
      default:
        return DemoScenarios.standard
      }
    #else
      return DemoScenarios.standard
    #endif
  }
}
