import Foundation
import SwiftUI

@main
@MainActor
struct MoyeobaApp: App {
  private let testingEnvironment: AppEnvironment?
  private let preferredColorScheme: ColorScheme?
  @State private var bootstrapModel: AppBootstrapModel?

  init() {
    let clock = Self.launchClock()
    preferredColorScheme = Self.launchColorScheme()
    if Self.isUITesting {
      do {
        testingEnvironment = try AppEnvironment.demo(
          scenario: Self.launchScenario(clock: clock),
          clock: clock
        )
        _bootstrapModel = State(initialValue: nil)
      } catch {
        preconditionFailure(
          "Failed to create the UI testing environment: \(error)"
        )
      }
    } else {
      testingEnvironment = nil
      let persistence = AtomicAppSnapshotPersistence(
        fileURL: Self.productionStoreURL()
      )
      let model = AppBootstrapModel(
        persistence: persistence,
        seedProvider: {
          try Self.snapshot(
            for: DemoScenarios.standard(relativeTo: clock.now())
          )
        },
        environmentBuilder: { snapshot in
          AppEnvironment.persistent(
            snapshot: snapshot,
            persistence: persistence,
            clock: clock
          )
        }
      )
      _bootstrapModel = State(initialValue: model)
    }
  }

  var body: some Scene {
    WindowGroup {
      SwiftUI.Group {
        if let testingEnvironment {
          AppShell(environment: testingEnvironment)
        } else if let bootstrapModel {
          AppBootstrapRootView(model: bootstrapModel)
        } else {
          ProgressView("앱을 준비하는 중")
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
      }
      .preferredColorScheme(preferredColorScheme)
    }
  }

  private static var isUITesting: Bool {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("--ui-testing")
    #else
      false
    #endif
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

  private static func snapshot(
    for scenario: DemoScenario
  ) throws -> AppDomainSnapshot {
    try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events
    )
  }

  private static func productionStoreURL() -> URL {
    guard
      let applicationSupportURL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else {
      preconditionFailure("Application Support must be available")
    }
    return
      applicationSupportURL
      .appendingPathComponent("Moyeoba", isDirectory: true)
      .appendingPathComponent("app-snapshot-v1.json", isDirectory: false)
  }
}
