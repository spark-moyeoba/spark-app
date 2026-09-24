import Foundation

public enum S1RuntimeConfigurationError: Error, Equatable, Sendable {
  case missingProjectURL
  case invalidProjectURL
  case insecureProjectURL
  case missingPublishableKey
  case missingBundleIdentifier
}

public struct S1RuntimeConfiguration: Equatable, Sendable {
  public static let projectURLEnvironmentKey = "MOYEBA_S1_SUPABASE_URL"
  public static let publishableKeyEnvironmentKey =
    "MOYEBA_S1_SUPABASE_PUBLISHABLE_KEY"

  public let projectURL: URL
  public let publishableKey: String
  public let expectedAudience: String

  public init(
    projectURL: URL,
    publishableKey: String,
    expectedAudience: String
  ) throws {
    guard projectURL.scheme == "https", projectURL.host != nil else {
      if projectURL.scheme == nil || projectURL.host == nil {
        throw S1RuntimeConfigurationError.invalidProjectURL
      }
      throw S1RuntimeConfigurationError.insecureProjectURL
    }
    guard !publishableKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw S1RuntimeConfigurationError.missingPublishableKey
    }
    guard !expectedAudience.isEmpty else {
      throw S1RuntimeConfigurationError.missingBundleIdentifier
    }

    self.projectURL = projectURL
    self.publishableKey = publishableKey
    self.expectedAudience = expectedAudience
  }

  public static func fromProcess(
    environment: [String: String] = ProcessInfo.processInfo.environment,
    bundleIdentifier: String? = Bundle.main.bundleIdentifier
  ) throws -> S1RuntimeConfiguration {
    guard let rawURL = environment[projectURLEnvironmentKey] else {
      throw S1RuntimeConfigurationError.missingProjectURL
    }
    guard let projectURL = URL(string: rawURL) else {
      throw S1RuntimeConfigurationError.invalidProjectURL
    }
    guard let publishableKey = environment[publishableKeyEnvironmentKey] else {
      throw S1RuntimeConfigurationError.missingPublishableKey
    }
    guard let bundleIdentifier else {
      throw S1RuntimeConfigurationError.missingBundleIdentifier
    }
    return try S1RuntimeConfiguration(
      projectURL: projectURL,
      publishableKey: publishableKey,
      expectedAudience: bundleIdentifier
    )
  }
}
