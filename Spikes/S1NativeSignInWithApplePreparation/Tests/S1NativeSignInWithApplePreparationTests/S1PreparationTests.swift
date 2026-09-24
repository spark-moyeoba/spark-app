import Foundation
import Testing

@testable import S1NativeSignInWithApplePreparation

@Suite("P1 Gate 0 S1 local preparation")
struct S1PreparationTests {
  @Test("nonce uses a known SHA-256 vector")
  func nonceHash() throws {
    let nonce = try AppleSignInNonce(rawValue: "nonce-for-test")
    #expect(
      nonce.hashedValue
        == "639da7c972d4c0c0549a547f7a4a632152470c86d77dadd1eb218f98574985a5"
    )
  }

  @Test("deterministic bytes produce canonical base64url without padding")
  func deterministicNonceEncoding() throws {
    let nonce = try AppleSignInNonce.generate(byteCount: 4) { count in
      #expect(count == 4)
      return [0xfb, 0xff, 0x00, 0x01]
    }
    #expect(nonce.rawValue == "-_8AAQ")
    #expect(!nonce.rawValue.contains("="))
  }

  @Test("empty raw nonce is rejected")
  func emptyNonce() {
    #expect(throws: AppleSignInNonceError.empty) {
      _ = try AppleSignInNonce(rawValue: "")
    }
  }

  @Test("matching untrusted Apple claims pass local preflight")
  func tokenPreflightPasses() throws {
    let nonce = try AppleSignInNonce(rawValue: "raw-nonce")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let token = try makeUnsignedToken(
      issuer: "https://appleid.apple.com",
      audience: "io.github.spark-moyeoba.moyeoba",
      expiration: now.timeIntervalSince1970 + 60,
      nonce: nonce.hashedValue
    )

    let result = try AppleIdentityTokenPreflight.inspect(
      idToken: token,
      expectedAudience: "io.github.spark-moyeoba.moyeoba",
      expectedHashedNonce: nonce.hashedValue,
      now: now
    )
    #expect(result.allChecksMatch)
  }

  @Test("audience mismatch is rejected before provider exchange")
  func tokenAudienceMismatch() throws {
    let nonce = try AppleSignInNonce(rawValue: "raw-nonce")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let token = try makeUnsignedToken(
      issuer: "https://appleid.apple.com",
      audience: "wrong.bundle",
      expiration: now.timeIntervalSince1970 + 60,
      nonce: nonce.hashedValue
    )

    #expect(throws: AppleIdentityTokenPreflightError.audienceMismatch) {
      _ = try AppleIdentityTokenPreflight.inspect(
        idToken: token,
        expectedAudience: "io.github.spark-moyeoba.moyeoba",
        expectedHashedNonce: nonce.hashedValue,
        now: now
      )
    }
  }

  @Test("unexpected issuer is rejected before provider exchange")
  func tokenIssuerMismatch() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let token = try makeUnsignedToken(
      issuer: "https://example.com",
      audience: "io.github.spark-moyeoba.moyeoba",
      expiration: now.timeIntervalSince1970 + 60,
      nonce: "expected"
    )

    #expect(throws: AppleIdentityTokenPreflightError.unexpectedIssuer) {
      _ = try AppleIdentityTokenPreflight.inspect(
        idToken: token,
        expectedAudience: "io.github.spark-moyeoba.moyeoba",
        expectedHashedNonce: "expected",
        now: now
      )
    }
  }

  @Test("malformed token is rejected before provider exchange")
  func malformedToken() {
    #expect(throws: AppleIdentityTokenPreflightError.malformedToken) {
      _ = try AppleIdentityTokenPreflight.inspect(
        idToken: "not-a-jwt",
        expectedAudience: "io.github.spark-moyeoba.moyeoba",
        expectedHashedNonce: "expected",
        now: Date(timeIntervalSince1970: 1_800_000_000)
      )
    }
  }

  @Test("nonce mismatch is rejected before provider exchange")
  func tokenNonceMismatch() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let token = try makeUnsignedToken(
      issuer: "https://appleid.apple.com",
      audience: "io.github.spark-moyeoba.moyeoba",
      expiration: now.timeIntervalSince1970 + 60,
      nonce: "forged"
    )

    #expect(throws: AppleIdentityTokenPreflightError.nonceMismatch) {
      _ = try AppleIdentityTokenPreflight.inspect(
        idToken: token,
        expectedAudience: "io.github.spark-moyeoba.moyeoba",
        expectedHashedNonce: "expected",
        now: now
      )
    }
  }

  @Test("expired token is rejected before provider exchange")
  func tokenExpired() throws {
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let token = try makeUnsignedToken(
      issuer: "https://appleid.apple.com",
      audience: "io.github.spark-moyeoba.moyeoba",
      expiration: now.timeIntervalSince1970,
      nonce: "expected"
    )

    #expect(throws: AppleIdentityTokenPreflightError.expired) {
      _ = try AppleIdentityTokenPreflight.inspect(
        idToken: token,
        expectedAudience: "io.github.spark-moyeoba.moyeoba",
        expectedHashedNonce: "expected",
        now: now
      )
    }
  }

  @Test("session lifecycle restores and logs out immediately")
  func sessionLifecycle() throws {
    let accountID = try #require(
      UUID(uuidString: "00000000-0000-0000-0000-000000000001")
    )
    let session = S1SessionSummary(
      accountID: accountID,
      expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
      isExpired: false
    )
    var machine = S1SessionStateMachine()
    #expect(machine.state == .restoring)

    machine.receive(.initialSession(session))
    #expect(machine.state == .authenticated(session))

    machine.requestLogout()
    #expect(machine.state == .signedOut(warning: nil))
    #expect(!machine.canBeginAuthentication)

    machine.receive(.signedOut)
    #expect(machine.canBeginAuthentication)

    machine.recordRemoteLogoutWarning("offline")
    #expect(machine.state == .signedOut(warning: "offline"))
  }

  @Test("expired initial session waits for a non-expired refresh")
  func expiredInitialSessionWaitsForRefresh() throws {
    let accountID = try #require(
      UUID(uuidString: "00000000-0000-0000-0000-000000000001")
    )
    let expired = S1SessionSummary(
      accountID: accountID,
      expiresAt: Date(timeIntervalSince1970: 1_700_000_000),
      isExpired: true
    )
    let refreshed = S1SessionSummary(
      accountID: accountID,
      expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
      isExpired: false
    )
    var machine = S1SessionStateMachine()

    machine.receive(.initialSession(expired))
    #expect(machine.state == .refreshingStoredSession(expired))

    machine.receive(.tokenRefreshed(refreshed))
    #expect(machine.state == .authenticated(refreshed))
  }

  @Test("late refresh after logout is fenced and requests local cleanup")
  func lateRefreshAfterLogoutIsFenced() throws {
    let accountID = try #require(
      UUID(uuidString: "00000000-0000-0000-0000-000000000001")
    )
    let session = S1SessionSummary(
      accountID: accountID,
      expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
      isExpired: false
    )
    var machine = S1SessionStateMachine()
    machine.receive(.initialSession(session))
    machine.requestLogout()

    let disposition = machine.receive(.tokenRefreshed(session))

    #expect(disposition == .removeLateCurrentSession)
    #expect(machine.state == .signedOut(warning: nil))
    #expect(!machine.canBeginAuthentication)

    machine.receive(.signedOut)
    #expect(machine.canBeginAuthentication)
  }

  @Test("sign-in can begin only from signed-out")
  func signInStateEntry() throws {
    let accountID = try #require(
      UUID(uuidString: "00000000-0000-0000-0000-000000000001")
    )
    let session = S1SessionSummary(
      accountID: accountID,
      expiresAt: Date(timeIntervalSince1970: 1_800_000_000),
      isExpired: false
    )
    var machine = S1SessionStateMachine()

    #expect(!machine.canBeginAuthentication)
    machine.beginAuthentication()
    #expect(machine.state == .restoring)

    machine.receive(.initialSession(nil))
    #expect(machine.canBeginAuthentication)
    machine.beginAuthentication()
    #expect(machine.state == .authenticating)
    #expect(!machine.canBeginAuthentication)

    machine.receive(.signedIn(session))
    machine.beginAuthentication()
    #expect(machine.state == .authenticated(session))
  }

  @Test("runtime configuration requires HTTPS and a publishable key")
  func runtimeConfiguration() throws {
    #expect(throws: S1RuntimeConfigurationError.insecureProjectURL) {
      _ = try S1RuntimeConfiguration(
        projectURL: URL(string: "http://example.com")!,
        publishableKey: "publishable",
        expectedAudience: "io.github.spark-moyeoba.moyeoba"
      )
    }

    let configuration = try S1RuntimeConfiguration(
      projectURL: URL(string: "https://example.supabase.co")!,
      publishableKey: "publishable",
      expectedAudience: "io.github.spark-moyeoba.moyeoba"
    )
    #expect(configuration.expectedAudience == "io.github.spark-moyeoba.moyeoba")
  }

  private func makeUnsignedToken(
    issuer: String,
    audience: String,
    expiration: TimeInterval,
    nonce: String
  ) throws -> String {
    let header = try base64URL(["alg": "none", "typ": "JWT"])
    let payload = try base64URL([
      "iss": issuer,
      "aud": audience,
      "exp": expiration,
      "nonce": nonce,
    ])
    return "\(header).\(payload).unsigned"
  }

  private func base64URL(_ object: [String: Any]) throws -> String {
    let data = try JSONSerialization.data(
      withJSONObject: object,
      options: [.sortedKeys]
    )
    return data.base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
  }
}
