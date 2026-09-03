import Auth
import Foundation
import Supabase

public struct SupabaseAppleSessionGateway: S1AuthSessionGateway, Sendable {
  private let client: SupabaseClient

  public init(projectURL: URL, publishableKey: String) {
    client = SupabaseClient(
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

  public func authEvents() -> AsyncStream<S1ProviderAuthEvent> {
    let upstream = client.auth.authStateChanges
    return AsyncStream { continuation in
      let task = Task {
        for await change in upstream {
          switch (change.event, change.session) {
          case (.initialSession, let session):
            continuation.yield(.initialSession(session.map(Self.summary)))
          case (.signedIn, .some(let session)):
            continuation.yield(.signedIn(Self.summary(session)))
          case (.tokenRefreshed, .some(let session)):
            continuation.yield(.tokenRefreshed(Self.summary(session)))
          case (.signedOut, _), (.userDeleted, _):
            continuation.yield(.signedOut)
          default:
            break
          }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in
        task.cancel()
      }
    }
  }

  public func signInWithApple(
    idToken: String,
    rawNonce: String
  ) async throws -> S1SessionSummary {
    let session = try await client.auth.signInWithIdToken(
      credentials: OpenIDConnectCredentials(
        provider: .apple,
        idToken: idToken,
        nonce: rawNonce
      )
    )
    // The SDK schedules this work after the actor hop; it is not an ordering fence.
    await client.auth.startAutoRefresh()
    return Self.summary(session)
  }

  public func signOutCurrentSession() async throws {
    // This reduces new refresh work but does not cancel a refresh already in flight.
    await client.auth.stopAutoRefresh()
    try await client.auth.signOut(scope: .local)
  }

  private static func summary(_ session: Session) -> S1SessionSummary {
    S1SessionSummary(
      accountID: session.user.id,
      expiresAt: Date(timeIntervalSince1970: session.expiresAt),
      isExpired: session.isExpired
    )
  }
}
