import CryptoKit
import Foundation
import Security

public enum AppleSignInNonceError: Error, Equatable, Sendable {
  case empty
  case randomGenerationFailed(OSStatus)
}

public struct AppleSignInNonce: Equatable, Sendable {
  public let rawValue: String
  public let hashedValue: String

  public init(rawValue: String) throws {
    guard !rawValue.isEmpty else {
      throw AppleSignInNonceError.empty
    }
    self.rawValue = rawValue
    hashedValue = Self.sha256(rawValue)
  }

  public static func generate() throws -> AppleSignInNonce {
    try generate(byteCount: 32, randomBytes: secureRandomBytes)
  }

  static func generate(
    byteCount: Int,
    randomBytes: (Int) throws -> [UInt8]
  ) throws -> AppleSignInNonce {
    let bytes = try randomBytes(byteCount)
    let rawValue = Data(bytes)
      .base64EncodedString()
      .replacingOccurrences(of: "+", with: "-")
      .replacingOccurrences(of: "/", with: "_")
      .replacingOccurrences(of: "=", with: "")
    return try AppleSignInNonce(rawValue: rawValue)
  }

  private static func secureRandomBytes(count: Int) throws -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: count)
    let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    guard status == errSecSuccess else {
      throw AppleSignInNonceError.randomGenerationFailed(status)
    }
    return bytes
  }

  private static func sha256(_ value: String) -> String {
    let digest = SHA256.hash(data: Data(value.utf8))
    return digest.map { String(format: "%02x", $0) }.joined()
  }
}
