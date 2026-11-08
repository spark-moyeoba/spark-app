import Foundation
import XCTest
@testable import Moyeoba

@MainActor
final class LiveAccountTests: XCTestCase {
  private let a = UUID(uuidString: "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaa1")!
  private let b = UUID(uuidString: "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbb2")!
  private let blockID = UUID(uuidString: "eeeeeeee-eeee-4eee-8eee-eeeeeeeeeee1")!

  func testRealKeychainMissingReadAndRepeatedDeleteAreNormal() throws {
    let storage = CheckedAuthStorage(storage: ProtectedAuthStorage(service: "moyeoba-test-\(UUID())"))
    defer { try? storage.remove(key: "session") }
    XCTAssertNil(try storage.retrieve(key: "session"))
    try storage.check(missingSession: true)
    try storage.remove(key: "session")
    try storage.store(key: "session", value: Data("test-session".utf8))
    XCTAssertEqual(try storage.retrieve(key: "session"), Data("test-session".utf8))
    try storage.store(key: "session", value: Data("updated-session".utf8))
    XCTAssertEqual(try storage.retrieve(key: "session"), Data("updated-session".utf8))
    storage.resetHealth()
    try storage.remove(key: "session")
    try storage.remove(key: "session")
    XCTAssertNil(try storage.retrieve(key: "session"))
    try storage.check(missingSession: true)
  }

  func testAccountDTOAcceptsAdditiveFieldsButRejectsWrongAccountAndTypes() throws {
    let valid = Data("""
      {"contract_version":1.0,"state":"ready","future_field":true,"profile":{"member":{"account_id":"\(a)","display_name":"Alice"},"email_address":null}}
      """.utf8)
    let dto = try JSONDecoder().decode(AccountResultDTO.self, from: valid)
    XCTAssertEqual(try dto.domain(expectedAccountID: a), .ready(.init(member: .init(id: a, displayName: "Alice"), emailAddress: nil)))
    XCTAssertThrowsError(try dto.domain(expectedAccountID: b)) { XCTAssertEqual($0 as? LiveError, .accountMismatch) }
    let invalid = Data(String(decoding: valid, as: UTF8.self).replacingOccurrences(of: "1.0", with: "true").utf8)
    XCTAssertThrowsError(try JSONDecoder().decode(AccountResultDTO.self, from: invalid))
  }

  func testLogoutDiscardsLateRestorationAndCleansCredentialsAgain() async {
    let auth = TestAuthGateway()
    auth.waitForRestore = true
    let api = TestLiveAPI()
    let model = AccountSessionModel(gateway: auth, api: api)
    let task = Task { await model.restore() }
    await auth.enteredRestore()
    await model.logout()
    XCTAssertEqual(model.state, .signedOut)
    XCTAssertFalse(model.canSignIn)
    auth.restoreContinuation?.resume(returning: .init(accountID: a))
    await task.value
    XCTAssertEqual(model.state, .signedOut)
    XCTAssertTrue(model.canSignIn)
    XCTAssertEqual(auth.signOutCount, 2)
    XCTAssertEqual(api.calls, 0)
  }

  func testProtectedStorageFailureNeverBecomesFreshAnonymousLogin() async {
    let auth = TestAuthGateway(); auth.restoreError = .storage
    let model = AccountSessionModel(gateway: auth, api: TestLiveAPI())
    await model.restore()
    XCTAssertEqual(model.state, .failed(.storage))
    XCTAssertFalse(model.canSignIn)
    auth.signOutError = .storage
    await model.logout()
    XCTAssertTrue(model.cleanupPending)
    XCTAssertFalse(model.canSignIn)
    auth.signOutError = nil
    await model.retry()
    XCTAssertTrue(model.canSignIn)
  }

  func testUsernameIdentityCannotBeAnAppleEmailAddress() throws {
    XCTAssertEqual(try UsernameAccount.email(for: " Test_User "), "test_user@accounts.moyeoba.invalid")
    XCTAssertEqual(UsernameAccount.username(from: "test_user@accounts.moyeoba.invalid"), "test_user")
    XCTAssertNil(UsernameAccount.username(from: "test_user@example.com"))
    for invalid in ["abc", "name@example.com", "name+tag", "한글아이디", String(repeating: "a", count: 25)] {
      XCTAssertThrowsError(try UsernameAccount.email(for: invalid))
    }
  }

  func testUsernameLoginReconcilesTheAuthenticatedAccount() async {
    let auth = TestAuthGateway()
    auth.usernameSession = .init(accountID: a, providers: ["email"], displayName: "Beta member", email: "test_user@accounts.moyeoba.invalid")
    let api = TestLiveAPI()
    api.accountResponse = Data("{\"contract_version\":1,\"state\":\"requires_display_name\",\"account_id\":\"\(a)\"}".utf8)
    let model = AccountSessionModel(gateway: auth, api: api)
    await model.restore()
    await model.signIn(username: "test_user", password: "test-password")
    XCTAssertEqual(model.state, .needsName(a))
    XCTAssertEqual(api.expectedID, a)
    XCTAssertEqual(api.accountInput?["initial_display_name"], .string("Beta member"))
    XCTAssertEqual(model.providers, ["email"])
    XCTAssertFalse(model.requiresAppleRevocation)
  }

  func testWrongPasswordDoesNotReconcileAnAccount() async {
    let auth = TestAuthGateway(); auth.rejectUsername = true
    let api = TestLiveAPI()
    let model = AccountSessionModel(gateway: auth, api: api)
    await model.restore()
    await model.signIn(username: "test_user", password: "test-password")
    XCTAssertEqual(model.state, .failed(.rejected("invalid_credentials")))
    XCTAssertNil(model.accountID)
    XCTAssertEqual(api.calls, 0)
  }

  func testLogoutDiscardsLateUsernameLogin() async {
    let auth = TestAuthGateway(); auth.waitForUsername = true
    let api = TestLiveAPI()
    let model = AccountSessionModel(gateway: auth, api: api)
    await model.restore()
    let task = Task { await model.signIn(username: "test_user", password: "test-password") }
    await auth.enteredUsername()
    await model.logout()
    XCTAssertFalse(model.canSignIn)
    auth.usernameContinuation?.resume(returning: .init(accountID: a, providers: ["email"]))
    await task.value
    XCTAssertTrue(model.canSignIn)
    XCTAssertNil(model.accountID)
    XCTAssertEqual(model.providers, [])
    XCTAssertEqual(auth.signOutCount, 2)
    XCTAssertEqual(api.calls, 0)
  }

  func testLinkedAppleIdentityStillRequiresRevocationAfterUsernameLogin() async {
    let auth = TestAuthGateway()
    auth.usernameSession = .init(accountID: a, providers: ["email", "apple"])
    let api = TestLiveAPI()
    api.accountResponse = Data("{\"contract_version\":1,\"state\":\"requires_display_name\",\"account_id\":\"\(a)\"}".utf8)
    let model = AccountSessionModel(gateway: auth, api: api)
    await model.restore()
    await model.signIn(username: "test_user", password: "test-password")
    XCTAssertTrue(model.requiresAppleRevocation)
    await model.logout()
    XCTAssertFalse(model.requiresAppleRevocation)
  }

  func testScopedAPIDiscardsOldAccountCompletion() async {
    let api = TestLiveAPI(); api.suspend = true
    var current = true
    let scoped = AccountScopedAPI(base: api, accountID: a, isCurrent: { current })
    let task = Task { try await scoped.call("test", input: nil, expectedAccountID: nil) }
    await api.enteredCall()
    current = false
    api.continuation?.resume(returning: Data("{}".utf8))
    do { _ = try await task.value; XCTFail("Stale completion accepted") }
    catch { XCTAssertEqual(error as? LiveError, .authenticationRequired) }
    XCTAssertEqual(api.expectedID, a)
    await XCTAssertThrowsErrorAsync(try await scoped.call("test", input: nil, expectedAccountID: b))
    XCTAssertEqual(api.calls, 1)
  }

  func testRevokedSessionInvalidatesCurrentWorkspace() async {
    let api = TestLiveAPI(); api.callError = .authenticationRequired
    var invalidated = false
    let scoped = AccountScopedAPI(base: api, accountID: a, authenticationFailed: { invalidated = true })
    await XCTAssertThrowsErrorAsync(try await scoped.call("list_groups", input: nil, expectedAccountID: nil))
    XCTAssertTrue(invalidated)
  }

  func testPublishedBusyRoundsOutwardWithoutChangingRawDates() throws {
    let raw = try ScheduleBlock(id: blockID, ownerID: a, title: "Precise",
      start: Date(timeIntervalSince1970: 1800000000.25), end: Date(timeIntervalSince1970: 1800003600.75))
    XCTAssertEqual(DeviceScheduleRepository.busy([raw]), [.init(start: 1800000000, end: 1800003601)])
    XCTAssertEqual(raw.start.timeIntervalSince1970, 1800000000.25)
    XCTAssertEqual(raw.end.timeIntervalSince1970, 1800003600.75)
  }

  func testV3DiscardsDemoWithoutImportAndKeepsAccountsSeparate() throws {
    let directory = temporaryDirectory()
    defer { try? FileManager.default.removeItem(at: directory) }
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let legacy = directory.appendingPathComponent("demo.json")
    try Data("{\"schemaVersion\":2,\"demo\":true}".utf8).write(to: legacy)
    let url = directory.appendingPathComponent("v3.json")
    let first = try DeviceAccountStore(fileURL: url, legacyURL: legacy, accountID: a, installationID: blockID)
    XCTAssertEqual(try first.schedules(for: a), [])
    XCTAssertFalse(FileManager.default.fileExists(atPath: legacy.path))
    try first.replace([block()], for: a)
    let second = try DeviceAccountStore(fileURL: url, legacyURL: legacy, accountID: b)
    XCTAssertEqual(second.installationID, blockID)
    XCTAssertEqual(try second.schedules(for: a), [block()])
    XCTAssertEqual(try second.schedules(for: b), [])
    let object = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
    XCTAssertEqual((object["legacy"] as? [String: Any])?["state"] as? String, "discarded")
    XCTAssertEqual(Set(object.keys), ["version", "installationID", "legacy", "accounts"])
    XCTAssertThrowsError(try second.replace([block()], for: b))
    let before = try Data(contentsOf: url)
    let unknown = Data(String(decoding: before, as: UTF8.self).replacingOccurrences(of: "\"version\":4", with: "\"version\":99").utf8)
    try unknown.write(to: url)
    XCTAssertThrowsError(try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: a)) { XCTAssertEqual($0 as? DeviceStoreError, .unsupportedVersion(99)) }
    XCTAssertEqual(try Data(contentsOf: url), unknown)
    let futureLegacy = Data("{\"schemaVersion\":99}".utf8)
    try futureLegacy.write(to: legacy)
    XCTAssertThrowsError(try DeviceAccountStore(fileURL: directory.appendingPathComponent("new-v3.json"), legacyURL: legacy, accountID: a)) {
      XCTAssertEqual($0 as? DeviceStoreError, .unsupportedVersion(99))
    }
    XCTAssertEqual(try Data(contentsOf: legacy), futureLegacy)
  }

  func testFailedAtomicReplacePreservesScheduleRevisionAndFile() throws {
    let fs = TestDeviceFileSystem()
    let store = try DeviceAccountStore(fileURL: URL(fileURLWithPath: "/test/device.json"), legacyURL: nil, accountID: a, fileSystem: fs, installationID: blockID)
    let before = fs.file
    fs.failReplace = true
    XCTAssertThrowsError(try store.replace([block()], for: a))
    XCTAssertEqual(store.revision, 0)
    XCTAssertEqual(try store.schedules(for: a), [])
    XCTAssertEqual(fs.file, before)
  }

  func testPublishFailurePreservesLocalBatchAndRelaunchRecovers() async throws {
    let fs = TestDeviceFileSystem()
    let url = URL(fileURLWithPath: "/test/device.json")
    let store = try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: a, fileSystem: fs, installationID: b)
    let api = TestLiveAPI(); api.failPublish = true
    let repository = DeviceScheduleRepository(accountID: a, store: store, api: api, uuidGenerator: .deterministic([blockID]))
    let input = ScheduleBlockInput(title: "Private title", start: block().start, end: block().end)
    let created = try await repository.createBatch([input], actingUserID: a)
    XCTAssertEqual(created.map(\.id), [blockID])
    XCTAssertEqual(repository.syncState, .pending)
    XCTAssertFalse(repository.canCoordinate)
    XCTAssertEqual(try store.schedules(for: a).count, 1)
    XCTAssertFalse(String(decoding: api.publishedBody ?? Data(), as: UTF8.self).contains("Private title"))
    api.failPublish = false
    let restored = try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: a, fileSystem: fs)
    let relaunched = DeviceScheduleRepository(accountID: a, store: restored, api: api)
    await relaunched.synchronize()
    XCTAssertEqual(relaunched.syncState, .synced)
    XCTAssertTrue(relaunched.canCoordinate)
    let before = fs.file
    await XCTAssertThrowsErrorAsync(try await relaunched.createBatch([input, .init(title: "", start: input.start, end: input.end)], actingUserID: a))
    XCTAssertEqual(fs.file, before)
    XCTAssertEqual(restored.revision, 0)
  }

  func testDeletionClearsOnlyCurrentAccountAndPreservesDataOnWriteFailure() throws {
    let fs = TestDeviceFileSystem()
    let url = URL(fileURLWithPath: "/test/device.json")
    let first = try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: a, fileSystem: fs)
    try first.replace([block()], for: a)
    let store = try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: b, fileSystem: fs)
    let other = try ScheduleBlock(id: blockID, ownerID: b, title: "Other account", start: block().start, end: block().end)
    try store.replace([other], for: b)
    let repository = DeviceScheduleRepository(accountID: a, store: store, api: TestLiveAPI())
    let before = fs.file
    fs.failReplace = true
    XCTAssertThrowsError(try repository.clearForAccountDeletion())
    XCTAssertEqual(fs.file, before)
    XCTAssertEqual(try store.schedules(for: a), [block()])
    fs.failReplace = false
    try repository.clearForAccountDeletion()
    XCTAssertThrowsError(try store.schedules(for: a))
    XCTAssertEqual(try store.schedules(for: b), [other])
    XCTAssertFalse(repository.canCoordinate)
    try repository.clearForAccountDeletion() // A server retry need not recreate a local account.
    let restored = try DeviceAccountStore(fileURL: url, legacyURL: nil, accountID: b, fileSystem: fs)
    XCTAssertThrowsError(try restored.schedules(for: a))
    XCTAssertEqual(try restored.schedules(for: b), [other])
  }

  private func block() -> ScheduleBlock {
    try! ScheduleBlock(id: blockID, ownerID: a, title: "Private title", start: MoyeobaTime.testReferenceDate.addingTimeInterval(3600), end: MoyeobaTime.testReferenceDate.addingTimeInterval(7200))
  }
  private func temporaryDirectory() -> URL { FileManager.default.temporaryDirectory.appendingPathComponent("moyeoba-live-\(UUID())") }
}

@MainActor
private final class TestAuthGateway: AccountAuthGateway {
  var usernameSession: AccountAuthSession?
  var rejectUsername = false
  var waitForUsername = false
  var usernameContinuation: CheckedContinuation<AccountAuthSession, Never>?
  var usernameEntered: CheckedContinuation<Void, Never>?
  var waitForRestore = false
  var restoreContinuation: CheckedContinuation<AccountAuthSession?, Never>?
  var restoreEntered: CheckedContinuation<Void, Never>?
  var restoreError: LiveError?
  var signOutError: LiveError?
  var signOutCount = 0
  func events() -> AsyncStream<AccountAuthEvent> { AsyncStream { $0.finish() } }
  func enteredRestore() async { if restoreContinuation == nil { await withCheckedContinuation { restoreEntered = $0 } } }
  func restore() async throws -> AccountAuthSession? {
    if let restoreError { throw restoreError }
    if waitForRestore { return await withCheckedContinuation { restoreContinuation = $0; restoreEntered?.resume(); restoreEntered = nil } }
    return nil
  }
  func signIn(idToken: String, nonce: String) async throws -> AccountAuthSession { throw LiveError.connection }
  func enteredUsername() async { if usernameContinuation == nil { await withCheckedContinuation { usernameEntered = $0 } } }
  func signUp(username: String, password: String) async throws -> AccountAuthSession { try await signIn(username: username, password: password) }
  func signIn(username: String, password: String) async throws -> AccountAuthSession {
    if rejectUsername { throw LiveError.rejected("invalid_credentials") }
    if waitForUsername { return await withCheckedContinuation { usernameContinuation = $0; usernameEntered?.resume(); usernameEntered = nil } }
    guard let usernameSession else { throw LiveError.connection }
    return usernameSession
  }
  func signOut() async throws { signOutCount += 1; if let signOutError { throw signOutError } }
}

@MainActor
private final class TestLiveAPI: LiveAPI {
  var accountResponse: Data?
  var accountInput: [String: APIValue]?
  var calls = 0
  var expectedID: UUID?
  var suspend = false
  var failPublish = false
  var callError: LiveError?
  var publishedBody: Data?
  var published = Data("{\"availability\":null}".utf8)
  var continuation: CheckedContinuation<Data, Never>?
  var callEntered: CheckedContinuation<Void, Never>?
  func enteredCall() async { if continuation == nil { await withCheckedContinuation { callEntered = $0 } } }
  func call(_ name: String, input: [String: APIValue]?, expectedAccountID: UUID?) async throws -> Data {
    calls += 1; expectedID = expectedAccountID
    if let callError { throw callError }
    if name == "reconcile_authenticated_account", let accountResponse { accountInput = input; return accountResponse }
    if suspend { return await withCheckedContinuation { continuation = $0; callEntered?.resume(); callEntered = nil } }
    if name == "read_my_availability" { return published }
    if name == "publish_availability" {
      let data = try JSONEncoder().encode(input); publishedBody = data
      if failPublish { throw LiveError.connection }
      let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
      published = try JSONSerialization.data(withJSONObject: ["availability": ["installation_id":payload["installation_id"]!, "intervals":payload["intervals"]!, "revision":1,"fingerprint":"test"]])
      return published
    }
    return Data("{}".utf8)
  }
}

private final class TestDeviceFileSystem: AppSnapshotFileSystem {
  var file: Data?
  var temporary: Data?
  var failReplace = false
  func fileSize(at url: URL) throws -> Int { guard let file else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(ENOENT)) }; return file.count }
  func read(from url: URL) throws -> Data { try XCTUnwrap(file) }
  func writeTemporary(_ data: Data, to url: URL) throws { temporary = data }
  func replaceAtomically(itemAt temporaryURL: URL, targetURL: URL) throws {
    if failReplace { throw DeviceStoreError.unavailable }; file = temporary
  }
  func removeIfPresent(at url: URL) { temporary = nil }
}
