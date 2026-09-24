import Foundation

public struct S1SessionSummary: Equatable, Sendable {
  public let accountID: UUID
  public let expiresAt: Date
  public let isExpired: Bool

  public init(accountID: UUID, expiresAt: Date, isExpired: Bool) {
    self.accountID = accountID
    self.expiresAt = expiresAt
    self.isExpired = isExpired
  }
}

public enum S1ProviderAuthEvent: Equatable, Sendable {
  case initialSession(S1SessionSummary?)
  case signedIn(S1SessionSummary)
  case tokenRefreshed(S1SessionSummary)
  case signedOut
}

public enum S1SessionState: Equatable, Sendable {
  case restoring
  case signedOut(warning: String?)
  case authenticating
  case refreshingStoredSession(S1SessionSummary)
  case authenticated(S1SessionSummary)
}

public enum S1SessionEventDisposition: Equatable, Sendable {
  case accepted
  case removeLateCurrentSession
}

public struct S1SessionStateMachine: Equatable, Sendable {
  public private(set) var state: S1SessionState = .restoring
  private var sessionEventsAreFenced = false
  private var logoutCleanupIsPending = false

  public init() {}

  public var canBeginAuthentication: Bool {
    if case .signedOut = state, !logoutCleanupIsPending {
      return true
    }
    return false
  }

  @discardableResult
  public mutating func receive(
    _ event: S1ProviderAuthEvent
  ) -> S1SessionEventDisposition {
    if sessionEventsAreFenced, event.hasSession {
      logoutCleanupIsPending = true
      return .removeLateCurrentSession
    }

    switch event {
    case .initialSession(let session):
      guard let session else {
        sessionEventsAreFenced = true
        logoutCleanupIsPending = false
        state = .signedOut(warning: nil)
        return .accepted
      }
      state =
        session.isExpired
        ? .refreshingStoredSession(session)
        : .authenticated(session)
    case .signedIn(let session), .tokenRefreshed(let session):
      state =
        session.isExpired
        ? .refreshingStoredSession(session)
        : .authenticated(session)
    case .signedOut:
      sessionEventsAreFenced = true
      logoutCleanupIsPending = false
      state = .signedOut(warning: nil)
    }
    return .accepted
  }

  public mutating func beginAuthentication() {
    guard canBeginAuthentication else { return }
    sessionEventsAreFenced = false
    state = .authenticating
  }

  public mutating func fail(_ message: String) {
    sessionEventsAreFenced = true
    logoutCleanupIsPending = false
    state = .signedOut(warning: message)
  }

  public mutating func requestLogout() {
    sessionEventsAreFenced = true
    logoutCleanupIsPending = true
    state = .signedOut(warning: nil)
  }

  public mutating func recordRemoteLogoutWarning(_ message: String) {
    sessionEventsAreFenced = true
    state = .signedOut(warning: message)
  }
}

extension S1ProviderAuthEvent {
  fileprivate var hasSession: Bool {
    switch self {
    case .initialSession(.some), .signedIn, .tokenRefreshed:
      true
    case .initialSession(.none), .signedOut:
      false
    }
  }
}

public protocol S1AuthSessionGateway: Sendable {
  func authEvents() -> AsyncStream<S1ProviderAuthEvent>
  func signInWithApple(idToken: String, rawNonce: String) async throws
    -> S1SessionSummary
  func signOutCurrentSession() async throws
}
