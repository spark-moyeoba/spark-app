import Foundation

struct MemberSummary: Identifiable, Hashable, Sendable {
  let id: UUID
  let displayName: String
}

struct PrivateAccountProfile: Hashable, Sendable {
  let member: MemberSummary
  let emailAddress: String?
}

enum AccountResult: Equatable, Sendable {
  case requiresDisplayName(UUID)
  case ready(PrivateAccountProfile)
}

struct LiveGroup: Identifiable, Hashable, Sendable {
  let group: Group
  let members: [MemberSummary]
  let revision: Int64
  var requiresApproval: Bool = false
  var id: UUID { group.id }
}

struct LiveEvent: Identifiable, Hashable, Sendable {
  let event: Event
  let creator: MemberSummary
  let participants: [MemberSummary]
  let revision: Int64
  var seriesID: UUID? = nil
  var id: UUID { event.id }
}

struct LiveSession: Identifiable, Hashable, Sendable {
  let session: SchedulingSession
  let revision: Int64
  var id: UUID { session.id }
}

enum LiveError: Error, Equatable, Sendable {
  case invalidResponse, accountMismatch, authenticationRequired, storage, connection
  case rejected(String)

  var message: String {
    switch self {
    case .authenticationRequired: "다시 로그인해 주세요."
    case .storage: "기기의 보호된 저장 공간을 사용할 수 없습니다. 잠금을 해제하고 다시 시도해 주세요."
    case .invalidResponse, .accountMismatch: "계정 정보를 확인하지 못했습니다. 다시 로그인해 주세요."
    case .connection: "서버에 연결하지 못했습니다. 인터넷 연결을 확인하고 다시 시도해 주세요."
    case .rejected(let code):
      switch code {
      case "invalid_credentials": "아이디와 비밀번호를 확인해 주세요."
      case "invalid_username": "아이디는 영문 소문자·숫자·밑줄 4~24자로 입력해 주세요."
      case "invalid_password": "비밀번호를 8자 이상, UTF-8 기준 72바이트 이하로 입력해 주세요."
      case "username_taken": "이미 사용 중인 아이디입니다. 다른 아이디를 입력하거나 로그인해 주세요."
      case "signup_rate_limited": "가입 요청이 많습니다. 잠시 후 다시 시도해 주세요."
      case "signup_unavailable": "가입을 완료하지 못했습니다. 잠시 후 다시 시도해 주세요."
      case "MV001": "이름을 1~80자로 입력해 주세요."
      case "MV003": "이름이 이미 저장되었습니다. 계정 정보를 다시 불러와 주세요."
      case "MV010": "이미 처리된 요청입니다. 목록을 새로고침해 주세요."
      case "MV011": "다른 멤버를 운영자로 지정한 뒤 변경하거나 나갈 수 있습니다."
      case "MV012", "22023": "입력한 날짜와 시간을 확인해 주세요."
      case "MV013": "이미 시작되거나 취소된 활동입니다. 목록을 새로고침해 주세요."
      case "MV014": "일정 또는 참여 정보가 바뀌었습니다. 새로 불러와 다시 계산해 주세요."
      case "MV015": "다른 기기에서 시간표를 작성 중입니다. 이 기기로 변경할 수 있습니다."
      case "MV016": "조율 기한이 지났습니다. 기한을 수정하거나 조율을 취소해 주세요."
      case "MV017": "조율 대상에 운영자를 한 명 이상 포함해 주세요."
      case "MV018": "이미 종료된 조율입니다. 목록을 새로고침해 주세요."
      case "MV019": "아직 시간표를 게시하지 않은 멤버가 있습니다. 빈 시간표도 게시할 수 있습니다."
      case "MV020": "내가 만든 진행 중 활동과 조율을 먼저 취소하거나 종료해 주세요."
      case "42501": "접근 권한이 없습니다. 그룹 목록을 새로고침해 주세요."
      case "23505": "진행 중인 재조율이 있습니다. 기존 조율을 열어 주세요."
      case "invalid_invitation": "초대 코드가 올바르지 않거나 만료되었습니다."
      case "rate_limited": "코드 입력을 여러 번 시도했습니다. 잠시 후 다시 시도해 주세요."
      case "deletion_unavailable": "계정 삭제 서비스를 준비 중입니다. 잠시 후 다시 시도해 주세요."
      case "apple_account_mismatch": "현재 모여바 계정과 같은 Apple 계정으로 확인해 주세요."
      case "apple_reauthentication_required", "apple_identity_required": "Apple 계정 확인을 다시 진행해 주세요."
      case "apple_revocation_failed": "Apple 연결 해제를 완료하지 못했습니다. Apple 계정을 다시 확인해 재시도해 주세요."
      case "deletion_retry_required": "서버 계정 삭제 완료를 확인하지 못했습니다. 다시 시도해 주세요."
      case "identity_required": "로그인 정보를 확인하지 못했습니다. 다시 로그인한 뒤 계정을 삭제해 주세요."
      default: "요청을 완료하지 못했습니다. 새로고침한 뒤 다시 시도해 주세요."
      }
    }
  }

  static func message(for error: any Error) -> String {
    (error as? LiveError ?? .connection).message
  }
}

// Dynamic JSON is confined to outbound API DTOs. Domain and persistence
// types do not inherit this representation.
enum APIValue: Encodable, Equatable, Sendable {
  case string(String), number(Double), integer(Int64), bool(Bool), null
  case array([APIValue]), object([String: APIValue])

  func encode(to encoder: any Encoder) throws {
    var container = encoder.singleValueContainer()
    switch self {
    case .string(let x): try container.encode(x)
    case .number(let x): try container.encode(x)
    case .integer(let x): try container.encode(x)
    case .bool(let x): try container.encode(x)
    case .null: try container.encodeNil()
    case .array(let x): try container.encode(x)
    case .object(let x): try container.encode(x)
    }
  }
  static func uuid(_ value: UUID) -> Self { .string(value.uuidString.lowercased()) }
  static func date(_ value: Date) -> Self { .number(value.timeIntervalSince1970) }
  static func text(_ value: String?) -> Self { value.map(Self.string) ?? .null }
}

@MainActor
protocol LiveAPI: AnyObject {
  func call(_ name: String, input: [String: APIValue]?, expectedAccountID: UUID?) async throws -> Data
}

extension LiveAPI {
  func request<T: Decodable & Sendable>(
    _ name: String, _ input: [String: APIValue]? = nil, expectedAccountID: UUID? = nil, as type: T.Type = T.self
  ) async throws -> T {
    let data = try await call(name, input: input, expectedAccountID: expectedAccountID)
    if let error = try? JSONDecoder().decode(APIErrorDTO.self, from: data), let code = error.error {
      throw LiveError.rejected(code)
    }
    do { return try JSONDecoder().decode(type, from: data) }
    catch { throw LiveError.invalidResponse }
  }
}

@MainActor
final class AccountScopedAPI: LiveAPI {
  private let base: any LiveAPI
  private let accountID: UUID
  private let isCurrent: () -> Bool
  private let authenticationFailed: () async -> Void
  init(base: any LiveAPI, accountID: UUID, isCurrent: @escaping () -> Bool = { true }, authenticationFailed: @escaping () async -> Void = {}) {
    self.base = base; self.accountID = accountID; self.isCurrent = isCurrent
    self.authenticationFailed = authenticationFailed
  }
  func call(_ name: String, input: [String: APIValue]?, expectedAccountID: UUID?) async throws -> Data {
    guard isCurrent(), expectedAccountID == nil || expectedAccountID == accountID else { throw LiveError.accountMismatch }
    let result: Data
    do { result = try await base.call(name, input: input, expectedAccountID: accountID) }
    catch {
      if isCurrent(), error as? LiveError == .authenticationRequired || error as? LiveError == .accountMismatch {
        await authenticationFailed()
      }
      throw error
    }
    guard isCurrent() else { throw LiveError.authenticationRequired }
    return result
  }
}

private struct APIErrorDTO: Decodable { let error: String? }
struct EmptyResponseDTO: Decodable, Sendable {}

struct MemberDTO: Decodable, Sendable {
  let account_id: UUID
  let display_name: String
  func domain() throws -> MemberSummary {
    let name = display_name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !name.isEmpty else { throw LiveError.invalidResponse }
    return MemberSummary(id: account_id, displayName: name)
  }
}

struct AccountResultDTO: Decodable, Sendable {
  struct Profile: Decodable, Sendable {
    let member: MemberDTO
    let email_address: String?
  }
  let contract_version: Double
  let state: String
  let account_id: UUID?
  let profile: Profile?

  func domain(expectedAccountID: UUID) throws -> AccountResult {
    guard contract_version == 1 else { throw LiveError.invalidResponse }
    switch state {
    case "requires_display_name":
      guard let account_id, profile == nil else { throw LiveError.invalidResponse }
      guard account_id == expectedAccountID else { throw LiveError.accountMismatch }
      return .requiresDisplayName(account_id)
    case "ready":
      guard let profile, account_id == nil else { throw LiveError.invalidResponse }
      let member = try profile.member.domain()
      guard member.id == expectedAccountID else { throw LiveError.accountMismatch }
      let email = profile.email_address?.trimmingCharacters(in: .whitespacesAndNewlines)
      guard email == nil || email?.isEmpty == false else { throw LiveError.invalidResponse }
      return .ready(PrivateAccountProfile(member: member, emailAddress: email))
    default: throw LiveError.invalidResponse
    }
  }
}

struct GroupDTO: Decodable, Sendable {
  struct Membership: Decodable, Sendable {
    let account_id: UUID
    let display_name: String
    let role: String
  }
  let id: UUID
  let name: String
  let revision: Int64
  let members: [Membership]
  let requires_approval: Bool?
  func domain(actor: UUID) throws -> LiveGroup {
    guard revision > 0, members.contains(where: { $0.account_id == actor }) else {
      throw LiveError.invalidResponse
    }
    let identities = try members.map {
      try MemberDTO(account_id: $0.account_id, display_name: $0.display_name).domain()
    }
    let memberships = try members.map { member in
      guard ["organizer", "member"].contains(member.role) else { throw LiveError.invalidResponse }
      return GroupMember(userID: member.account_id, role: member.role == "organizer" ? .organizer : .member)
    }
    return try LiveGroup(group: Group(id: id, name: name, members: memberships), members: identities, revision: revision, requiresApproval: requires_approval ?? false)
  }
}
struct GroupsDTO: Decodable, Sendable { let groups: [GroupDTO] }

struct EventDTO: Decodable, Sendable {
  let id: UUID
  let group_id: UUID
  let creator_id: UUID
  let title: String
  let location: String?
  let start: Double
  let end: Double
  let cancelled: Bool
  let revision: Int64
  let creator: MemberDTO
  let participants: [MemberDTO]
  let series_id: UUID?

  func domain(groupID: UUID) throws -> LiveEvent {
    guard group_id == groupID, creator.account_id == creator_id, revision > 0,
      start.isFinite, end.isFinite,
      MoyeobaTime.seoulCalendar().isDate(Date(timeIntervalSince1970: start), inSameDayAs: Date(timeIntervalSince1970: end))
    else { throw LiveError.invalidResponse }
    let identities = try participants.map { try $0.domain() }
    let event = try Event(id: id, groupID: group_id, creatorID: creator_id,
      lifecycle: cancelled ? .cancelled : .active, title: title, location: location,
      start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end), capacity: nil,
      participants: identities.map { EventParticipant(userID: $0.id, status: .attending) })
    return try LiveEvent(event: event, creator: creator.domain(), participants: identities, revision: revision, seriesID: series_id)
  }
}
struct GroupEventsDTO: Decodable, Sendable { let group: GroupDTO; let events: [EventDTO] }

struct BusyDTO: Codable, Equatable, Sendable {
  let start: Double
  let end: Double
  func domain() throws -> BusyInterval {
    try BusyInterval(start: Date(timeIntervalSince1970: start), end: Date(timeIntervalSince1970: end))
  }
  var payload: APIValue { .object(["start": .number(start), "end": .number(end)]) }
}
struct SelfAvailabilityDTO: Decodable, Sendable {
  struct Published: Decodable, Sendable {
    let installation_id: UUID
    let revision: Int64
    let intervals: [BusyDTO]
    let fingerprint: String
  }
  let availability: Published?
}
struct InvitationDTO: Decodable, Sendable {
  struct Invitation: Decodable, Sendable { let code: String; let expires_at: Double }
  let invitation: Invitation?
}

struct ScopeDTO: Codable, Sendable {
  struct Range: Codable, Sendable { let id: UUID; let start: Double; let end: Double }
  struct Day: Codable, Sendable { let day: Double; let ranges: [Range] }
  struct Override: Codable, Sendable { let cell_start: Double; let status: String }
  let search_start_day: Double
  let preset: String
  let latest_candidate_end: Double
  let range_overrides: [Day]
  let availability_overrides: [Override]

  func domain() throws -> EventSchedulingScope {
    guard let preset = EventSearchHorizonPreset(rawValue: preset) else { throw LiveError.invalidResponse }
    return try EventSchedulingScope(
      searchStartDay: Date(timeIntervalSince1970: search_start_day), preset: preset,
      latestCandidateEnd: Date(timeIntervalSince1970: latest_candidate_end),
      rangeOverrides: range_overrides.map { day in
        EventCandidateDayOverride(day: Date(timeIntervalSince1970: day.day), ranges: day.ranges.map {
          EventCandidateRangeDraft(id: $0.id, start: Date(timeIntervalSince1970: $0.start), end: Date(timeIntervalSince1970: $0.end))
        })
      }, availabilityOverrides: availability_overrides.map {
        guard let status = EventAvailabilityOverrideStatus(rawValue: $0.status) else { throw LiveError.invalidResponse }
        return EventAvailabilityOverride(cellStart: Date(timeIntervalSince1970: $0.cell_start), status: status)
      })
  }

  static func payload(_ scope: EventSchedulingScope) -> APIValue {
    .object([
      "search_start_day": .date(scope.searchStartDay), "preset": .string(scope.preset.rawValue),
      "latest_candidate_end": .date(scope.latestCandidateEnd),
      "range_overrides": .array(scope.rangeOverrides.map { day in .object([
        "day": .date(day.day), "ranges": .array(day.ranges.map {
          .object(["id": .uuid($0.id), "start": .date($0.start), "end": .date($0.end)])
        })]) }),
      "availability_overrides": .array(scope.availabilityOverrides.map {
        .object(["cell_start": .date($0.cellStart), "status": .string($0.status.rawValue)])
      })])
  }
}

struct SessionDTO: Decodable, Sendable {
  struct Input: Decodable, Sendable {
    let id: UUID; let group_id: UUID; let title: String; let reschedule_of: UUID?
    let duration_minutes: Int; let policy: String; let participant_ids: [UUID]
    let scope: ScopeDTO; let avoidance_presets: [String]; let time_ordering: String
  }
  let id: UUID; let group_id: UUID; let creator_id: UUID; let revision: Int64
  let status: String; let confirmed_event_id: UUID?; let input: Input

  func domain(groupID: UUID) throws -> LiveSession {
    guard group_id == groupID, input.group_id == groupID, input.id == id, revision > 0,
      let policy = AttendancePolicy(rawValue: input.policy),
      let ordering = EventTimeOrdering(rawValue: input.time_ordering)
    else { throw LiveError.invalidResponse }
    let state: SchedulingSessionStatus
    switch status {
    case "coordinating": state = .coordinating
    case "cancelled": state = .cancelled
    case "confirmed":
      guard let confirmed_event_id else { throw LiveError.invalidResponse }
      state = .confirmed(eventID: confirmed_event_id)
    default: throw LiveError.invalidResponse
    }
    let avoidance = try input.avoidance_presets.map {
      guard let item = EventAvoidancePreset(rawValue: $0) else { throw LiveError.invalidResponse }
      return item
    }
    let session = try SchedulingSession(id: id, groupID: group_id, creatorID: creator_id,
      title: input.title, status: state, rescheduleOf: input.reschedule_of, durationMinutes: input.duration_minutes,
      attendancePolicy: policy, targetParticipantIDs: input.participant_ids, schedulingScope: input.scope.domain(),
      avoidancePresets: Set(avoidance), timeOrdering: ordering, capacity: nil)
    return LiveSession(session: session, revision: revision)
  }
}
struct SessionsDTO: Decodable, Sendable { let sessions: [SessionDTO] }
struct SchedulingAvailabilityDTO: Decodable, Sendable {
  struct Participant: Decodable, Sendable {
    let account_id: UUID; let published: Bool; let intervals: [BusyDTO]
  }
  let session: SessionDTO; let token: String; let participants: [Participant]
}

struct EventSeriesDTO: Decodable, Sendable { let events: [EventDTO] }
struct JoinResultDTO: Decodable, Sendable { let state: String? }
struct JoinRequestsDTO: Decodable, Sendable {
  struct Request: Decodable, Sendable, Identifiable {
    let group_id: UUID; let group_name: String; let status: String
    var id: UUID { group_id }
  }
  let requests: [Request]
}
struct GroupJoinRequestsDTO: Decodable, Sendable { let requests: [MemberDTO] }
