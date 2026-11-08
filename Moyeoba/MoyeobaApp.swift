import Foundation
import SwiftUI

@main
@MainActor
struct MoyeobaApp: App {
  // Keep the original store location so V1 development snapshots are found
  // and routed through the explicit unsupported-version recovery flow.
  private static let snapshotFileName = "app-snapshot-v1.json"

  private let testingEnvironment: AppEnvironment?
  private let preferredColorScheme: ColorScheme?
  @State private var bootstrapModel: AppBootstrapModel?
  @State private var accountModel: AccountSessionModel?

  init() {
    let clock = Self.launchClock()
    preferredColorScheme = Self.launchColorScheme()
    if Self.isInMemoryUITesting {
      do {
        testingEnvironment = try AppEnvironment.demo(
          scenario: Self.launchScenario(clock: clock),
          appleCalendarBusyProvider: Self.launchAppleCalendarBusyProvider(),
          clock: clock
        )
        _bootstrapModel = State(initialValue: nil)
      } catch {
        preconditionFailure(
          "Failed to create the UI testing environment: \(error)"
        )
      }
    } else if Self.isPersistenceUITesting {
      testingEnvironment = nil
      let storeURL =
        Self.isPersistenceUITesting
        ? Self.persistenceUITestStoreURL()
        : Self.productionStoreURL()
      if Self.isPersistenceUITesting {
        Self.installPersistenceUITestFixtureIfNeeded(at: storeURL)
      }
      let persistence = AtomicAppSnapshotPersistence(
        fileURL: storeURL
      )
      let model = AppBootstrapModel(
        persistence: persistence,
        seedProvider: {
          let scenario =
            Self.isPersistenceUITesting
            ? try Self.launchScenario(clock: clock)
            : try DemoScenarios.standard(relativeTo: clock.now())
          return try Self.snapshot(for: scenario)
        },
        environmentBuilder: { snapshot in
          if Self.isPersistenceUITesting {
            return AppEnvironment.persistent(
              snapshot: snapshot,
              persistence: persistence,
              appleCalendarBusyProvider:
                DisconnectedAppleCalendarBusyProvider(),
              clock: clock
            )
          }
          return AppEnvironment.persistent(
            snapshot: snapshot,
            persistence: persistence,
            clock: clock
          )
        }
      )
      _bootstrapModel = State(initialValue: model)
    } else {
      testingEnvironment = nil
      _bootstrapModel = State(initialValue: nil)
      if let configuration = LiveConfiguration.load() {
        let gateway = SupabaseAccountGateway(configuration: configuration)
        _accountModel = State(initialValue: AccountSessionModel(gateway: gateway, api: gateway))
      }
    }
  }

  var body: some Scene {
    WindowGroup {
      SwiftUI.Group {
        if let testingEnvironment {
          AppShell(environment: testingEnvironment)
        } else if let bootstrapModel {
          AppBootstrapRootView(model: bootstrapModel)
        } else if let accountModel {
          LiveAccountRoot(model: accountModel)
        } else {
          ContentUnavailableView("서버 연결 설정이 필요합니다", systemImage: "network",
            description: Text("앱 설정을 확인한 뒤 다시 실행해 주세요."))
        }
      }
      .preferredColorScheme(preferredColorScheme)
    }
  }

  private static var isInMemoryUITesting: Bool {
    #if DEBUG
      let arguments = ProcessInfo.processInfo.arguments
      return arguments.contains("--ui-testing")
        && !arguments.contains("--ui-testing-persistence")
    #else
      false
    #endif
  }

  private static var isPersistenceUITesting: Bool {
    #if DEBUG
      ProcessInfo.processInfo.arguments.contains("--ui-testing-persistence")
    #else
      false
    #endif
  }

  private static var isAutomatedUITesting: Bool {
    isInMemoryUITesting || isPersistenceUITesting
  }

  private static func launchScenario(clock: AppClock) throws -> DemoScenario {
    #if DEBUG
      let processInfo = ProcessInfo.processInfo
      if isAutomatedUITesting {
        switch processInfo.environment["MOYEOBA_SCENARIO"] {
        case "multiple-groups":
          return DemoScenarios.multipleGroups
        case "empty":
          return DemoScenarios.empty
        case "no-groups":
          return DemoScenarios.noGroups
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
        case "coordinating-session":
          return DemoScenarios.accessibilityCoordinatingSession
        default:
          return DemoScenarios.standard
        }
      }
    #endif
    return try DemoScenarios.standard(relativeTo: clock.now())
  }

  private static func launchClock() -> AppClock {
    #if DEBUG
      guard isAutomatedUITesting else {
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
      guard isAutomatedUITesting else {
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

  private static func launchAppleCalendarBusyProvider()
    -> any AppleCalendarBusyProviding
  {
    #if DEBUG
      if isAutomatedUITesting,
        ProcessInfo.processInfo.environment["MOYEOBA_CALENDAR_SOURCE"]
          == "fetch-failure"
      {
        return UITestFailingAppleCalendarBusyProvider()
      }
    #endif
    return DisconnectedAppleCalendarBusyProvider()
  }

  private static func snapshot(
    for scenario: DemoScenario
  ) throws -> AppDomainSnapshot {
    try AppDomainSnapshot(
      catalog: scenario.catalog,
      schedules: scenario.schedules,
      participantBusyIntervals: scenario.participantBusyIntervals,
      events: scenario.events,
      schedulingSessions: scenario.schedulingSessions
    )
  }

  private static func productionStoreURL() -> URL {
    applicationSupportURL()
      .appendingPathComponent("Moyeoba", isDirectory: true)
      .appendingPathComponent(snapshotFileName, isDirectory: false)
  }

  private static func persistenceUITestStoreURL() -> URL {
    #if DEBUG
      guard
        let rawStoreID = ProcessInfo.processInfo.environment[
          "MOYEOBA_STORE_ID"
        ],
        let storeID = UUID(uuidString: rawStoreID)
      else {
        preconditionFailure(
          "Persistence UI tests require a UUID MOYEOBA_STORE_ID"
        )
      }
      return applicationSupportURL()
        .appendingPathComponent("MoyeobaUITests", isDirectory: true)
        .appendingPathComponent(
          storeID.uuidString.lowercased(),
          isDirectory: true
        )
        .appendingPathComponent(snapshotFileName, isDirectory: false)
    #else
      preconditionFailure("Persistence UI testing is DEBUG-only")
    #endif
  }

  private static func installPersistenceUITestFixtureIfNeeded(
    at storeURL: URL
  ) {
    #if DEBUG
      let fileManager = FileManager.default
      guard !fileManager.fileExists(atPath: storeURL.path),
        let fixture = ProcessInfo.processInfo.environment[
          "MOYEOBA_STORE_FIXTURE"
        ]
      else { return }

      let data: Data
      switch fixture {
      case "corrupt":
        data = Data(#"{"schemaVersion":"invalid"}"#.utf8)
      case "unsupported":
        data = Data(#"{"schemaVersion":999}"#.utf8)
      case "legacy":
        data = Data(#"{"schemaVersion":1}"#.utf8)
      default:
        preconditionFailure(
          "Unknown persistence UI test fixture: \(fixture)"
        )
      }

      do {
        try fileManager.createDirectory(
          at: storeURL.deletingLastPathComponent(),
          withIntermediateDirectories: true
        )
        try data.write(to: storeURL, options: .withoutOverwriting)
      } catch {
        preconditionFailure(
          "Failed to install persistence UI test fixture: \(error)"
        )
      }
    #endif
  }

  private static func applicationSupportURL() -> URL {
    guard
      let applicationSupportURL = FileManager.default.urls(
        for: .applicationSupportDirectory,
        in: .userDomainMask
      ).first
    else {
      preconditionFailure("Application Support must be available")
    }
    return applicationSupportURL
  }
}

#if DEBUG
  private enum UITestAppleCalendarError: Error {
    case fetchFailed
  }

  @MainActor
  private final class UITestFailingAppleCalendarBusyProvider:
    AppleCalendarBusyProviding
  {
    func authorizationStatus() -> AppleCalendarAuthorization {
      .fullAccess
    }

    func requestFullAccess() async throws -> AppleCalendarAuthorization {
      .fullAccess
    }

    func busyIntervals(
      in queryRanges: [AppleCalendarQueryRange]
    ) async throws -> [BusyInterval] {
      throw UITestAppleCalendarError.fetchFailed
    }
  }
#endif
