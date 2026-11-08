import CryptoKit
import EventKit
import Foundation
import Observation
import SwiftUI

// Versioned device persistence DTOs, never sent to the Moyeoba server.
struct CalendarValue: Codable, Equatable, Sendable {
  let title: String
  let start: Double
  let end: Double
  init(title: String, start: Date, end: Date) {
    self.title = title; self.start = start.timeIntervalSince1970; self.end = end.timeIntervalSince1970
  }
  init(_ schedule: ScheduleBlock) { self.init(title: schedule.title, start: schedule.start, end: schedule.end) }
  var input: ScheduleBlockInput { .init(title: title, start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end)) }
  var valid: Bool { !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && start.isFinite && end.isFinite && start < end }
}
struct CalendarSyncDocument: Codable, Equatable {
  struct Link: Codable, Equatable {
    let scheduleID: UUID
    let eventKey: String
    let baseline: CalendarValue
  }
  var enabled = false
  var calendarID: String?
  var links: [Link] = []
  var groupEventKeys: [String: String] = [:]
}
enum CalendarScheduleChange {
  case create(UUID, ScheduleBlockInput), update(UUID, ScheduleBlockInput), delete(UUID)
}
struct CalendarSyncRecord: Equatable {
  let key: String
  let value: CalendarValue
  let marker: String?
}
struct CalendarSyncPlan {
  struct Write { let scheduleID: UUID; let value: CalendarValue; let existingKey: String? }
  var local: [CalendarScheduleChange] = []
  var writes: [Write] = []
  var deletes: [String] = []
  var links: [CalendarSyncDocument.Link] = []
}

enum CalendarSyncPlanner {
  static func marker(account: UUID, schedule: UUID) -> String { "moyeoba://calendar/\(account.uuidString)/schedule/\(schedule.uuidString)" }
  static func importedID(account: UUID, key: String) -> UUID {
    let bytes = Array(SHA256.hash(data: Data((account.uuidString + ":" + key).utf8)).prefix(16))
    return UUID(uuid: (bytes[0],bytes[1],bytes[2],bytes[3],bytes[4],bytes[5],bytes[6],bytes[7],bytes[8],bytes[9],bytes[10],bytes[11],bytes[12],bytes[13],bytes[14],bytes[15]))
  }
  static func plan(account: UUID, schedules: [ScheduleBlock], records: [CalendarSyncRecord], links: [CalendarSyncDocument.Link], range: DateInterval) -> CalendarSyncPlan {
    var plan = CalendarSyncPlan()
    let local = Dictionary(uniqueKeysWithValues: schedules.map { ($0.id, $0) })
    let linked = Dictionary(uniqueKeysWithValues: links.map { ($0.scheduleID, $0) })
    var consumed: Set<String> = []
    let eligible = records.filter { $0.marker?.contains("/group/") != true }
    for id in Set(local.keys).union(linked.keys).sorted(by: { $0.uuidString < $1.uuidString }) {
      let schedule = local[id], link = linked[id]
      let remote = eligible.first { $0.marker == marker(account: account, schedule: id) }
        ?? eligible.first { $0.key == link?.eventKey }
      if let remote { consumed.insert(remote.key) }
      guard let schedule else {
        // A locally removed schedule is a tombstone while its old link exists.
        if let remote { plan.deletes.append(remote.key) }
        continue
      }
      let value = CalendarValue(schedule)
      if link == nil, remote == nil, !(schedule.start < range.end && schedule.end > range.start) { continue }
      if let remote {
        if let link, value == link.baseline, remote.value != link.baseline, remote.value.valid {
          plan.local.append(.update(id, remote.value.input))
          plan.links.append(.init(scheduleID: id, eventKey: remote.key, baseline: remote.value))
        } else {
          // Simultaneous edits use the app copy, as disclosed in Settings.
          if value != remote.value || remote.marker != marker(account: account, schedule: id) {
            plan.writes.append(.init(scheduleID: id, value: value, existingKey: remote.key))
          }
          plan.links.append(.init(scheduleID: id, eventKey: remote.key, baseline: value))
        }
      } else if let link, value == link.baseline,
        range.contains(Date(timeIntervalSince1970: link.baseline.start)) {
        plan.local.append(.delete(id))
      } else if let link, !range.contains(Date(timeIntervalSince1970: link.baseline.start)) {
        // Absence outside the complete query window is not evidence of deletion.
        plan.links.append(link)
      } else {
        plan.writes.append(.init(scheduleID: id, value: value, existingKey: nil))
      }
    }
    for remote in eligible where !consumed.contains(remote.key) && remote.value.valid {
      // Ignore copied app-owned events from other accounts/calendars. A UUID URL
      // on our own event recovers a write interrupted before the local journal.
      let prefix = "moyeoba://calendar/\(account.uuidString)/schedule/"
      let id: UUID
      if let marker = remote.marker, marker.hasPrefix("moyeoba:") {
        guard marker.hasPrefix(prefix), let recovered = UUID(uuidString: String(marker.dropFirst(prefix.count))) else { continue }
        id = recovered
      } else { id = importedID(account: account, key: remote.key) }
      if local[id] == nil { plan.local.append(.create(id, remote.value.input)) }
      let value = local[id].map(CalendarValue.init) ?? remote.value
      plan.writes.append(.init(scheduleID: id, value: value, existingKey: remote.key))
    }
    return plan
  }
}

enum CalendarSyncFailure: Error {
  case permission, missingCalendar, noSource, changed, invalidData
  var message: String {
    switch self {
    case .permission: "설정 앱에서 모여바의 캘린더 전체 접근을 허용해 주세요. 기존 시간표는 유지됩니다."
    case .missingCalendar: "연결한 전용 캘린더를 찾지 못했습니다. 캘린더 계정을 확인하거나 새 전용 캘린더로 연결해 주세요. 시간표는 그대로 유지됩니다."
    case .noSource: "일정을 저장할 캘린더 계정이 없습니다. 설정 앱에서 iCloud 캘린더를 켜 주세요."
    case .changed: "동기화 중 일정이 바뀌었습니다. 다시 반영해 주세요."
    case .invalidData: "일부 캘린더 일정을 읽을 수 없습니다. 기존 시간표는 유지됩니다."
    }
  }
}

@MainActor
protocol CalendarSyncProviding: AnyObject {
  func requestAccess() async throws
  func createCalendar(title: String) throws -> String
  func read(calendarID: String, range: DateInterval, knownLinks: [CalendarSyncDocument.Link]) throws -> [CalendarSyncRecord]
  func save(calendarID: String, key: String?, value: CalendarValue, marker: String) throws -> String
  func remove(key: String) throws
  func removeCalendar(id: String) throws
}

@MainActor
final class EventKitCalendarSyncProvider: CalendarSyncProviding {
  private let store = EKEventStore()
  private var fetched: [String: EKEvent] = [:]
  func requestAccess() async throws {
    if EKEventStore.authorizationStatus(for: .event) != .fullAccess {
      guard try await store.requestFullAccessToEvents() else { throw CalendarSyncFailure.permission }
    }
  }
  private func calendar(_ id: String) throws -> EKCalendar {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw CalendarSyncFailure.permission }
    guard let calendar = store.calendar(withIdentifier: id), calendar.allowsContentModifications else { throw CalendarSyncFailure.missingCalendar }
    return calendar
  }
  func createCalendar(title: String) throws -> String {
    guard EKEventStore.authorizationStatus(for: .event) == .fullAccess else { throw CalendarSyncFailure.permission }
    let calendar = EKCalendar(for: .event, eventStore: store)
    guard let source = store.defaultCalendarForNewEvents?.source
      ?? store.sources.first(where: { $0.sourceType == .calDAV })
      ?? store.sources.first(where: { $0.sourceType == .local }) else { throw CalendarSyncFailure.noSource }
    calendar.title = title; calendar.source = source
    try store.saveCalendar(calendar, commit: true)
    return calendar.calendarIdentifier
  }
  func read(calendarID: String, range: DateInterval, knownLinks: [CalendarSyncDocument.Link]) throws -> [CalendarSyncRecord] {
    let calendar = try calendar(calendarID)
    let predicate = store.predicateForEvents(withStart: range.start, end: range.end, calendars: [calendar])
    var events = store.events(matching: predicate)
    // A linked event moved beyond the query window is an edit, not a deletion.
    // Nonrecurring exported events can be resolved directly by their local ID.
    let identifiers = Set(events.compactMap(\.eventIdentifier))
    for link in knownLinks where !link.eventKey.contains("@") && !identifiers.contains(link.eventKey) {
      if let event = store.event(withIdentifier: link.eventKey), event.calendar.calendarIdentifier == calendarID { events.append(event) }
    }
    fetched = [:]
    var records: [CalendarSyncRecord] = []
    for event in events where event.status != .canceled {
      guard let start = event.startDate, let end = event.endDate, let identifier = event.eventIdentifier else { throw CalendarSyncFailure.invalidData }
      // Recurrence occurrences share item identifiers; occurrenceDate keeps them distinct.
      let occurrence = event.occurrenceDate?.timeIntervalSince1970
      let key = identifier + (occurrence.map { "@" + String($0) } ?? "")
      let value = CalendarValue(title: event.title?.isEmpty == false ? event.title : "일정", start: start, end: end)
      guard value.valid else { throw CalendarSyncFailure.invalidData }
      if fetched[key] == nil { records.append(.init(key: key, value: value, marker: event.url?.absoluteString)); fetched[key] = event }
    }
    return records
  }
  func save(calendarID: String, key: String?, value: CalendarValue, marker: String) throws -> String {
    let calendar = try calendar(calendarID)
    let event: EKEvent
    if let key {
      guard let existing = fetched[key] else { throw CalendarSyncFailure.changed }
      event = existing
    } else { event = EKEvent(eventStore: store); event.calendar = calendar }
    event.title = value.title; event.startDate = Date(timeIntervalSince1970: value.start); event.endDate = Date(timeIntervalSince1970: value.end)
    event.url = URL(string: marker); event.timeZone = MoyeobaTime.seoulCalendar().timeZone
    try store.save(event, span: .thisEvent, commit: true)
    guard let identifier = event.eventIdentifier else { throw CalendarSyncFailure.changed }
    let savedKey = identifier + (event.occurrenceDate.map { "@" + String($0.timeIntervalSince1970) } ?? "")
    fetched[savedKey] = event
    return savedKey
  }
  func remove(key: String) throws {
    guard let event = fetched[key] else { throw CalendarSyncFailure.changed }
    _ = try calendar(event.calendar.calendarIdentifier)
    try store.remove(event, span: .thisEvent, commit: true)
  }
  func removeCalendar(id: String) throws { try store.removeCalendar(calendar(id), commit: true) }
}

@MainActor
@Observable
final class AppleCalendarSync {
  private let repository: DeviceScheduleRepository
  private let provider: any CalendarSyncProviding
  private let clock: AppClock
  private(set) var enabled: Bool
  private(set) var busy = false
  private(set) var message: String?
  private var active = true
  init(repository: DeviceScheduleRepository, clock: AppClock, provider: any CalendarSyncProviding = EventKitCalendarSyncProvider()) {
    self.repository = repository; self.clock = clock; self.provider = provider
    enabled = repository.calendarSync.enabled
  }
  func deactivate() { active = false }
  func enable(newCalendar: Bool = false) async {
    guard active, !busy else { return }
    busy = true; defer { busy = false }
    do {
      try await provider.requestAccess()
      guard active else { return }
      var state = repository.calendarSync
      if newCalendar || state.calendarID == nil {
        state = CalendarSyncDocument()
        state.calendarID = try provider.createCalendar(title: "모여바 · " + repository.accountID.uuidString.prefix(6))
      }
      state.enabled = true
      try repository.saveCalendarSync(state); enabled = true; message = nil
    } catch { message = Self.message(error) }
  }
  func disable() {
    guard !busy else { return }
    do { var state = repository.calendarSync; state.enabled = false; try repository.saveCalendarSync(state); enabled = false; message = nil }
    catch { message = Self.message(error) }
  }
  func synchronize(activities: [LiveEvent]?, accountID: UUID) async {
    guard active, enabled, !busy, accountID == repository.accountID, repository.canCoordinate else { return }
    busy = true; defer { busy = false }
    do {
      var state = repository.calendarSync
      guard let calendarID = state.calendarID else { throw CalendarSyncFailure.missingCalendar }
      let range = DateInterval(start: CalendarPage.adding(.year, value: -1, to: clock.now()), end: CalendarPage.adding(.year, value: 2, to: clock.now()))
      let snapshot = try await repository.snapshot()
      guard active else { return }
      let records = try provider.read(calendarID: calendarID, range: range, knownLinks: state.links)
      let plan = CalendarSyncPlanner.plan(account: accountID, schedules: snapshot.currentUserSchedules, records: records, links: state.links, range: range)
      let beforeRevision = repository.contentRevision
      try await repository.applyCalendarChanges(plan.local, expected: snapshot.currentUserSchedules)
      guard active, repository.contentRevision == beforeRevision + (plan.local.isEmpty ? 0 : 1) else { throw CalendarSyncFailure.changed }
      // A network await occurred above. Re-read before applying external writes;
      // don't overwrite edits made in Calendar while local publishing was in flight.
      let current = try provider.read(calendarID: calendarID, range: range, knownLinks: state.links)
      guard Set(current.map(RecordKey.init)) == Set(records.map(RecordKey.init)) else { throw CalendarSyncFailure.changed }
      var links = plan.links
      for key in plan.deletes { try provider.remove(key: key) }
      for write in plan.writes {
        let key = try provider.save(calendarID: calendarID, key: write.existingKey, value: write.value, marker: CalendarSyncPlanner.marker(account: accountID, schedule: write.scheduleID))
        links.removeAll { $0.scheduleID == write.scheduleID }
        links.append(.init(scheduleID: write.scheduleID, eventKey: key, baseline: write.value))
      }
      if let activities {
        let attending = activities.filter { $0.event.lifecycle == .active && $0.participants.contains { $0.id == accountID } && $0.event.start < range.end && $0.event.end > range.start }
        let prefix = "moyeoba://calendar/\(accountID.uuidString)/group/"
        var groupKeys: [String: String] = [:]
        for activity in attending {
          let marker = prefix + activity.id.uuidString
          let existing = current.first { $0.marker == marker }
          let value = CalendarValue(title: activity.event.title + " (모여바 활동)", start: activity.event.start, end: activity.event.end)
          let key = existing?.value == value ? existing!.key : try provider.save(calendarID: calendarID, key: existing?.key, value: value, marker: marker)
          groupKeys[activity.id.uuidString] = key
        }
        let markers = Set(attending.map { prefix + $0.id.uuidString })
        for record in current where record.marker?.hasPrefix(prefix) == true && !markers.contains(record.marker!) { try provider.remove(key: record.key) }
        state.groupEventKeys = groupKeys
      }
      state.links = links.sorted { $0.scheduleID.uuidString < $1.scheduleID.uuidString }
      try repository.saveCalendarSync(state)
      message = nil
    } catch { if active { message = Self.message(error) } }
  }
  func removeAccountCalendar() async throws {
    guard !busy else { throw CalendarSyncFailure.changed }
    // Revoked OS access must not prevent server account deletion. The user is
    // told to remove a remaining Calendar copy themselves in that case.
    if let id = repository.calendarSync.calendarID, EKEventStore.authorizationStatus(for: .event) == .fullAccess {
      do { try provider.removeCalendar(id: id) }
      catch CalendarSyncFailure.missingCalendar { /* already removed */ }
    }
    enabled = false; active = false
  }
  private static func message(_ error: any Error) -> String { (error as? CalendarSyncFailure)?.message ?? LiveError.message(for: error) }
  private struct RecordKey: Hashable {
    let key: String; let title: String; let start: Double; let end: Double; let marker: String?
    init(_ record: CalendarSyncRecord) { key = record.key; title = record.value.title; start = record.value.start; end = record.value.end; marker = record.marker }
  }
}

@MainActor
struct CalendarSyncSettings: View {
  @Bindable var sync: AppleCalendarSync
  let workspace: LiveWorkspace
  @State private var reconnect = false
  var body: some View {
    Section("Apple 캘린더") {
      Toggle("전용 캘린더 자동 반영", isOn: Binding(get: { sync.enabled }, set: { enabled in
        Task { if enabled { await sync.enable(); await workspace.synchronizeCalendar() } else { sync.disable() } }
      })).disabled(sync.busy)
      if sync.busy { ProgressView("캘린더 반영 중") }
      if let message = sync.message { Text(message).foregroundStyle(.red).font(.footnote) }
      if sync.enabled {
        Button("지금 동기화") { Task { await workspace.synchronizeCalendar() } }.disabled(sync.busy)
        if sync.message != nil { Button("새 전용 캘린더로 연결") { reconnect = true }.disabled(sync.busy) }
      }
      Text("개인 일정은 전용 캘린더와 양방향 반영하며 참여한 그룹 활동의 수정은 모여바에서 합니다. 지난 1년~앞으로 2년을 앱 실행·복귀 시 자동 반영합니다. 양쪽에서 동시에 수정했다면 모여바의 내용을 우선합니다. 끄면 기존 캘린더 일정은 남습니다.").font(.caption).foregroundStyle(.secondary)
    }
    .confirmationDialog("새 전용 캘린더로 연결할까요?", isPresented: $reconnect, titleVisibility: .visible) {
      Button("새로 연결") { Task { await sync.enable(newCalendar: true); await workspace.synchronizeCalendar() } }
    } message: { Text("기존 Apple 캘린더는 보존하고, 모여바 시간표로 새 캘린더를 만듭니다. 중복된 옛 캘린더는 확인 후 직접 정리해 주세요.") }
  }
}
