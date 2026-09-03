import S1NativeSignInWithApplePreparation
import SwiftUI

@main
@MainActor
struct S1NativeSignInWithApplePreparationApp: App {
  var body: some Scene {
    WindowGroup {
      switch Result(catching: { try S1RuntimeConfiguration.fromProcess() }) {
      case .success(let configuration):
        S1ManualHarnessView(configuration: configuration)
      case .failure:
        ContentUnavailableView(
          "S1 configuration required",
          systemImage: "person.crop.circle.badge.exclamationmark",
          description: Text(
            "Set the two MOYEBA_S1_SUPABASE_* scheme environment variables."
          )
        )
      }
    }
  }
}
