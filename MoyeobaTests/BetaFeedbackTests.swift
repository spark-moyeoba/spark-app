import XCTest
@testable import Moyeoba

@MainActor
final class BetaFeedbackTests: XCTestCase {
  private let owner = UUID(uuidString: "11111111-1111-1111-1111-111111111111")!
  private let series = UUID(uuidString: "22222222-2222-2222-2222-222222222222")!
  private let first = UUID(uuidString: "33333333-3333-3333-3333-333333333333")!
  private let second = UUID(uuidString: "44444444-4444-4444-4444-444444444444")!
  private var monday: Date { ISO8601DateFormatter().date(from: "2026-11-09T10:00:00+09:00")! }
  private func block(_ id: UUID, day: Int = 0, linked: Bool = true, title: String = "주짓수") throws -> ScheduleBlock {
    let start = CalendarPage.adding(.day, value: day, to: monday)
    return try ScheduleBlock(id: id, ownerID: owner, title: title, start: start, end: start.addingTimeInterval(3600), seriesID: linked ? series : nil)
  }
  func testSeriesWeekDeletionIncludesSelectedWeekOnlyAndIsAtomic() async throws {
    let a = try block(first), b = try block(second, day: 7)
    let repo = try InMemoryScheduleRepository(currentUserID: owner, schedules: [a,b])
    XCTAssertEqual(ScheduleSeries.selected([a,b], date: monday, scope: .week).map(\.id), [first])
    do { try await repo.deleteBatch(ids: [first, series], actingUserID: owner); XCTFail("missing ID must roll back whole batch") } catch {}
    let before = try await repo.snapshot(); XCTAssertEqual(before.currentUserSchedules, [a,b])
    try await repo.deleteBatch(ids: [first,second], actingUserID: owner)
    let after = try await repo.snapshot(); XCTAssertTrue(after.currentUserSchedules.isEmpty)
  }
  func testSeriesSurvivesEditingOneOccurrenceAndDoesNotMatchSameTitleElsewhere() async throws {
    let a = try block(first), b = try block(second, day: 7, linked: false)
    let repo = try InMemoryScheduleRepository(currentUserID: owner, schedules: [a,b])
    let edited = try await repo.update(id: first, input: .init(title: "수정", start: a.start, end: a.end), actingUserID: owner)
    XCTAssertEqual(edited.seriesID, series)
    XCTAssertEqual(ScheduleSeries.related(to: edited, in: [edited,b]).map(\.id), [first])
  }
  func testLegacyMatchRequiresNameWeekdayAndTimes() throws {
    let a = try block(first, linked: false), b = try block(second, day: 7, linked: false)
    let other = try block(series, day: 1, linked: false)
    XCTAssertEqual(ScheduleSeries.related(to: a, in: [a,b,other]).map(\.id), [first,second])
  }
  func testV3MigrationPreservesEveryAccountAndIDsAndV4SeriesRoundTrip() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let file = directory.appendingPathComponent("device-account-v3.json")
    let old = """
    {"version":3,"installationID":"\(series)","legacy":{"state":"absent"},"accounts":[{"id":"\(owner)","schedules":[{"id":"\(first)","title":"기존 시간표","start":\(monday.timeIntervalSince1970),"end":\(monday.timeIntervalSince1970+3600)}]},{"id":"\(second)","schedules":[]}]}
    """
    try Data(old.utf8).write(to: file)
    let store = try DeviceAccountStore(fileURL: file, legacyURL: nil, accountID: owner)
    XCTAssertEqual(store.installationID, series)
    XCTAssertEqual(try store.schedules(for: owner).first?.id, first)
    XCTAssertEqual(try store.schedules(for: owner).first?.title, "기존 시간표")
    XCTAssertTrue(try store.schedules(for: second).isEmpty)
    try store.replace([block(first)], for: owner)
    let reopened = try DeviceAccountStore(fileURL: file, legacyURL: nil, accountID: owner)
    XCTAssertEqual(try reopened.schedules(for: owner).first?.seriesID, series)
    XCTAssertEqual((try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String:Any])?["version"] as? Int, 4)
  }
  func testHomeRangeUsesSeoulMidnightAndSevenDaysAcrossMonthBoundary() {
    let date = ISO8601DateFormatter().date(from: "2026-11-30T23:30:00+09:00")!
    let week = HomeCalendarRange.week.interval(containing: date, now: date)
    XCTAssertEqual(week.duration, 7*86400)
    XCTAssertEqual(MoyeobaTime.seoulCalendar().component(.hour, from: week.start), 0)
    XCTAssertEqual(MoyeobaTime.seoulCalendar().component(.day, from: week.end), 7)
    XCTAssertEqual(HomeCalendarRange.month.interval(containing: date, now: date).duration, 30*86400)
  }
  func testCalendarSyncImportsOnceThenUpdatesAndDeletesWithoutDuplicating() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try DeviceAccountStore(fileURL: directory.appendingPathComponent("device.json"), legacyURL: nil, accountID: owner)
    let repository = DeviceScheduleRepository(accountID: owner, store: store, api: CalendarTestAPI())
    await repository.synchronize()
    let provider = CalendarTestProvider()
    provider.records = [.init(key: "apple", value: CalendarValue(title: "Apple 일정", start: monday, end: monday.addingTimeInterval(3600)), marker: nil)]
    let sync = AppleCalendarSync(repository: repository, clock: .fixed(monday), provider: provider)
    await sync.enable()
    await sync.synchronize(activities: nil, accountID: owner)
    XCTAssertNil(sync.message)
    await sync.synchronize(activities: nil, accountID: owner)
    var snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.count, 1)
    XCTAssertEqual(store.calendarSync(for: owner).links.count, 1)
    let prior = provider.records[0]
    provider.records = [.init(key: prior.key, value: CalendarValue(title: "Apple에서 수정", start: monday, end: monday.addingTimeInterval(7200)), marker: prior.marker)]
    await sync.synchronize(activities: nil, accountID: owner)
    snapshot = try await repository.snapshot()
    XCTAssertEqual(snapshot.currentUserSchedules.first?.title, "Apple에서 수정")
    provider.records = []
    await sync.synchronize(activities: nil, accountID: owner)
    snapshot = try await repository.snapshot()
    XCTAssertTrue(snapshot.currentUserSchedules.isEmpty)
  }
  func testCalendarApplyComparesContentIndependentlyOfPersistenceOrder() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try DeviceAccountStore(fileURL: directory.appendingPathComponent("device.json"), legacyURL: nil, accountID: owner)
    // ID order is first, second; chronological order is the opposite.
    let later = try block(first, day: 7), earlier = try block(second)
    try store.replace([later, earlier], for: owner)
    let repository = DeviceScheduleRepository(accountID: owner, store: store, api: CalendarTestAPI())
    await repository.synchronize()
    let snapshot = try await repository.snapshot()
    try await repository.applyCalendarChanges([.update(first, .init(title: "순서와 무관한 수정", start: later.start, end: later.end))], expected: snapshot.currentUserSchedules)
    XCTAssertEqual(try store.schedules(for: owner).first { $0.id == first }?.title, "순서와 무관한 수정")
    do {
      try await repository.applyCalendarChanges([.delete(second)], expected: snapshot.currentUserSchedules)
      XCTFail("Actual content changes must still reject stale synchronization")
    } catch { XCTAssertEqual(error as? LiveError, .rejected("MV014")) }
    XCTAssertEqual(try store.schedules(for: owner).count, 2)
  }
  func testCalendarReadFailureAndLogoutPreserveLocalSchedules() async throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: directory) }
    let store = try DeviceAccountStore(fileURL: directory.appendingPathComponent("device.json"), legacyURL: nil, accountID: owner)
    let original = try block(first)
    try store.replace([original], for: owner)
    let repository = DeviceScheduleRepository(accountID: owner, store: store, api: CalendarTestAPI())
    await repository.synchronize()
    let provider = CalendarTestProvider()
    let sync = AppleCalendarSync(repository: repository, clock: .fixed(monday), provider: provider)
    await sync.enable()
    provider.failRead = true
    await sync.synchronize(activities: [], accountID: owner)
    XCTAssertNotNil(sync.message)
    XCTAssertEqual(try store.schedules(for: owner), [original])
    XCTAssertEqual(provider.writes, 0)
    provider.failRead = false; sync.deactivate()
    await sync.synchronize(activities: [], accountID: owner)
    XCTAssertEqual(provider.writes, 0)
  }
  private var range: DateInterval { DateInterval(start: monday.addingTimeInterval(-86400), end: monday.addingTimeInterval(30*86400)) }
  func testCalendarRemoteEditAndDeletionPropagateButLocalEditWinsConflict() throws {
    let a = try block(first), original = CalendarValue(a)
    let link = CalendarSyncDocument.Link(scheduleID: first, eventKey: "apple", baseline: original)
    let edited = CalendarValue(title: "Apple 수정", start: a.start, end: a.end)
    let record = CalendarSyncRecord(key: "apple", value: edited, marker: CalendarSyncPlanner.marker(account: owner, schedule: first))
    let update = CalendarSyncPlanner.plan(account: owner, schedules: [a], records: [record], links: [link], range: range)
    XCTAssertEqual(update.local.count, 1); XCTAssertTrue(update.writes.isEmpty)
    if case .update(let id, let input) = update.local[0] { XCTAssertEqual(id, first); XCTAssertEqual(input.title, "Apple 수정") } else { XCTFail() }
    let deletion = CalendarSyncPlanner.plan(account: owner, schedules: [a], records: [], links: [link], range: range)
    if case .delete(let id) = deletion.local.first { XCTAssertEqual(id, first) } else { XCTFail() }
    let locallyEdited = try block(first, title: "모여바 수정")
    let conflict = CalendarSyncPlanner.plan(account: owner, schedules: [locallyEdited], records: [record], links: [link], range: range)
    XCTAssertTrue(conflict.local.isEmpty); XCTAssertEqual(conflict.writes.first?.value.title, "모여바 수정")
  }
  func testCalendarLocalDeletionDoesNotReimportAndGroupMirrorIsNotPersonal() throws {
    let a = try block(first), value = CalendarValue(a)
    let records = [CalendarSyncRecord(key: "apple", value: value, marker: CalendarSyncPlanner.marker(account: owner, schedule: first)),
      CalendarSyncRecord(key: "group", value: value, marker: "moyeoba://calendar/\(owner)/group/\(series)")]
    let plan = CalendarSyncPlanner.plan(account: owner, schedules: [], records: records, links: [.init(scheduleID: first, eventKey: "apple", baseline: value)], range: range)
    XCTAssertEqual(plan.deletes, ["apple"]); XCTAssertTrue(plan.local.isEmpty); XCTAssertTrue(plan.writes.isEmpty)
  }
  func testCalendarIdentifierChangeAndInterruptedWriteRecoverWithoutDuplicate() throws {
    let a = try block(first), value = CalendarValue(a)
    let record = CalendarSyncRecord(key: "new-id", value: value, marker: CalendarSyncPlanner.marker(account: owner, schedule: first))
    let changedID = CalendarSyncPlanner.plan(account: owner, schedules: [a], records: [record], links: [.init(scheduleID: first, eventKey: "old-id", baseline: value)], range: range)
    XCTAssertTrue(changedID.local.isEmpty); XCTAssertTrue(changedID.writes.isEmpty)
    XCTAssertEqual(changedID.links.first?.eventKey, "new-id")
    let recovered = CalendarSyncPlanner.plan(account: owner, schedules: [a], records: [record], links: [], range: range)
    XCTAssertTrue(recovered.local.isEmpty); XCTAssertTrue(recovered.writes.isEmpty)
  }
  func testCalendarImportedIDStablePerAccountAndOutsideWindowAbsencePreserved() throws {
    XCTAssertEqual(CalendarSyncPlanner.importedID(account: owner, key: "a"), CalendarSyncPlanner.importedID(account: owner, key: "a"))
    XCTAssertNotEqual(CalendarSyncPlanner.importedID(account: owner, key: "a"), CalendarSyncPlanner.importedID(account: second, key: "a"))
    let a = try block(first, day: 50), value = CalendarValue(a)
    let plan = CalendarSyncPlanner.plan(account: owner, schedules: [a], records: [], links: [.init(scheduleID: first, eventKey: "x", baseline: value)], range: range)
    XCTAssertTrue(plan.local.isEmpty); XCTAssertTrue(plan.writes.isEmpty); XCTAssertEqual(plan.links.count, 1)
  }
}

@MainActor
private final class CalendarTestAPI: LiveAPI {
  private var published = Data("{\"availability\":null}".utf8)
  func call(_ name: String, input: [String: APIValue]?, expectedAccountID: UUID?) async throws -> Data {
    if name == "publish_availability" {
      let data = try JSONEncoder().encode(input)
      let payload = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
      published = try JSONSerialization.data(withJSONObject: ["availability": ["installation_id": payload["installation_id"]!, "intervals": payload["intervals"]!, "revision": 1, "fingerprint": "test"]])
    }
    return published
  }
}
@MainActor
private final class CalendarTestProvider: CalendarSyncProviding {
  var records: [CalendarSyncRecord] = []
  var failRead = false
  var writes = 0
  func requestAccess() async throws {}
  func createCalendar(title: String) throws -> String { "dedicated" }
  func read(calendarID: String, range: DateInterval, knownLinks: [CalendarSyncDocument.Link]) throws -> [CalendarSyncRecord] {
    if failRead { throw CalendarSyncFailure.permission }; return records
  }
  func save(calendarID: String, key: String?, value: CalendarValue, marker: String) throws -> String {
    writes += 1
    let id = key ?? "saved-" + String(writes)
    records.removeAll { $0.key == id }; records.append(.init(key: id, value: value, marker: marker))
    return id
  }
  func remove(key: String) throws { records.removeAll { $0.key == key } }
  func removeCalendar(id: String) throws { records = [] }
}
