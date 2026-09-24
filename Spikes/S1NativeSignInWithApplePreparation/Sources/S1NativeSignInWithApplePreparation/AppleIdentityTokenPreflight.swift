import Foundation

public enum AppleIdentityTokenPreflightError: Error, Equatable, Sendable {
  case malformedToken
  case malformedPayload
  case unexpectedIssuer
  case audienceMismatch
  case expired
  case nonceMismatch
}

public struct AppleIdentityTokenPreflightResult: Equatable, Sendable {
  public let issuerMatches: Bool
  public let audienceMatches: Bool
  public let expirationMatches: Bool
  public let nonceMatches: Bool

  public var allChecksMatch: Bool {
    issuerMatches && audienceMatches && expirationMatches && nonceMatches
  }
}

public enum AppleIdentityTokenPreflight {
  private struct Claims: Decodable {
    let iss: String
    let aud: String
    let exp: TimeInterval
    let nonce: String
  }

  /// Reads untrusted claims only to detect a local configuration mismatch.
  /// Supabase Auth remains responsible for signature and identity verification.
  public static func inspect(
    idToken: String,
    expectedAudience: String,
    expectedHashedNonce: String,
    now: Date
  ) throws -> AppleIdentityTokenPreflightResult {
    let components = idToken.split(separator: ".", omittingEmptySubsequences: false)
    guard components.count == 3 else {
      throw AppleIdentityTokenPreflightError.malformedToken
    }
    guard let payload = decodeBase64URL(String(components[1])) else {
      throw AppleIdentityTokenPreflightError.malformedPayload
    }

    let claims: Claims
    do {
      claims = try JSONDecoder().decode(Claims.self, from: payload)
    } catch {
      throw AppleIdentityTokenPreflightError.malformedPayload
    }

    guard claims.iss == "https://appleid.apple.com" else {
      throw AppleIdentityTokenPreflightError.unexpectedIssuer
    }
    guard claims.aud == expectedAudience else {
      throw AppleIdentityTokenPreflightError.audienceMismatch
    }
    guard claims.exp > now.timeIntervalSince1970 else {
      throw AppleIdentityTokenPreflightError.expired
    }
    guard claims.nonce == expectedHashedNonce else {
      throw AppleIdentityTokenPreflightError.nonceMismatch
    }

    return AppleIdentityTokenPreflightResult(
      issuerMatches: true,
      audienceMatches: true,
      expirationMatches: true,
      nonceMatches: true
    )
  }

  private static func decodeBase64URL(_ value: String) -> Data? {
    var normalized = value
      .replacingOccurrences(of: "-", with: "+")
      .replacingOccurrences(of: "_", with: "/")
    let remainder = normalized.count % 4
    if remainder != 0 {
      normalized += String(repeating: "=", count: 4 - remainder)
    }
    return Data(base64Encoded: normalized)
  }
}
