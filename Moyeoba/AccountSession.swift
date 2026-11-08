import Auth
import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import Security
import Supabase
import Synchronization

struct AccountAuthSession: Equatable, Sendable {
  let accountID: UUID
  var providers: Set<String> = ["apple"]
  var displayName: String?
  var email: String?
}
enum AccountAuthEvent: Sendable {
  case initial, session(AccountAuthSession), signedOut, storageFailure
}

@MainActor
protocol AccountAuthGateway: AnyObject {
  func events() -> AsyncStream<AccountAuthEvent>
  func restore() async throws -> AccountAuthSession?
  func signIn(idToken: String, nonce: String) async throws -> AccountAuthSession
  func signIn(username: String, password: String) async throws -> AccountAuthSession
  func signUp(username: String, password: String) async throws -> AccountAuthSession
  func signOut() async throws
}

// SDK 2.54.1 throws an internal error for errSecItemNotFound, including on
// first launch and repeated logout. Keep absence distinct from real failures
// at the Keychain boundary; the SDK still owns the session format and refresh.
struct ProtectedAuthStorage: AuthLocalStorage, Sendable {
  let service: String
  init(service: String = "io.github.spark-moyeoba.moyeoba.supabase.auth") { self.service = service }
  private func query(_ key: String) -> [String: Any] {
    [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: key]
  }
  func retrieve(key: String) throws -> Data? {
    var query = query(key)
    query[kSecReturnData as String] = true; query[kSecMatchLimit as String] = kSecMatchLimitOne
    var result: CFTypeRef?
    let status = SecItemCopyMatching(query as CFDictionary, &result)
    if status == errSecItemNotFound { return nil }
    try check(status)
    guard let data = result as? Data else { throw LiveError.storage }
    return data
  }
  func store(key: String, value: Data) throws {
    let attributes: [String: Any] = [kSecValueData as String: value, kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
    let status = SecItemAdd(query(key).merging(attributes) { _, new in new } as CFDictionary, nil)
    if status == errSecDuplicateItem { try check(SecItemUpdate(query(key) as CFDictionary, attributes as CFDictionary)) }
    else { try check(status) }
  }
  func remove(key: String) throws {
    let status = SecItemDelete(query(key) as CFDictionary)
    if status != errSecItemNotFound { try check(status) }
  }
  private func check(_ status: OSStatus) throws {
    guard status == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
  }
}

// The SDK catches storage failures internally. Preserve their signal.
final class CheckedAuthStorage: AuthLocalStorage, Sendable {
  private struct Health: Sendable { var failed = false; var foundData = false }
  private let health = Mutex(Health())
  private let storage: any AuthLocalStorage

  init(storage: any AuthLocalStorage = ProtectedAuthStorage()) {
    self.storage = storage
  }
  func store(key: String, value: Data) throws {
    do { try storage.store(key: key, value: value) }
    catch { health.withLock { $0.failed = true }; throw error }
  }
  func retrieve(key: String) throws -> Data? {
    do {
      let data = try storage.retrieve(key: key)
      if data != nil { health.withLock { $0.foundData = true } }
      return data
    } catch { health.withLock { $0.failed = true }; throw error }
  }
  func remove(key: String) throws {
    do { try storage.remove(key: key) }
    catch { health.withLock { $0.failed = true }; throw error }
  }
  func resetHealth() { health.withLock { $0 = Health() } }
  func check(missingSession: Bool = false) throws {
    if health.withLock({ $0.failed || (missingSession && $0.foundData) }) { throw LiveError.storage }
  }
}

struct LiveConfiguration {
  let url: URL
  let publishableKey: String

  static func load(bundle: Bundle = .main, environment: [String: String] = ProcessInfo.processInfo.environment) -> Self? {
    let rawURL = environment["MOYEOBA_SUPABASE_URL"] ?? bundle.object(forInfoDictionaryKey: "MoyeobaSupabaseURL") as? String
    let key = environment["MOYEOBA_SUPABASE_PUBLISHABLE_KEY"] ?? bundle.object(forInfoDictionaryKey: "MoyeobaSupabasePublishableKey") as? String
    guard let rawURL, let url = URL(string: rawURL), let key, !key.isEmpty,
      !key.contains("$("), url.scheme == "https", url.host != nil,
      key.hasPrefix("sb_publishable_") || key.hasPrefix("eyJ")
    else { return nil }
    return Self(url: url, publishableKey: key)
  }
}

@MainActor
final class SupabaseAccountGateway: AccountAuthGateway, LiveAPI {
  let client: SupabaseClient
  private let storage: CheckedAuthStorage
  private let configuration: LiveConfiguration

  init(configuration: LiveConfiguration) {
    let storage = CheckedAuthStorage()
    self.storage = storage
    self.configuration = configuration
    client = SupabaseClient(supabaseURL: configuration.url, supabaseKey: configuration.publishableKey,
      options: SupabaseClientOptions(auth: .init(storage: storage, emitLocalSessionAsInitialSession: true)))
  }

  func events() -> AsyncStream<AccountAuthEvent> {
    let stream = client.auth.authStateChanges
    return AsyncStream { continuation in
      let task = Task { [storage] in
        for await change in stream {
          do { try storage.check() }
          catch { continuation.yield(.storageFailure); continue }
          switch change.event {
          case .initialSession: continuation.yield(.initial)
          case .signedOut, .userDeleted: continuation.yield(.signedOut)
          case .signedIn, .tokenRefreshed:
            if let session = change.session { continuation.yield(.session(Self.accountSession(session))) }
          default: break
          }
        }
        continuation.finish()
      }
      continuation.onTermination = { _ in task.cancel() }
    }
  }

  func restore() async throws -> AccountAuthSession? {
    storage.resetHealth()
    do {
      let session = try await client.auth.session // SDK refreshes expired credentials before returning.
      try storage.check()
      guard !session.isExpired else { throw LiveError.authenticationRequired }
      await client.auth.startAutoRefresh()
      return Self.accountSession(session)
    } catch AuthError.sessionMissing {
      try storage.check(missingSession: true)
      return nil
    } catch {
      try storage.check()
      throw Self.map(error)
    }
  }

  func signIn(idToken: String, nonce: String) async throws -> AccountAuthSession {
    storage.resetHealth()
    do {
      let session = try await client.auth.signInWithIdToken(credentials: .init(provider: .apple, idToken: idToken, nonce: nonce))
      try storage.check()
      guard !session.isExpired else { throw LiveError.authenticationRequired }
      await client.auth.startAutoRefresh()
      return Self.accountSession(session)
    } catch {
      try storage.check()
      throw Self.map(error)
    }
  }

  private static func accountSession(_ session: Session) -> AccountAuthSession {
    // Keep every linked identity so password login cannot skip Apple revocation.
    .init(accountID: session.user.id,
      providers: Set(session.user.identities?.map(\.provider) ?? []),
      displayName: session.user.userMetadata["full_name"]?.stringValue,
      email: session.user.email)
  }

  func signIn(username: String, password: String) async throws -> AccountAuthSession {
    let email = try UsernameAccount.email(for: username)
    storage.resetHealth()
    do {
      let session = try await client.auth.signIn(email: email, password: password)
      try storage.check()
      guard !session.isExpired else { throw LiveError.authenticationRequired }
      await client.auth.startAutoRefresh()
      return Self.accountSession(session)
    } catch {
      try storage.check()
      if let error = error as? AuthError, case .api(_, let code, _, _) = error, code == .invalidCredentials {
        throw LiveError.rejected("invalid_credentials")
      }
      throw Self.map(error)
    }
  }

  func signUp(username: String, password: String) async throws -> AccountAuthSession {
    let email = try UsernameAccount.email(for: username)
    guard password.count >= 8, password.utf8.count <= 72 else { throw LiveError.rejected("invalid_password") }
    // The server creates only a reserved, non-deliverable username identity.
    // Existing Apple/email verification settings remain unchanged.
    var request = URLRequest(url: configuration.url.appending(path: "functions/v1/username-signup"))
    request.httpMethod = "POST"; request.timeoutInterval = 25
    request.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.httpBody = try JSONEncoder().encode(["username": String(email.split(separator: "@")[0]), "password": password])
    let (data, response) = try await URLSession.shared.data(for: request)
    guard let response = response as? HTTPURLResponse else { throw LiveError.connection }
    guard (200..<300).contains(response.statusCode) else {
      struct Failure: Decodable { let code: String }
      throw LiveError.rejected((try? JSONDecoder().decode(Failure.self, from: data).code) ?? "signup_unavailable")
    }
    return try await signIn(username: username, password: password)
  }

  func signOut() async throws {
    storage.resetHealth()
    await client.auth.stopAutoRefresh()
    // Join the SDK's single in-flight refresh before the final removal. A
    // refresh already started before logout must not restore credentials later.
    if client.auth.currentSession != nil { _ = try? await client.auth.refreshSession() }
    do { try await client.auth.signOut(scope: .local) }
    catch {
      try storage.check()
      // The SDK removes local credentials before remote revocation. A network
      // failure must not turn successful local logout into a locked login UI.
      if client.auth.currentSession != nil { throw Self.map(error) }
    }
    try storage.check()
  }

  func call(_ name: String, input: [String: APIValue]?, expectedAccountID: UUID?) async throws -> Data {
    do {
      // Never make an anonymous RPC while restoration/refresh is pending.
      let session = try await client.auth.session
      try storage.check()
      guard expectedAccountID == nil || expectedAccountID == session.user.id else { throw LiveError.accountMismatch }
      let deleting = name == "delete_account"
      let parameters: [String: APIValue] = deleting ? (input ?? [:]) : (input.map { ["p_input": .object($0)] } ?? [:])
      let path = deleting ? "functions/v1/delete-account" : "rest/v1/rpc/\(name)"
      var request = URLRequest(url: configuration.url.appending(path: path))
      request.httpMethod = "POST"; request.timeoutInterval = deleting ? 60 : 25
      // Pin this request to the validated session. Account switching cannot
      // substitute another user's token while a command is being sent.
      request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
      request.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
      request.setValue("api", forHTTPHeaderField: "Content-Profile")
      request.setValue("api", forHTTPHeaderField: "Accept-Profile")
      request.setValue("application/json", forHTTPHeaderField: "Content-Type")
      request.httpBody = try JSONEncoder().encode(parameters)
      let (data, response) = try await URLSession.shared.data(for: request)
      guard let response = response as? HTTPURLResponse else { throw LiveError.connection }
      if response.statusCode == 401 { throw LiveError.authenticationRequired }
      guard (200..<300).contains(response.statusCode) else {
        struct Failure: Decodable { let code: String? }
        let code = (try? JSONDecoder().decode(Failure.self, from: data))?.code
        throw LiveError.rejected(code ?? "unknown")
      }
      try storage.check()
      return data
    } catch { try storage.check(); throw Self.map(error) }
  }

  private static func map(_ error: any Error) -> LiveError {
    if let error = error as? LiveError { return error }
    if let error = error as? PostgrestError {
      if error.code == "PGRST301" || error.code == "PGRST303" { return .authenticationRequired }
      return .rejected(error.code ?? "unknown")
    }
    if let error = error as? AuthError {
      if case .sessionMissing = error { return .authenticationRequired }
      if case .api(_, _, _, let response) = error, response.statusCode == 401 || response.statusCode == 403 {
        return .authenticationRequired
      }
    }
    return .connection
  }
}

enum AccountScreenState: Equatable {
  case restoring, signedOut, authenticating, loading, needsName(UUID)
  case ready(PrivateAccountProfile), failed(LiveError)
}

@MainActor
@Observable
final class AccountSessionModel {
  private(set) var state: AccountScreenState = .restoring
  private(set) var generation = 0
  private(set) var cleanupPending = false
  private(set) var cleanupError: String?
  private(set) var accountID: UUID?
  private(set) var providers: Set<String> = []
  @ObservationIgnored private let gateway: any AccountAuthGateway
  @ObservationIgnored let api: any LiveAPI
  @ObservationIgnored private var eventTask: Task<Void, Never>?
  @ObservationIgnored private var logoutRequested = false
  @ObservationIgnored private var authOperations = 0
  @ObservationIgnored private var cleanupRunning = false
  @ObservationIgnored private var pendingName: String?
  @ObservationIgnored private var pendingEmail: String?

  init(gateway: any AccountAuthGateway, api: any LiveAPI) {
    self.gateway = gateway; self.api = api
  }

  var canSignIn: Bool { state == .signedOut && !cleanupPending }
  var requiresAppleRevocation: Bool { providers.contains("apple") }

  func start() async {
    guard eventTask == nil else { return }
    let events = gateway.events()
    eventTask = Task { [weak self] in
      for await event in events {
        guard let self, !Task.isCancelled else { return }
        await self.receive(event)
      }
    }
    await restore()
  }

  func restore() async {
    guard !cleanupPending else { await settleLogout(); return }
    generation += 1
    let requestGeneration = generation
    accountID = nil; providers = []; state = .restoring
    authOperations += 1
    do {
      let session = try await gateway.restore()
      authOperations -= 1
      guard generation == requestGeneration, !logoutRequested else { await settleLogout(); return }
      guard let session else { state = .signedOut; return }
      accountID = session.accountID
      providers = session.providers
      await reconcile(generation: requestGeneration)
    } catch {
      authOperations -= 1
      guard generation == requestGeneration, !logoutRequested else { await settleLogout(); return }
      state = .failed(error as? LiveError ?? .connection)
    }
  }

  func signIn(idToken: String, nonce: String, displayName: String?, email: String?) async {
    await signIn(displayName: displayName, email: email) {
      try await gateway.signIn(idToken: idToken, nonce: nonce)
    }
  }

  func signIn(username: String, password: String) async {
    await signIn { try await gateway.signIn(username: username, password: password) }
  }

  func signUp(username: String, password: String) async {
    await signIn { try await gateway.signUp(username: username, password: password) }
  }

  private func signIn(displayName: String? = nil, email: String? = nil,
    operation: () async throws -> AccountAuthSession) async {
    guard canSignIn else { return }
    logoutRequested = false; generation += 1
    let requestGeneration = generation
    state = .authenticating; authOperations += 1
    do {
      let session = try await operation()
      authOperations -= 1
      guard generation == requestGeneration, !logoutRequested else { await settleLogout(); return }
      accountID = session.accountID
      providers = session.providers
      pendingName = displayName ?? session.displayName; pendingEmail = email ?? session.email
      await reconcile(generation: requestGeneration)
    } catch {
      authOperations -= 1
      guard generation == requestGeneration, !logoutRequested else { await settleLogout(); return }
      state = error is CancellationError ? .signedOut : .failed(error as? LiveError ?? .connection)
    }
  }

  func completeName(_ name: String) async {
    guard case .needsName(let id) = state else { return }
    let requestGeneration = generation
    state = .loading
    do {
      // Reconcile first: a previous completion may have committed before a timeout.
      let current: AccountResultDTO = try await api.request("reconcile_authenticated_account", [:], expectedAccountID: id)
      guard generation == requestGeneration, accountID == id else { return }
      if case .ready(let profile) = try current.domain(expectedAccountID: id) { state = .ready(profile); return }
      let response: AccountResultDTO = try await api.request("complete_display_name", ["display_name": .string(name)], expectedAccountID: id)
      guard generation == requestGeneration, accountID == id else { return }
      try accept(response, id: id)
    } catch {
      guard generation == requestGeneration, accountID == id else { return }
      if error as? LiveError == .rejected("MV003") { await reconcile(generation: requestGeneration) }
      else { state = .failed(error as? LiveError ?? .connection) }
    }
  }

  func retry() async {
    if logoutRequested { await settleLogout() }
    else if accountID != nil { await reconcile(generation: generation) }
    else { await restore() }
  }

  func logout() async {
    generation += 1; logoutRequested = true
    accountID = nil; providers = []; pendingName = nil; pendingEmail = nil
    state = .signedOut; cleanupPending = true; cleanupError = nil
    await settleLogout()
  }

  func report(_ error: any Error) async {
    if error as? LiveError == .authenticationRequired { await logout() }
  }

  private func reconcile(generation requested: Int) async {
    guard let id = accountID, !logoutRequested else { return }
    state = .loading
    do {
      let response: AccountResultDTO = try await api.request("reconcile_authenticated_account", [
        "initial_display_name": .text(pendingName), "initial_email_address": .text(pendingEmail)], expectedAccountID: id)
      guard generation == requested, accountID == id, !logoutRequested else { return }
      try accept(response, id: id)
      pendingName = nil; pendingEmail = nil
    } catch {
      guard generation == requested, accountID == id, !logoutRequested else { return }
      if error as? LiveError == .authenticationRequired { await logout() }
      else { state = .failed(error as? LiveError ?? .connection) }
    }
  }

  private func accept(_ response: AccountResultDTO, id: UUID) throws {
    switch try response.domain(expectedAccountID: id) {
    case .requiresDisplayName(let id): state = .needsName(id)
    case .ready(let profile): state = .ready(profile)
    }
  }

  private func receive(_ event: AccountAuthEvent) async {
    switch event {
    case .initial: break // Explicit restore owns initial-session expiry handling.
    case .storageFailure:
      if !logoutRequested { generation += 1; state = .failed(.storage) }
    case .signedOut:
      if !logoutRequested { await logout() }
    case .session(let session):
      if logoutRequested {
        cleanupPending = true
        await settleLogout()
      } else if let accountID, accountID != session.accountID {
        await logout()
      } else if accountID == session.accountID {
        providers = session.providers
      }
    }
  }

  private func settleLogout() async {
    guard logoutRequested, !cleanupRunning else { return }
    cleanupRunning = true; cleanupPending = true
    do {
      try await gateway.signOut()
      cleanupError = nil
      // A sign-in/restore already in flight may still write credentials.
      cleanupPending = authOperations > 0
    } catch { cleanupError = LiveError.message(for: error) }
    cleanupRunning = false
  }
}

struct UsernameAccount {
  static let domain = "accounts.moyeoba.invalid"
  static func email(for input: String) throws -> String {
    let username = input.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    guard username.range(of: "^[a-z0-9_]{4,24}$", options: .regularExpression) != nil else {
      throw LiveError.rejected("invalid_username")
    }
    return "\(username)@\(domain)"
  }
  static func username(from email: String?) -> String? {
    guard let email, email.hasSuffix("@\(domain)") else { return nil }
    return String(email.dropLast(domain.count + 1))
  }
}

struct AppleLoginNonce {
  let raw: String
  let hash: String
  static func make() throws -> Self {
    var bytes = [UInt8](repeating: 0, count: 32)
    guard SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes) == errSecSuccess else { throw LiveError.storage }
    let raw = Data(bytes).base64EncodedString()
    return Self(raw: raw, hash: SHA256.hash(data: Data(raw.utf8)).map { String(format: "%02x", $0) }.joined())
  }
}
