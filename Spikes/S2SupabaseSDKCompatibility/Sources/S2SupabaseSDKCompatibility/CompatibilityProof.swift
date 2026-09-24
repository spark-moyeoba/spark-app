import Auth
import Foundation
import Supabase

public enum S2SupabaseSDKCompatibilityProof {
  public static func makeClient(
    projectURL: URL,
    publishableKey: String
  ) -> SupabaseClient {
    SupabaseClient(
      supabaseURL: projectURL,
      supabaseKey: publishableKey,
      options: SupabaseClientOptions(
        auth: SupabaseClientOptions.AuthOptions(
          storage: KeychainLocalStorage(
            service: "io.github.spark-moyeoba.moyeoba.supabase.auth"
          ),
          emitLocalSessionAsInitialSession: true
        )
      )
    )
  }
}
