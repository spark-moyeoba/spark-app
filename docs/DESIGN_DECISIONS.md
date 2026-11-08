# Spark / Moyeoba 설계 결정

이 문서는 제품·architecture 결정과 변경 이유를 기록합니다. 현재 사용자 지시와 최신 supersede가 과거 결정에 우선합니다. 실행 상태는 [P1 계획](P1_IMPLEMENTATION_PLAN.md), 단독 개발 방식은 [WORKFLOW](WORKFLOW.md)가 소유합니다.

- 작업과 coding agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- P0.1 통합 PR과 작업 체크리스트: [P0_1_IMPLEMENTATION_PLAN.md](P0_1_IMPLEMENTATION_PLAN.md)
- P0.2 통합 PR과 완료 기준: [P0_2_IMPLEMENTATION_PLAN.md](P0_2_IMPLEMENTATION_PLAN.md)
- P0.3 제품 모델 정렬과 완료 기준: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md)
- P0.4 UI/UX Polish 범위와 완료 기준: [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)
- 빠른 참여 규범: [../CONTRIBUTING.md](../CONTRIBUTING.md)

## 2026-11-08 — 참여 우선과 단독 개발

종합 점검을 반영해 실행 계획을 수정하고 불필요한 자료를 정리하라는 사용자 지시로 다음을 결정했습니다. 사용자가 전부 개발하므로 과거 세 core member 합의·담당자 인계·필수 Issue/PR·묶음별 merge 대기는 현재 요구가 아닙니다. 아래는 계획·계약 변경이며 해당 production 기능이 구현됐다는 기록은 아닙니다.

| 이전 결정 | 현재 결정 |
|---|---|
| A1→A2→A3→B→C→D1→D2a와 E 분리 | 최소 계정→그룹 생성/코드 가입→활동 생성/join/leave를 먼저 완결. 시간표·추천은 뒤에 구현 |
| A1의 entitlement·launch promotion·StoreKit lineage 기반 | 실제 유료 혜택을 구현할 때 도입. 계정 API와 migration에서 제외 |
| server runtime에도 전체 legacy root 합성 선행 | 실제 feature에 필요한 일관된 read model을 연결. 가짜 demo profile·빈 placeholder root는 만들지 않음 |
| 모든 과거 Event/session 참여자도 현재 member여야 함 | server의 과거 identity와 현재 membership 권한을 분리. P1-2부터 최소 나가기 제공, 이후 단계에서 진행 중 자원 정리와 연결 |
| API lowercase UUID·timestamp 고정 표기·응답 exact key set | 필수 타입/state/계정 의미는 검증; UUID 대소문자·안전한 additive 응답은 허용. request actor/role 위조·privacy 노출은 계속 차단 |
| Schedule만 앱 내부 busy 원천 | active·attending Event도 파생 busy에 포함. waitlisted/cancelled와 재조율 대상 자신은 제외 |
| local transaction의 실패 무변경을 publish 전체에도 적용하는 표현 | local 검증/write 실패는 무변경; local commit 후 publish 실패는 보존·sync pending·self-read/retry |
| 선행 merge 후 다음 작업 착수, 필요한 abstraction도 중단 후 보고 | 실제 의존성만 지킴. 승인 범위 안의 국소 추출·후속 작업은 계속 진행 |

Legacy V2 codec/golden과 기존 local root의 동작은 회귀 보존합니다. 새로운 membership lifecycle은 server model에서 구현하며 기존 frozen V2를 조용히 바꾸지 않습니다. 미배포 demo default discard는 V3 시간표를 도입할 P1-4가 소유하고, 그 전의 실제 계정 경로는 V2를 읽지 않습니다.

유지: native SIWA·Supabase, protected storage, 서버 actor/권한 검증, private/member 분리, account/generation fencing, atomic mutation, Seoul 날짜·주입 clock, strict concurrency와 실제 검증 기록. 과거 S1–S4 proof는 재사용하되 production 완료로 승계하지 않습니다.

배포 범위는 현재 local/Ad Hoc 실험을 유지합니다. 외부 배포 시 계정 삭제·보존 정책과 당시 요건을 별도로 확인합니다. 첫 두 계정 참여가 동작하면 실제 과업 관찰을 수행하며, 이전 external validation 생략을 성공으로 바꾸지 않습니다.

상세 범위·순서·완료 조건은 [P1 실행 계획](P1_IMPLEMENTATION_PLAN.md) 한 곳에서 관리합니다. 아래의 P0와 Gate 0 문구는 이 절이 대체한 항목에 한해 과거 기록입니다.

## 1. 이름과 제품 관계

### 결정

- **Spark:** 프로젝트 및 팀 이름
- **Moyeoba:** iOS 앱 제품명
- App target: `Moyeoba`
- Unit test target: `MoyeobaTests`
- UI test target: `MoyeobaUITests`
- Shared scheme: `Moyeoba`

### 이유

팀 이름과 사용자에게 노출되는 제품 이름을 분리해 Xcode, GitHub와 제품 문서의 용어를 일관되게 유지합니다.

## 2. Milestone 범위

### P0.1 — 제품 가설을 검증하는 InMemory prototype

P0.1은 이미 로그인된 verified mock 사용자로 시작합니다. Onboarding과 실제 학교 이메일 인증은 포함하지 않습니다.

네 tab의 범위는 다음과 같습니다.

- **홈:** 날짜 selector, Event card와 상세 진입
- **일정:** 자신의 시간표 직접 등록·수정·삭제
- **모임:** 예정 Event 목록과 생성 진입
- **내 정보:** 최소 verified mock profile

핵심 기능은 다음과 같습니다.

- 참가자·Group, 날짜별 candidate range와 duration을 이용한 Event 생성
- 가능한 시간 전체 계산, preference reranking, Top 3와 전체 시간 보기
- Creator가 최종 시간을 선택한 뒤 완성 Event를 한 번 생성
- Attendance 변경과 정원 표시
- 기본 waitlist 신청·취소
- Pending 대상 reminder 선택, deterministic preview와 transient mock 성공

`minimumParticipants`는 form 표시와 입력 validation에만 사용합니다. 정원 미달 감지, 자동 취소와 추가 모집 trigger는 구현하지 않습니다.

Attendance status는 다음 다섯 개만 사용합니다.

- `pending`
- `attending`
- `declined`
- `maybe`
- `waitlisted`

Substitute 요청과 대타 기능은 P1입니다.

### P0.2 — 지속 가능한 로컬 제품

> P0.2는 새로운 사용자군이나 제품 가설을 추가하지 않고, P0.1의 모임 운영 흐름을 지속 가능한 로컬 제품 수준으로 확장하는 단계다.

기본 범위는 다음과 같습니다.

- App-owned single `schemaVersion: 1` JSON snapshot local persistence
- Seed/reset
- Atomic full-snapshot commit과 typed recovery
- 당일의 미래 slot을 포함하는 추천 우선 scheduling, 전체 availability와 명시적인 검색 종료 상한
- Organizer의 Event 수정·취소와 capacity 관리 확장
- 운영자 승인, 순차 초대, 응답 만료와 자동 승급을 포함한 waitlist 확장
- 현재 사용자의 Apple Calendar busy 반영, one-way Calendar export/share와 품질 확장

P0.2의 scheduling과 외부 integration은 다음 경계를 지킵니다.

- `candidateRanges`는 날짜별 hard search boundary이고 `latestCandidateEnd`는 모든 range에 적용하는 draft/request-level 종료 상한입니다.
- Deadline preset은 Seoul 기준 오늘을 day 1로 포함합니다. 계산마다 현재 시각을 다음 30분 경계로 올려 오늘 range에서 과거 slot을 제거하고, 오늘이 비어도 horizon을 자동 연장하지 않습니다.
- 이른·늦은 시간은 feasible candidate를 제거하지 않는 Seoul local-time ranking preference입니다.
- `requiredParticipantIDs`는 생성 전 draft에서 확정되고 P0.2의 수정·시간 재조정·취소·waitlist operation으로 바뀌지 않는 Event의 immutable durable state입니다.
- Event 취소는 active waitlist/offer를 모두 제거하고 `.waitlisted`만 `.pending`으로 정규화하는 atomic lifecycle transition입니다. 취소 중에는 다음 offer를 만들지 않습니다.
- Production persistence는 Schedule/Event/waitlist를 담은 JSON root 하나만 사용하며 repository별 file이나 별도 durable index를 두지 않습니다.
- P0.1의 immutable `DemoCatalog`는 P0.2 production에서는 최초 V1 snapshot을 만드는 seed 재료일 뿐이며, 첫 commit 뒤에는 snapshot의 local catalog records가 authoritative합니다.
- Apple Calendar 입력은 현재 사용자 busy interval source이고 출력은 확정 Event의 사용자 주도 one-way copy입니다.
- Calendar 원문 metadata, scheduling draft, recommendation과 현재 사용자 availability 예외는 Event schema에 저장하지 않습니다.
- OCR/masking UI는 P1이지만 개인 일정 원문은 현재 사용자에게만 보이고 scheduling·공유에는 busy interval만 사용한다는 privacy 의미는 P0.2에서 고정합니다.

P0.2의 첫 wire schema는 V1로 고정합니다. 실제 V2가 필요한 persisted schema 변경 시점에만 explicit migration을 구현하며 시작과 동시에 사용되지 않는 migration 계층을 만들지 않습니다.

구체적인 A~G 순서, 포함·제외와 verification은 [P0.2 구현 계획](P0_2_IMPLEMENTATION_PLAN.md)이 소유합니다.

### P0.3 — 그룹 활동 참여와 일정 조율의 분리

> P0.3은 P0.1/P0.2에서 일정 추천을 사실상 유일한 모임 생성 flow로 다루던 제품 모델을 대체합니다.

모여봐의 제품 정의는 “그룹 활동의 참여자를 관리하고, 필요할 때 구성원의 시간표를 비교해 최적의 모임 시간을 찾아주는 앱”입니다. 그룹을 중심으로 다음 두 flow를 분리합니다.

- 시간이 정해진 `활동 만들기`: SchedulingEngine 없이 활동을 확정하고 그룹 구성원이 `참여하기`/`참여 취소`로 명단을 관리합니다.
- 시간이 미정인 `일정 만들기`: `AttendancePolicy`에 따라 추천을 계산하고 durable `SchedulingSession`으로 재개한 뒤 활동으로 확정합니다.

P0.3은 A의 그룹 역할·V2 도입, B의 policy 전환, C의 활동과 열린 participation, D의 재개 가능한 일정 조율, E의 회귀·문서·wire 계약 고정으로 완결합니다. 홈 3-섹션 재편과 화면 수 축소는 후속 P0.4 UI/UX Polish가 소유합니다.

### P0.3 A — 그룹 역할과 V2 schema

P0.3 A는 P0.2의 평평한 `Group.memberIDs`와 V1 wire schema 결정을 다음과 같이 대체합니다.

- `Group`은 `GroupMember(userID:role:)` 목록을 소유하고, role은 `organizer`와 `member`만 허용합니다. `memberIDs`는 기존 일정·활동 흐름을 위한 파생값입니다.
- 그룹에는 운영진이 한 명 이상 있어야 하며 같은 사용자의 멤버십을 중복할 수 없습니다.
- P0.3에서 role은 일정 추천 policy 계산에만 사용합니다. 활동 조작 권한은 계속 creator 기준이며 organizer 권한으로 확장하지 않습니다.
- persisted root는 `schemaVersion: 2`와 role을 포함한 그룹 멤버십을 사용합니다. 배포된 V1 사용자가 없으므로 V1→V2 migration은 만들지 않습니다.
- 0보다 작은 값, 0, 비정수 version header는 corruption이고, 유효하지만 2가 아닌 과거·미래 버전은 버전 번호를 보존한 `unsupportedVersion` recovery로 분류합니다. 명시적 reset만 V2 seed를 씁니다.

V2는 P0.3의 배포 전 진화 schema입니다. P0.3의 후속 묶음이 durable model을 확장할 때 version을 반복해서 올리지 않으며 최종 wire 계약은 P0.3 release gate에서 고정합니다.

### P0.3 B — 일정 추천 정책

P0.3 B는 P0.1의 validation-only `minimumParticipants`와 P0.2의 durable `requiredParticipantIDs` 결정을 다음과 같이 대체합니다.

- 일정 조율은 사람마다 중요도를 지정하지 않고 `AttendancePolicy` 하나를 선택합니다. 사용자 표현은 `전원 가능한 시간`, `운영진 전원 가능한 시간`, `가장 많이 참여할 수 있는 시간`입니다.
- `everyone`은 선택한 조율 대상 전원, `allOrganizers`는 선택한 대상과 그룹 운영진의 교집합, `maximizeAttendance`는 빈 집합으로 app adapter에서 SchedulingEngine의 required set을 계산합니다.
- `allOrganizers`를 선택했지만 조율 대상에 운영진이 없으면 후보 없음이 아니라 typed 입력 오류입니다.
- policy는 조율 입력입니다. 확정된 `Event`와 `EventCreationInput`에는 policy나 파생 required set을 저장하지 않습니다. D부터 진행 중 조율을 재개하기 위해 `SchedulingSession`에만 policy를 저장하며, 기존 Event의 시간을 다시 정할 때는 새 세션에서 policy를 다시 선택합니다.
- 조율 대상은 포함/제외만 선택합니다. `minimumParticipants`와 사람별 required 지정, 관련 domain/repository invariant와 사용자 문구는 제거합니다.
- SchedulingEngine의 required-set API와 내부 오류 vocabulary는 P0.3에서 바꾸지 않습니다. app adapter와 표시 계층이 policy 의미로 컴파일·번역합니다.

### P0.3 C — 활동 생성과 participation 모델

P0.3 C는 P0.1/P0.2의 닫힌 초대-응답 attendance 모델과 이 문서 §9–10의 기존 Event 생성·attendance 결정을 다음과 같이 대체합니다.

- 시간과 장소가 이미 정해진 `활동 만들기`는 SchedulingEngine을 거치지 않고 제목·그룹·시작·종료·선택 장소로 완성 Event를 한 번 생성합니다. 시간 미정 `일정 만들기`만 기존 추천 flow를 사용합니다.
- `Event.participants`는 초대 대상 전체가 아니라 실제 participation record의 집합입니다. 생성 직후에는 creator의 `.attending` record 하나만 존재합니다.
- `AttendanceStatus`에는 `.attending`과 `.waitlisted`만 존재합니다. `pending`, `maybe`, `declined`는 domain과 V2 wire mapping에서 제거합니다.
- 그룹 구성원의 미참여와 참여 취소는 별도 status가 아니라 participant record의 부재로 표현합니다. `join`은 `.attending` record를 추가하고 `leave`는 record를 제거합니다.
- `join`/`leave`와 waitlist 명령은 acting user의 Event 그룹 membership을 검증하며, 그룹 밖 사용자는 typed error로 거부합니다.
- `capacity`는 선택값이며 `nil`은 무제한입니다. 제한 정원 활동에서만 waitlist와 offer가 존재할 수 있습니다. 정원 제한을 제거하면 기존 waitlist record는 `.attending`으로 승격하고 queue/offer를 비웁니다.
- 정원이 찬 활동의 `join`은 상태를 바꾸지 않고 typed `capacityFull` 결과를 반환합니다. 이후 대기 신청은 미참여 그룹 구성원의 `.waitlisted` record와 `WaitlistEntry`를 하나의 root transaction으로 추가합니다.
- 시간 변경의 조율 대상은 현재 `.attending` 참여자뿐입니다. `creatorID`는 활동 소유권과 관리 권한만 나타내며, 참여를 취소한 소유자를 조율 대상이나 participation에 암묵적으로 다시 추가하지 않습니다. 시간 변경은 기존 `.attending` 참여자를 유지하고 waitlist/offer만 비웁니다. `pending` 재투표와 미응답 reminder 흐름은 제거합니다.
- `Event.location`은 선택 문자열이며 공백값은 `nil`로 정규화하고 생성 후 수정할 수 있습니다.
- 향후 RSVP나 초대 응답 상태가 필요해지면 participation status에 다시 결합하지 않고 별도 domain 개념으로 검토합니다.

P0.3은 아직 배포 전이므로 이 변경은 `schemaVersion: 2`를 유지한 채 DTO와 golden fixture를 함께 갱신합니다. V2에 남아 있는 `pending`/`maybe`/`declined` 값은 migration하지 않고 malformed record로 거부합니다.

### P0.3 D — 재개 가능한 일정 조율

P0.3 D는 추천 화면을 transient draft로만 유지하던 결정을 다음과 같이 대체합니다.

- 시간 미정 일정은 `SchedulingSession`으로 저장합니다. durable state는 identity/소유, 생성 또는 재조율 대상, duration, `AttendancePolicy`, 조율 대상 집합, absolute scheduling scope, 날짜·가능 시간 override, 회피 preset, 시간 정렬, capacity처럼 같은 scheduling problem을 재구성하는 사용자 입력 전체입니다.
- `evaluationNow`, `notBefore`, materialized candidate range, timeline evaluation, 추천 결과와 선택 candidate는 계산 파생 값이므로 저장하지 않습니다. 앱 재실행 후 현재 clock과 저장 입력으로 다시 계산합니다.
- `searchStartDay`와 `latestCandidateEnd`는 재개 시 그대로 유지합니다. 현재 Seoul 날짜·시각을 effective lower bound로 사용해 과거 범위만 제외하며 deadline을 자동 연장하지 않습니다. deadline이 지난 세션은 typed `deadlineExpired`로 표시합니다. 사용자가 명시적으로 `refreshingForToday`를 선택할 때만 정해진 preset deadline을 다시 계산하며, `custom`은 사용자가 새 deadline을 직접 지정합니다.
- 세션 status는 `coordinating`, `confirmed(eventID:)`, `cancelled`입니다. 그룹 화면에는 `coordinating`만 `[일정 조율 중]`으로 표시하고 confirmed/cancelled 기록은 durable root에 남기되 목록에서 숨깁니다.
- 신규 일정 세션은 각각 별도 일정 의도를 나타내므로 전역 중복을 금지하지 않습니다. 반면 같은 Event에는 `coordinating` 재조율 세션을 하나만 허용하며, Event 상세의 재조율 진입은 기존 세션이 있으면 새로 만들지 않고 그 입력을 재개합니다.
- 신규 일정 확정은 creator 한 명의 `.attending` participation으로 Event를 생성하고 세션을 confirmed로 바꿉니다. `rescheduleOf` 세션 확정은 기존 Event repository의 재조율 규칙을 적용하고 같은 Event ID로 세션을 confirmed로 바꿉니다. 두 경로 모두 하나의 `LocalAppStore.transaction`과 한 번의 full-root replace로 commit하며 실패 시 Event, session, revision과 UUID generator를 모두 보존합니다.
- Event를 취소하면 해당 Event의 `coordinating` 재조율 세션도 같은 root transaction에서 `cancelled`로 종결합니다. clock 진행으로 대상 Event가 이미 시작된 세션은 자동 mutation하지 않고 재개 불가 상태로 표시하며, 소유자가 세션을 명시적으로 취소할 수 있습니다. Repository confirm도 이 상태를 typed error로 거부합니다.
- 세션 creator는 소유자이며 생성·수정·취소·확정 권한을 가집니다. 재조율 세션의 creator/group은 대상 Event와 일치해야 하지만, 저장된 조율 대상은 C의 소유권/participation 분리 결정을 따라 creator를 암묵적으로 다시 추가하지 않습니다.
- V2 schema version은 올리지 않고 top-level `sessions` record와 명시적 DTO mapping을 추가합니다. Domain type은 `Codable`로 만들지 않으며, session nested date/UUID/enum도 기존 canonical scalar 규칙을 적용합니다.
- 모임 탭의 그룹 진입점에서 그룹별 활동, 진행 중 조율 세션, 구성원 role을 확인합니다. 진행 중 세션은 같은 flow로 재개하고, 확정 후 세션 목록에서 사라진 Event가 활동 목록에 나타납니다. 활동 이력은 숨기지 않되 활성 예정 활동을 과거·취소 활동보다 먼저 표시합니다. 세션 만료와 재개 가능 여부는 View가 아니라 주입 clock을 사용하는 feature model이 계산합니다.

### P0.3 E — release gate와 V2 고정

P0.3 E는 A~D의 통합 회귀와 문서 정합을 확인하고 배포 전 진화 상태였던 V2 wire 계약을 다음과 같이 고정합니다.

- V2 golden은 role 있는 그룹 멤버십, Schedule·busy interval, `location`·선택 `capacity`·`attending/waitlisted`·waitlist lifecycle을 포함한 Event, 재개 입력 전체를 가진 SchedulingSession의 canonical shape를 함께 고정합니다.
- V2 encode는 동일 snapshot에 대해 byte-for-byte deterministic하고, UUID·date scalar와 collection order는 기존 canonical 규칙을 유지합니다. Calendar 원문, materialization, 추천 결과와 선택 candidate 같은 파생·외부 metadata는 저장하지 않습니다.
- 이 gate 이후 durable shape 변경은 `schemaVersion: 2` 정의를 덮어쓰지 않습니다. V3 DTO와 지원 범위에 맞는 명시적 migration 또는 typed unsupported 경로를 설계합니다.
- P0.3 완료 판정은 package·app unit·UI 전체 회귀, 최신 main의 수동 `workflow_dispatch`, 두 제품 flow의 happy path/경계와 접근성·appearance 확인, README·CONTRIBUTING·제품 방향 문서 일치를 실제 실행 기록으로 남긴 뒤 이루어집니다.

### P0.4 — UI/UX Polish와 사용자 검증

P0.4는 새 domain 기능을 추가하지 않고 P0.3의 두 제품 flow를 행동 중심 화면 구조로 재구성합니다. A의 화면 책임 분리, B의 홈 3-섹션 재편, C의 활동·일정 흐름 정리, D의 UI·접근성 최종 audit, E의 실제 사용자 검증 순서로 진행하며 durable V2 shape와 repository·SchedulingEngine 계약은 변경하지 않습니다. 구체 범위와 완료 판정은 [P0.4 구현 계획](P0_4_IMPLEMENTATION_PLAN.md)이 소유합니다.

#### P0.4 B — 홈과 navigation 구조

> 아래는 P0.4 당시 결정이다. 화면 구조와 명칭은 [2026-09-24 디자인 의도 정정](#디자인-의도-정정--2026-09-24)이 대체한다. 당시 구현·검증 이력은 보존한다.

세 core member가 B 착수 전에 다음을 합의했습니다.

- 최종 tab은 `홈 / 시간표 / 내 정보` 세 개이며 기존 `모임` tab은 홈과의 중복을 해소하기 위해 제거합니다. 개인 Schedule CRUD 화면의 사용자 명칭도 `시간표`로 통일합니다.
- 기존 홈의 주간 날짜 selector는 제거합니다. 홈은 날짜 탐색 화면이 아니라 `내 그룹 / 예정된 활동 / 일정 조율 중` 세 섹션의 action center입니다.
- `활동 만들기`와 `일정 만들기` CTA는 그룹 상세에만 둡니다. 사용자가 먼저 대상 그룹을 선택하게 해 group context를 명확히 하고 홈과 그룹 상세의 중복 진입을 만들지 않습니다.
- 소속 그룹이 0개이면 빈 섹션을 반복하지 않고 그룹이 필요함을 설명하는 안내 화면을 표시합니다. P0.4에는 그룹 생성·가입 기능을 추가하지 않으므로 동작하지 않는 CTA를 만들지 않습니다.
- 홈의 `일정 조율 중`은 모든 그룹의 진행 중 세션을 group 이름과 함께 요약하고 직접 재개할 수 있습니다. 그룹 상세는 해당 그룹의 전체 진행 중 세션과 취소 관리를 계속 소유하며, 두 표면은 같은 durable session을 표시합니다.

#### P0.4 C — 활동·일정 화면 흐름

C는 repository·domain·V2 shape를 바꾸지 않고 사용자가 이미 선택한 그룹 context와 상태별 다음 행동을 화면에서 직접 드러냅니다. `모임`은 그룹과 혼동되는 사용자 문구이므로 Event를 가리키는 화면 문구는 `활동`으로 통일합니다.

활동 상세의 상태별 목표는 다음과 같습니다.

| 현재 route/state | 목표 route/state | 상태별 primary action | 유지/제거 근거 | 대응 test |
|---|---|---|---|---|
| active, 그룹 외 사용자 | 활동 상세 안내 | 없음 | 그룹 가입 기능은 P1이며 동작하지 않는 CTA를 만들지 않음 | outsider unit/UI 상태 확인 |
| active, 미참여, 자리 있음 | 활동 상세 | `참여하기` | 직접 참여가 핵심 flow | direct activity·standard UI |
| active, 미참여, 정원 마감 | 활동 상세 | `대기 신청` | 실패하는 `참여하기`를 먼저 누르는 중간 상태를 제거 | capacity-full UI |
| waitlist requested/approved | 활동 상세 | `대기 취소` | 저장된 대기 의미와 순서를 유지 | waitlist unit/UI |
| waitlist offered | 활동 상세 | `참석하기` (`제안 거절`은 secondary) | 기한 있는 좌석 수락을 우선 | offer accept/decline/expiry UI |
| attending | 활동 상세 | `참여 취소` | 참여 record 부재가 취소라는 기존 계약 유지 | participation round-trip UI |
| organizer, active future | 활동 상세 + overflow 관리 | 위 참여 상태의 action; 관리 menu 안에서 `정보 수정/시간 변경/활동 취소` | 참여 action과 Event 관리 action의 시각적 경쟁 제거; 기존 edit/reschedule sheet는 유지 | organizer edit/reschedule/cancel UI |
| organizer waitlist 관리 | 활동 상세의 대기 명단 | requested는 `승인`, `거절`은 secondary; approved/offered는 `거절` | participant별 운영 상태를 같은 상세에서 처리 | organizer waitlist UI |
| ended/cancelled | 읽기 전용 활동 상세 | 없음 | 도달 가능한 이력이므로 route는 유지하되 mutation 차단 | cancelled unit/UI |

일정 조율의 상태별 목표는 다음과 같습니다.

| 현재 route/state | 목표 route/state | 상태별 primary action | 유지/제거 근거 | 대응 test |
|---|---|---|---|---|
| 그룹 상세 → 새 일정 form의 group picker | 그룹 상세 → 선택 그룹이 고정된 form | `가능한 시간 찾기` | B에서 생성 진입을 그룹 상세로 단일화했으므로 다시 그룹을 고르는 중복 제거 | scheduling happy path UI |
| 기본 조건 | 같은 form | `가능한 시간 찾기` | 제목·참가자·추천 기준·길이·기한은 추천에 필요한 최소 입력 | form/unit/UI |
| advanced 조건 | form의 `세부 조건` 보조 화면 | form 복귀 후 `가능한 시간 찾기` | 정원·선호·Calendar는 선택 입력이며 기본 flow를 막지 않음 | advanced·Calendar UI |
| availability editor | form의 `내 가능 시간 수정` 보조 화면 | cell 상태 순환 후 form 복귀 | When2meet-style grid는 자동 시간표를 보조하는 위치로 유지 | availability timeline UI |
| Calendar 권한 없음 | 세부 조건의 상태 안내 | 수동 일정으로 기본 flow 계속 | 권한은 선택 사항이며 설정 열기는 secondary | Calendar authorization unit |
| Calendar fetch 실패 전용 화면 | recovery 화면 | `수동 일정만으로 계속` (`다시 시도`는 secondary) | 결과가 없는 상태에서 명시적 fallback 선택 필요 | Calendar fallback UI |
| 추천 → `전체 가능 시간` 별도 화면 | 추천 화면의 펼칠 수 있는 `다른 시간` 영역 | 선택 후 `이 시간으로 일정 확정` | 후보 비교 때문에 화면을 하나 더 여는 중복 route 제거; 선택·fact assertion 유지 | scheduling happy path UI |
| no-candidate → 전체 후보 별도 화면 | no-candidate 화면의 inline 비교 영역 | `조건 수정` | 선택 불가 평가를 설명 자료로 유지하고 draft/session 보존 | no-candidate UI/unit |
| reschedule | 활동 상세 관리 menu → 같은 form/recommendation | `현재 일정 유지` 또는 `이 시간으로 변경` | 기존 Event ID·참여자·absolute deadline 계약 유지 | reschedule UI/unit |
| resume, 유효 deadline | 홈/그룹 상세 → 같은 form | `가능한 시간 찾기` | durable 입력만 복원하고 추천 결과는 재계산 | resume unit/UI |
| resume, deadline 만료 | 같은 form의 기한 수정 상태 | 새 기한 설정 후 `가능한 시간 찾기` | 재개가 deadline을 자동 연장하지 않는 계약 유지 | expired deadline unit |
| reschedule target unavailable | 홈에서는 비활성 안내, 그룹 상세에서는 세션 취소 | `세션 취소` | Event가 끝난 뒤 재조율 route는 도달 불가이며 typed guard 유지 | target unavailable unit/UI |

제거하는 route는 `EventCreationAllCandidatesView`와 생성 form의 group picker입니다. 전자는 같은 후보·선택 상태를 추천/no-candidate 화면에 inline으로 옮기고, 후자는 그룹 상세라는 동등하고 더 명확한 유일 진입 context로 대체합니다. 활동 상세의 edit/reschedule sheet와 Calendar recovery, advanced, availability 보조 화면은 각각 고유 상태·입력을 소유하므로 유지합니다.

#### P0.4 E — external 사용자 검증 생략과 P1 handoff

2026-08-25 사용자 결정으로 P0.4 E의 최소 3명 external participant validation을 실행하지 않고 P1 Gate 0로 이동합니다. Internal pre-validation observation과 UI-only 수정은 외부 과업 성공률·행동 관찰·참가자 발화의 대체 근거가 아니며, E의 원래 acceptance를 통과한 것으로 기록하지 않습니다.

- 일정별 availability 조작 비용, 가상 주간 시간표 재입력 부담, 정기 활동·지도·알림·Android/Web 요구의 반복성은 **미검증** 상태로 P1 backlog에 전달합니다.
- Schedule 재입력 부담을 실제로 입증하지 않았으므로 legacy V2 demo snapshot은 P1 실제 계정에 자동·수동 승계하지 않고 기본 폐기합니다. Explicit Schedule-only import는 P1 범위에 넣지 않으며 이후 실사용 근거가 생기면 새 schema·consent 결정으로 재검토합니다.
- P1 Gate 0 착수는 위 제품 위험을 수용한 continuation입니다. P0.4 code의 outage 원격 gate는 2026-09-03 actual main `fa36a8a`의 full 통과로 별도 완료했지만, 이는 external E의 성공 근거가 아닙니다.

### 디자인 의도 정정 — 2026-09-24

사용자의 두 화면 스케치와 후속 답변으로 화면 구조·입력 의도를 정정한다. 사용자는 브랜치에서 문서와 앱 구현을 함께 수정하도록 요청했고, 정기 입력 범위는 **기간 지정 반복 등록·회차별 수정**으로 확인했다. 이 기록을 별도 세 core member 회의나 외부 사용자 검증이 있었던 것으로 해석하지 않는다. 실행 범위는 [디자인 반영 계획](DESIGN_ALIGNMENT_IMPLEMENTATION_PLAN.md)이 소유한다.

| 항목 | 적용할 결정 |
|---|---|
| 탭 | `홈 / 그룹 / 시간표 / 설정` 4개. P0.4 B의 3탭·그룹 탭 제거 결정을 대체한다. |
| 홈 | 상단에는 Seoul 오늘부터 7일만 보이는 캘린더와 다가오는 활동을 표시한다. 자정·앱 복귀 때 오늘과 선택 범위를 갱신하고 월·연도 경계에서는 양쪽 날짜를 제목에 표시한다. 날짜 선택 이후의 예정 활동을 표시한다. 기존 조율 직접 재개는 접힌 보조 영역으로 유지한다. |
| 그룹 | 독립 탭 상단에서 현재 그룹을 선택하고 해당 그룹의 활동·일정 조율·구성원을 확인한다. 생성은 선택한 그룹 context에서 시작한다. |
| 카드·상세 | 카드의 O/X는 참여 상태를 뜻하며 즉시 참여/취소 버튼을 요구하지 않는다. 상태는 텍스트 등으로 표현하고, 구체적인 테두리·색상은 핸드오프에서 결정한다. 상세는 참가자 명단을 확인하고 하단 고정 행동 영역에서 참여·취소한다. 기존 participation/waitlist 의미와 권한은 유지한다. |
| 시간표 | 월간 달력 ↔ 날짜가 있는 주간 시간표. 빈 주간 시간표는 08–18시만 표시하고 범위 밖 일정이 있으면 시간축을 확장한다. 우측 상단 `+` 메뉴는 일정 추가·정기 시간표 등록·캘린더에 추가·일정 공유하기를 제공한다. 캘린더에 추가는 사용자가 선택한 회차를 Apple 캘린더 편집기로 내보내는 의미다. 공유도 회차 선택 후 전체 날짜·시각·KST를 포함해 시스템 공유 시트에서 진행한다. 정기 등록 회차와 별도 개인 일정을 함께 표시하며 겹치는 별도 일정을 허용한다. |
| 정기 입력 | 시작일·종료일·요일에 따라 매주 등록. 개별 폼 또는 When2meet식 드래그로 시간을 입력하고 저장 전 폼에서 확인한다. 기간은 종료일 포함 최대 366일이며 회차별 수정·삭제를 제공한다. 무기한 반복과 전체 회차 수정은 요청 범위 밖이다. |
| 참고 이미지 | 배치와 흐름만 참고한다. 검정 배경·노란색·사진 아바타는 규격으로 확정하지 않으며 세부 디자인은 프론트엔드 핸드오프에서 결정한다. |

정기 **개인 시간표 입력**과 특정 조율 세션의 **가능 시간 override**는 별개다. 전자는 이 묶음에서 날짜별 Schedule로 전개해 원자적으로 저장하며 V2 shape를 변경하지 않는다. 후자는 현재 세션별 3-state 의미를 유지한다. 반복 `Event`/`MeetingSeries`, 계정·서버 전환과 P1 production entry gate도 변경하지 않는다. 따라서 개인 시간표 반복 입력을 단순 P1.x 미구현 후보로만 분류하던 기록은 이 범위에서 대체된다.

### P1 Gate 0 — 실계정과 server authority 전환

2026-09-24 [P1 Gate 0 결정 기록](P1_GATE_0_DRAFT.md)의 S1–S4 근거를 바탕으로 다음 P1 전환을 확정합니다. 이도향은 세 core member의 구두 합의를 확인했고 별도의 서면 승인·회의록은 없음을 기록했습니다. 아래 결정은 **P1 production bundle이 도입할 계약**입니다. 현재 P0.3/P0.4 실행 코드와 frozen V2 wire를 소급 변경하지 않습니다. A1은 Gate 0 결정과 P0.4 자동 gate를 확인한 최신 `main`에서 시작합니다.

| 기존 결정·전제 | P1에서 적용할 결정 |
|---|---|
| P0.2의 단일 local app snapshot이 shared state와 Schedule 원문 모두의 durable authority | Shared users/groups/membership/events/participation/sessions와 private entitlement는 **server authoritative**입니다. App-owned durable state는 account-keyed Schedule 원문과 legacy discard disposition을 가진 `DeviceAccountStoreV3` 하나이며, provider credential은 SDK의 protected storage에 별도로 둡니다. Fresh complete server projection과 합성한 runtime root는 memory에서만 공개하고 shared projection disk cache는 만들지 않습니다. |
| P0.3 E의 V2 이후 shape 변경은 명시적 migration 또는 typed unsupported | 미배포 demo identity의 **기존 V2만** 인식·quarantine한 뒤 실제 account의 빈 V3와 `discarded(sourceV2Digest)`를 원자 commit하는 irrecoverable default discard를 적용합니다. V2 data를 실제 account로 import하지 않고 frozen V2 decoder/golden을 보존합니다. 이 예외가 미래 V3 이후 schema 변경의 migration 원칙을 없애지는 않습니다. |
| 모든 profile에 필요한 email·`isVerified`와 공유 V2 저장 | 실제 account의 private profile과 membership-visible public member summary를 분리합니다. Email은 private에서도 optional이며 member/group API에 email, Apple `sub`, entitlement와 StoreKit identifier를 내보내지 않습니다. Runtime/domain의 `isVerified`와 학교 이메일 badge는 제거하되 frozen V2 DTO/golden에는 legacy key를 보존합니다. |
| 외부 dependency 없음, Simulator 기준 signing team 미고정·임시 Bundle ID | `io.github.spark-moyeoba.moyeoba`를 explicit primary App ID로 확정하고 SIWA를 활성화했습니다. Native `AuthenticationServices` → Supabase Auth ID-token 교환을 사용하며 `supabase-swift` `2.54.1`을 exact pin합니다. Provider SDK의 protected session persistence를 쓰고 자체 token/session protocol은 만들지 않습니다. Web OAuth·Services ID·`.p8` flow는 P1 native-only 범위 밖입니다. |
| Local repository의 product-rule 권한 검사와 offline Schedule mutation | Server는 provider session에서 actor를 유도하고 membership/role, RLS와 명시적 transactional RPC로 shared command를 검증합니다. P1 authenticated product는 network-required이며 authoring device의 Schedule mutation도 online에서만 허용합니다. Raw Schedule은 device-only, server에는 derived busy만 publish합니다. |
| P0.3 local Event/participation 전이와 P0.2 Apple Calendar busy의 client hard-feasibility | Open Event의 join/leave와 record 부재 의미를 server command로 이전합니다. Capacity/waitlist server migration은 P1.1로 연기하고 P1 server Event는 `capacity=nil`, `waitlist=[]`로 제한합니다. Apple Calendar busy는 정상 client의 hard feasibility 입력으로 유지하되 server confirm의 강제 guard는 published Schedule busy에 한정합니다. |

P0.1의 Substitute/대타를 P1에서 구현한다는 초기 약속은 open participation 모델에서 **obsolete**로 판정합니다. 필요한 근거가 생기면 별도 개념으로 재설계합니다. P1 Core는 account deletion을 포함하지 않으므로 local development/Ad Hoc 배포로 제한하며 TestFlight/App Store 배포 전에는 삭제·보존 계약을 별도 blocking scope로 해결합니다. A1–A3 순서, API/profile 세부 경계, 검증 3층과 유동적인 업무일 계획은 [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md)과 [Gate 0 결정 기록](P1_GATE_0_DRAFT.md)이 소유합니다.

### P1

아래 목록은 Gate 0 이전의 후보 기록입니다. 확정된 P1 Core 범위·연기 항목은 위 Gate 0 결정과 [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md)을 따릅니다.

- 실제 인증과 그룹 생성·가입
- Backend synchronization과 network repository
- 사용자별 기본 시간표
- 현재 busy input·one-way export를 넘어서는 Apple Calendar 연동 고도화
- 반복 Event와 시간 재조율형 정기 모임
- Push/local notification과 초대 link/code
- 시간표 image/OCR import

Network repository를 도입할 때 decoding, mapping과 계산 비용을 포함해 repository actor isolation을 다시 검토합니다.

### P2

- 낯선 사용자 공강 matching
- 고급 추천과 개인화
- 참석 인원 예측
- 개인화 reminder와 운영 분석
- 신고·평가와 대학 확장

### 이유

P0.1을 한 번의 prototype에서 검증 가능한 수직 흐름으로 제한하고 persistence, 인증, AI와 외부 side effect가 핵심 UX 검증을 지연시키지 않도록 합니다.

## 3. Project Foundation / Collaboration Baseline

협업 문서는 P0.1/P0.2 제품 기능이 아니라 모든 milestone과 PR에 적용되는 공통 기반입니다.

P0.1 산출물은 다음과 같습니다.

- `CONTRIBUTING.md`
- `docs/WORKFLOW.md`
- Pull Request template
- Issue template
- P0.1 구현 계획
- 설계 결정 기록

P0.1에서는 CODEOWNERS 파일을 생성하지 않습니다. 자동 ownership이 실제로 필요해지는 milestone에서 책임 범위와 함께 다시 도입합니다.

세 core member는 동등한 공동 운영자입니다. 역할은 권한 서열이 아니라 주된 책임 영역입니다. 역할 담당자의 의견을 우선 참고하되 제품과 architecture에 큰 영향을 주는 결정은 세 명이 합의합니다.

## 4. Xcode Project

### 결정

- Native `.xcodeproj`
- App target 하나와 두 test target
- Shared scheme과 version-controlled test plan
- Debug/Release만 사용
- Minimum deployment target iOS 18.0
- iPhone only, portrait
- Simulator 기준 signing team 미고정
- Generated Info.plist
- 외부 dependency 없음
- 사용하지 않는 미래 capability 없음
- 필요한 Xcode project 파일만 source control에 포함

임시 Bundle ID는 다음과 같습니다.

```text
io.github.spark-moyeoba.moyeoba
```

특정 개인이 아니라 팀의 GitHub Organization을 기준으로 합니다. 최초 TestFlight 또는 App Store Connect 업로드 전에 최종 확정하며 자체 도메인 확보 여부를 다시 검토합니다.

### Toolchain 확인

- 목표 compiler/toolchain: Swift 6.3.x
- Language mode: Swift 6

W-01에서는 실제 Xcode version/build, Swift compiler와 app/test target의 build setting을 확인합니다. W-03에서 생성하는 SchedulingEngine package는 Swift tools version, Swift 6 language mode와 실제 compiler 설정을 별도로 확인하며 app target 설정이 package에 자동 적용된다고 가정하지 않습니다. 지원 여부를 확인하지 않은 setting 이름이나 compiler flag를 미리 고정하거나 임의로 대체하지 않습니다.

### 이유

iOS 18 prototype으로 compatibility 부담을 줄이고 빈 repository에서 재현 가능한 최소 project 기반을 먼저 만듭니다.

## 5. Architecture

### 결정

- 단일 Moyeoba app target
- 얇은 feature 중심 folder 구조
- P0.1에 필요한 domain model만 정의
- 최소 repository protocol과 InMemory 구현
- AppEnvironment composition root와 initializer injection
- Stateful feature에만 `@Observable` model
- SchedulingEngine 하나만 local Swift Package
- 최소 design token과 실제 반복이 확인된 component만 공통화

P0.1에서는 global AppRouter를 만들지 않습니다. 각 tab의 `NavigationStack`과 feature-local route만 사용합니다. Deep link나 cross-tab routing이 실제로 필요해질 때 도입합니다.

`EventRepository`는 Event, attendance와 waitlist data mutation만 담당합니다. Reminder 문구와 성공 상태를 소유하지 않습니다.

- `ReminderTemplate`: 고정 문구를 생성하는 순수 logic
- Reminder 대상·preview·mock 성공: reminder feature model
- `NotificationService`: 실제 push가 도입되는 P1에서 생성

Mock Group과 User 목록은 별도 repository가 아니라 immutable DemoCatalog seed로 AppEnvironment에 주입합니다.

SchedulingEngine은 app의 `Event`, `Group`, `UserProfile`에 의존하지 않고 package 전용 input/output value만 사용합니다. App과 package 변환은 작은 adapter 함수로 처리하며 별도 mapper 계층을 만들지 않습니다.

Repository API는 일관되게 `async throws`입니다. InMemory 구현은 즉시 반환하며 artificial delay, network simulation과 임의 error를 추가하지 않습니다.

### 제외

- Presentation/Domain/Data를 feature마다 기계적으로 반복한 계층
- Backend DTO와 미래 subsystem placeholder
- 사용되지 않는 protocol, manager, coordinator, service와 global utility
- Repository actor, Sendable 또는 abstraction의 기계적인 적용

### 이유

Repository 교체 가능성과 domain testability는 유지하되 prototype보다 복잡한 architecture를 먼저 고정하지 않기 위함입니다. 구체적인 파일·folder 판단은 [WORKFLOW.md](WORKFLOW.md#코드-구조의-자율성)가 소유합니다.

## 6. Swift Concurrency

### Target 기준

모든 target과 SchedulingEngine package는 다음 기준을 사용합니다.

- Compiler/toolchain: Swift 6.3.x 목표
- Language mode: Swift 6
- Default Actor Isolation: nonisolated
- Approachable Concurrency: 활성화

> Strict Concurrency Checking: Complete
> (Swift 6 language mode에서 필수이며 완화하지 않음)

`async`를 background execution과 동일시하지 않습니다. 실제 병렬 실행이 필요한 작업에서만 `@concurrent`를 검토합니다.

### Isolation

명시적인 `@MainActor` 대상:

- Stateful UI feature model
- P0.1 repository protocol
- Mutable InMemory repository 구현
- Mutable reference composition root인 경우의 AppEnvironment

명시적인 MainActor 격리 대상이 아닌 값:

- Domain value type
- DemoCatalog
- ReminderTemplate
- Time configuration
- Feature route enum
- SchedulingEngine adapter
- SchedulingEngine package

이들에게 `nonisolated`를 기계적으로 반복하지 않습니다. Isolation inference를 차단할 필요가 있을 때만 명시합니다.

AppEnvironment가 immutable value container로 충분하면 type 전체를 actor-isolated로 만들지 않습니다. MainActor가 필요한 test는 가능하면 XCTestCase 전체가 아니라 관련 test method에 적용합니다.

### 금지와 test 원칙

- `Task.sleep`으로 loading 연출 금지
- 임의 queue 전환 금지
- `Task.detached` 금지
- SchedulingEngine은 P0.1에서 동기 실행
- 실제 isolation boundary를 넘는 value에만 Sendable 적용
- P0.1에서 `@unchecked Sendable` 금지
- Fixed clock과 Seoul Calendar fixture 사용
- Error UI는 deterministic throwing stub으로 검증

### 이유

Swift 6의 안전 검사를 완화하지 않으면서도 모든 type을 actor나 Sendable로 만드는 과도한 기계적 대응을 피합니다.

## 7. 시간과 ID

### 결정

- 제품 날짜 계산: Asia/Seoul
- 주의 시작: 월요일
- Production: 주입된 system clock
- Test reference: `2026-03-02 09:00 Asia/Seoul`
- Date 계산을 View에 직접 결합하지 않음
- Event와 Schedule ID는 주입 가능한 UUID generator 사용
- Runtime: 실제 UUID
- Test: deterministic UUID sequence

### 이유

날짜, fixture와 ID를 재현 가능하게 만들고 UI, repository와 SchedulingEngine test가 현재 시각이나 실행 순서에 흔들리지 않게 합니다.

## 8. Repository, Snapshot과 Reload

### 결정

AppEnvironment는 EventRepository와 ScheduleRepository의 단일 instance를 소유합니다.

Feature model은 repository snapshot을 화면 state로 보유하고 다음 시점에 명시적으로 reload합니다.

- 화면 진입
- 다른 tab에서 돌아와 다시 선택
- Mutation 완료

P0.1에서는 event bus, Combine publisher와 AsyncStream change feed를 만들지 않습니다.

### 이유

하나의 session 안에서 source of truth를 공유하면서도 reactive infrastructure와 cross-feature coupling을 미리 도입하지 않습니다. 앱 재실행 시에는 seed로 초기화됩니다.

## 9. Domain과 Event 생성

### 필수 domain model

- `UserProfile`
- `Group`
- `ScheduleBlock`
- `Event`
- `EventParticipant`
- `WaitlistEntry`
- `AttendanceStatus`

이는 type 책임 목록이지 파일 목록이 아닙니다.

### Event 생성

P0.1에서는 draft Event를 repository에 저장하지 않습니다.

```text
Feature-local 입력 draft
→ 입력 validation
→ SchedulingEngine 후보 계산
→ Top 3와 전체 후보 표시
→ Creator가 최종 시간 선택
→ 완성 Event를 EventRepository에 한 번 생성
→ 홈과 모임 목록 reload
```

- 입력 draft는 feature-local state
- 최종 시간 선택 전 repository mutation 없음
- `draft`, `unconfirmed`, `selectingTime` lifecycle status 없음
- Creator는 verified mock current user
- EventRepository는 완성 Event와 acting creator를 검증
- 별도 final-time confirmation mutation 없음
- 생성된 Event의 시간 수정은 P0.2

### 이유

사용자 입력 중간 상태를 domain lifecycle로 확대하지 않고 P0.1 repository가 완성된 Event만 관리하게 합니다.

## 10. Attendance, Capacity와 Waitlist

> 최신 participation 계약은 위 “P0.3 C — 활동 생성과 participation 모델”이 이 절의 P0.1 규칙을 대체합니다.

### Capacity와 attendance

- `.attending` record와 active offer만 좌석을 예약
- `capacity == nil`이면 정원 제한과 waitlist가 없음
- 정원 마감 시 `capacityFull` 결과와 대기 CTA
- 미참여와 참여 취소는 participant record 부재로 표현
- 그룹 구성원은 자신의 participation과 waitlist만 변경

### Waitlist invariant

- 대기 신청은 status를 `.waitlisted`로 변경
- `.waitlisted`이면 해당 Event/participant의 WaitlistEntry가 정확히 하나 존재
- WaitlistEntry가 있으면 status가 `.waitlisted`
- 대기 신청은 status와 entry를 하나의 repository mutation에서 함께 변경
- 대기 취소는 entry와 `.waitlisted` participant record를 함께 제거
- 부분 상태와 중복 WaitlistEntry 금지
- 대기 신청·취소가 실패하면 mutation 전 repository state를 그대로 유지
- Waitlisted 상태에서 attendance를 직접 변경할 수 없음

허용 흐름은 다음과 같습니다.

```text
record 부재 → join → attending → leave → record 부재
record 부재 → capacityFull → waitlisted → 대기 취소 → record 부재
```

운영자 승인, 순차 초대, 응답 만료와 자동 승급은 P0.2입니다.

### 권한 의미

- Creator만 완성 Event를 생성
- 그룹 구성원은 자신의 participation과 waitlist만 변경

이는 P0.1의 실제 local product rule이지만 보안 경계는 아닙니다. 실제 권한 검증은 P1 backend에서 수행합니다.

## 11. SchedulingEngine

### 두 단계

1. app이 policy에서 계산한 required set, 일정 충돌, buffer와 duration으로 가능한 후보 전체 계산
2. 가능한 후보를 사용자 preference에 따라 재정렬

Preference는 후보를 제거하는 hard constraint가 아닙니다.

### App layer / Scheduling adapter 책임

- Asia/Seoul Calendar
- Candidate range 시작·종료가 같은 Seoul 날짜인지 검증
- 자정을 넘는 candidate와 Event 거부
- 점심·저녁·출퇴근 preset을 절대 avoidance interval로 변환
- 이른·늦은 정렬용 Seoul local-minute 생성
- 주말 commute interval 미생성
- Timezone 관련 오류를 typed app error로 변환
- `AttendancePolicy`를 SchedulingEngine의 required set으로 결정적으로 변환
- engine의 required-set fact와 no-candidate reason을 사용자용 policy 문구로 변환

App layer 오류는 `EventCreationInputError` 같은 feature-level typed error로 표현합니다.

### Package 책임

- Day-scoped되고 normalized된 input
- `start < end`, duration과 30분 alignment
- Busy interval validation, 정렬·병합
- Buffer, overlap와 app이 계산한 required-set hard constraint
- 전체 후보 생성
- Avoidance overlap minutes와 time-order key 비교
- Stable sorting, Top 3, recommendation fact와 no-candidate reason

Package 구조 오류는 `SchedulingInputError`로 표현합니다. 공통 generic error hierarchy는 만들지 않습니다.

### Slot과 interval

- Slot: 30분
- Duration: 최소 30분, 30분 배수
- Candidate range 경계와 meeting start: 30분 경계
- Busy interval: 30분 경계일 필요 없음
- Busy interval은 engine 내부에서 정렬·병합
- Candidate와 Event는 Asia/Seoul 자정을 넘지 않음

반개구간 overlap 공식:

```text
A.start < B.end && B.start < A.end
```

기존 busy interval을 전후 30분 확장합니다. 확장 interval과 경계가 정확히 닿는 후보는 허용합니다.

### 참가자와 constraint

- 일반 참가자 weight abstraction 없음
- Score 의미는 참석 가능한 전체 참가자 수
- app이 policy에서 계산한 required set은 hard constraint이면서 참석 가능 수에 포함
- 선택된 모든 참가자는 engine input에 존재해야 함
- 빈 busy list는 충돌 없음
- 참가자 input 누락은 typed input error
- app domain에는 `minimumParticipants`가 존재하지 않음

policy에서 계산한 required-set 조건을 만족하는 후보가 없으면 임의 Top 3를 만들지 않습니다. `.noCandidates(reasons: Set<NoCandidateReason>)`와 policy 기준 수정 안내를 사용합니다. 여러 원인이 함께 존재할 수 있습니다.

### Preference 두 축

Avoidance preset은 복수 선택할 수 있습니다.

- 점심: 12:00–13:30
- 저녁: 18:00–19:30
- 평일 출근: 08:00–09:30
- 평일 퇴근: 17:30–19:30
- 주말: commute preset 미적용

Time ordering은 하나만 선택합니다.

- 기본
- 이른 시간
- 늦은 시간

이른·늦은 시간은 Seoul local-minute를 먼저 비교하고 동일하면 절대 Date가 이른 후보를 우선합니다.

### Deterministic ranking

1. 참석 가능 인원 내림차순
2. 선택된 avoidance interval과의 overlap minutes 오름차순
3. 선택된 time ordering
4. 시작 Date 오름차순

Generic strategy protocol, weight table와 scalar weighted score를 만들지 않습니다.

동일 시작·종료 후보는 최초 candidate range에서 생성된 항목만 유지합니다. Candidate range 입력 순서는 최종 ranking key가 아닙니다.

### Top 3와 전체 후보

정렬된 전체 후보를 보존하고 앱에서 “전체 가능한 시간 보기”를 제공합니다.

Top 3는 다음 규칙으로 고릅니다.

1. 최상위 후보 선택
2. 기존 선택과 시작 시각이 모두 60분 이상 차이 나는 후보 우선
3. 세 개를 채우지 못하면 30분 이상 차이 후보로 보충
4. 그래도 부족하면 실제 개수만 반환

Event interval이 서로 겹친다는 이유로 추천을 제거하지 않습니다.

### Typed fact

- `availableParticipants(count, total)`
- `allRequiredParticipantsAvailable`
- `avoidedWindowOverlapMinutes(minutes)`
- `earlierAmongEquivalentCandidates`
- `laterAmongEquivalentCandidates`

Buffer 충족은 모든 유효 후보의 공통 전제이므로 기본 추천 이유가 아닙니다. Package는 한국어 문구를 만들지 않고 app layer가 typed fact를 표현합니다.

### 이유

가능한 시간을 줄이는 기능이 아니라 동일한 feasible candidate 중 사용자가 더 적합한 시간을 선택하도록 돕는 설명 가능한 reranking을 제공합니다.

## 12. Reminder

> P0.3 C에서 `pending`과 초대-응답 attendance 모델을 제거하면서 이 reminder flow도 삭제했습니다. 아래 내용은 P0.1 당시 결정의 이력이며 현재 계약이 아닙니다. 향후 RSVP·초대 응답이 필요하면 participation과 분리된 별도 개념으로 다시 설계합니다.

### 결정

- Creator만 reminder flow 사용
- 선택 대상은 `pending` 참가자만
- `attending`, `declined`, `maybe`, `waitlisted` 제외
- ReminderTemplate은 deterministic 고정 문구
- 대상 선택, preview와 mock 성공은 feature model 상태
- Mock 성공은 transient하며 flow 종료 시 초기화
- Repository 저장, delivery history와 domain mutation 없음

### 이유

P0.1에서는 reminder UX를 검증하되 알림 권한, push delivery와 NotificationService API를 미리 고정하지 않습니다.

## 13. Mock과 실제 구현 경계

> 외부 사용자 신원, 초기 seed, 데이터 저장소와 외부 side effect는 mock이고, 사용자 입력, domain validation, 계산과 상태 변화는 실제로 동작한다.

### Mock

- Verified external user identity
- DemoCatalog와 초기 seed
- InMemory storage
- Reminder delivery 성공 상태
- Preview/test scenario와 deterministic error stub

### 실제 동작

- Schedule CRUD
- Event form과 validation
- SchedulingEngine 계산과 reranking
- Event 생성
- Attendance와 waitlist invariant
- Capacity 계산과 권한 표시
- Reminder 대상 filtering과 template
- Tab/root navigation과 reload

### Fixture 경계

Data fixture:

- `standard`
- `empty`
- `capacityFull`
- `currentUserWaitlisted`
- `noSchedulingCandidates`

Behavior stub:

- `repositoryError`
- `reminderPreview`
- `reminderSuccess`

Test stub은 test target에 둡니다. Preview stub은 필요한 경우에만 `#if DEBUG`를 사용합니다. Runtime repository에 artificial delay, random error와 network simulation을 넣지 않습니다.

### 이유

정적인 화면 prototype이 아니라 핵심 제품 규칙을 실제로 검증하면서 persistence와 외부 시스템만 뒤로 미룹니다.

## 14. 개인정보

- 현재 사용자는 자신의 일정만 조회·수정
- 다른 참가자는 busy interval만 SchedulingEngine에 전달
- 화면에는 다른 참가자의 가능 여부만 표시
- 과목명, 강의실과 전체 시간표 원문 미노출
- 모든 seed는 명백한 가상 데이터
- 실제 이메일, 학생 개인정보와 credential을 source, fixture, Issue, PR, screenshot, log와 AI prompt에 사용하지 않음

## 15. GitHub 경량 운영

GitHub 규칙의 목적은 팀원 통제가 아니라 명백한 실수 방지입니다. 상세 절차는 [WORKFLOW.md](WORKFLOW.md)가 소유합니다.

핵심 결정:

- 장기 branch는 `main` 하나
- 모든 일반적인 `main` 변경은 PR 사용
- Issue는 큰 작업과 논의가 필요한 작업에 사용하고 작은 작업은 생략 가능
- Issue 번호는 branch 이름에서 선택 사항
- Review는 필요한 변경에 요청하며 필수 승인 수 없음
- 중요한 변경은 구현·merge 전에 팀과 공유하고 기록
- 기본 Squash and merge와 branch 삭제
- Force push와 `main` 삭제 차단
- 안정화된 build/unit CI만 required check
- P0.1 CODEOWNERS 없음
- Production emergency와 복잡한 bypass 체계 없음

## 16. 파일·폴더 구성

파일이나 줄 수에 hard limit를 두지 않고 type 목록을 파일 목록으로 해석하지 않습니다. 현재 PR에서 사용하지 않는 파일, 미래 placeholder와 불필요한 abstraction을 만들지 않습니다.

구체적인 Swift 파일 배치는 책임, 탐색성과 이해 가능성을 기준으로 agent가 결정합니다. 모든 View에 model을 만들지 않고 여러 화면 상태를 관리하거나 repository 작업과 사용자 action을 조정하는 stateful feature에만 `@Observable` model을 사용합니다.

상세 생성·통합·test helper·folder 기준은 [WORKFLOW.md](WORKFLOW.md#코드-구조의-자율성)가 유일한 소유 문서입니다.

## 17. P0.1 완료 조건

기능 목록과 완료 판정을 분리합니다. P0.1은 다음 세 기준으로 판정합니다.

1. Clean build
2. SchedulingEngine, domain/repository와 핵심 UI test 통과
3. 일정 CRUD, Event 생성·추천·저장, 홈·목록 reload, attendance/waitlist와 reminder preview 수직 흐름 완주

README에는 앱 재실행 시 data가 초기화되고 reminder가 실제 알림이 아니며 인증, OCR, AI, backend, push와 persistence가 구현되지 않았음을 명시합니다.

상세 gate와 작업별 verification은 [P0_1_IMPLEMENTATION_PLAN.md](P0_1_IMPLEMENTATION_PLAN.md#p01-완료-판정)가 소유합니다.


## 2026-11-08 — P1 서버·기기 경계 구현

- 기본 앱은 `LiveAccountRoot`에서 시작하고 실제 계정을 demo `AppDomainSnapshot`에 합성하지 않는다. 공유 화면은 feature별 서버 projection을 메모리에 보관하며 계정 generation·요청 순서·group revision으로 오래된 응답을 차단한다.
- 실제 책임에 맞춰 계정/transport, 기기 저장, 공유 화면 상태, 화면을 분리했다. 기존 Schedule UI와 SchedulingEngine은 재사용한다. Account API와 V3 persistence DTO는 별개이며 도메인은 Codable이 아니다.
- Supabase 2.54.1의 Keychain adapter는 `errSecItemNotFound`를 내부 오류로 던진다. 앱의 작은 protected-storage adapter가 missing read를 nil, 반복 delete를 성공으로 처리한다. 실제 접근·쓰기 오류는 보존하며 SDK가 세션 형식·갱신을 계속 소유한다. 최초 실기기 확인에서 발견한 오류를 실제 Keychain 회귀로 고정했다.
- V3는 account별 원본 시간표만 저장한다. raw 날짜 정밀도는 기기에 보존하고, 게시 busy는 시작을 내림·종료를 올림한 초 단위로 보내 Postgres 정밀도 차이로 동기화 완료가 오판되지 않도록 한다.
- 미배포 demo V2는 버전 header를 확인하고 digest와 빈 account Schedule을 atomic commit한 후 동일 파일만 best-effort 삭제한다. 다른 유효 버전·알 수 없는 파일을 이 예외로 삭제하지 않는다.
- DB의 account lock과 group lock으로 busy 게시·참여·조율 확정을 직렬화한다. confirmation token은 session/group/account busy revision에서 도출하며 성공 결과만 session에 원자 기록한다. 범용 command journal은 도입하지 않았다.
- API schema는 명시적 RPC만 노출한다. local config는 서버의 기존 Apple provider 설정에 덮어쓰지 않는다. 비용·플랜 변경 없이 재개된 기존 프로젝트에 migration을 적용했다.
- 실제 iPhone 한 대에서 Apple 로그인과 네 탭 진입은 확인했다. 두 실제 계정의 참여·조율과 사용자 과업 관찰은 별도 미완료로 유지한다. 상태와 검사 결과는 [P1 구현 보고서](P1_IMPLEMENTATION_REPORT.md)가 소유한다.

## 2026-11-08 — 소규모 TestFlight와 최소 계정 삭제

사용자가 튜토리얼 3장과 TestFlight 배포를 승인했다. 기존 local/Ad Hoc 한정 범위는 이번 베타에서 대체한다. 모델 개선용 수집·탈퇴 데이터 가명 보관·선택 동의 설계·A/B 테스트는 별도 후속 계획이다. 이번 버전은 해당 수집을 하지 않는다.

토큰 철회는 계정 삭제의 일부이며 계정·관련 데이터 삭제를 대체하지 않는다. 별도 삭제 관리 시스템을 만들지 않고 Supabase Auth admin hard delete와 DB trigger로 정리한다. 다른 멤버가 있는 그룹은 작성자 연결과 이름을 제거한 공유 공간으로 남기고 필요하면 운영권을 넘긴다. 본인 작성 활동·조율·참여·busy·프로필은 삭제한다. 다른 작성자의 조율에서는 삭제된 대상을 제거하고 진행 중 상태를 취소한다. 기존 그룹 나가기의 역사 보존 규칙은 그대로이며 계정 삭제는 별도 개인정보 lifecycle이다.

현재 기기의 계정별 시간표 원문·식별자는 사용자 확인 후 서버 요청 전에 atomic write로 제거한다. 서버 실패를 삭제 완료로 표시하지 않으며 재인증 후 재시도하거나 로그아웃할 수 있다. 다른 기기만의 원문을 원격 삭제했다고 주장하지 않는다. Apple 재확인·토큰 교환·철회는 서버에서 처리하고 provider token을 기기·앱 로그·DB에 보관하지 않는다.

공개 운영자·문의 이메일은 사용자가 미정으로 두었다. 개인정보 안내 페이지는 비공개 초안이며 현재 빌드는 TestFlight 내부 테스트 전용이다. 외부 심사·지인 초대는 최종 공개 방침과 문의 경로 확정 후 진행한다.

## 2026-11-09 — 자체 아이디 계정으로 베타 심사 접근 제공

사용자가 Google 추가와 SMTP·메일 인증 준비를 중단하고 단순한 자체 서버 계정 가입·로그인·삭제를 선택했다. 기존 Apple 접근을 유지하고 Supabase Auth의 password 인증을 재사용한다. 별도 암호 저장소·자체 세션 프로토콜은 만들지 않는다. 입력은 이메일이 아닌 아이디이며 내부 예약 도메인으로 분리해 검증된 Apple 이메일과 충돌하지 않는다. 기존 이메일 확인을 전역으로 끄지 않고 작은 가입 함수가 해당 namespace만 확인된 사용자로 생성한다. 서비스 역할의 가입 권한을 공개한 만큼 서버에서 시간당 생성 한도를 적용한다.

모든 자체 계정은 같은 실제 서버 기능을 사용한다. 심사용으로만 인증을 건너뛰거나 로컬 가짜 데이터를 보여주지 않는다. 비밀번호 자동 복구는 후속이며 가입 전에 제한을 알린다. 자체 계정 삭제에서 Apple 재인증을 요구하지 않되, Apple identity가 연결된 계정은 로그인 방식과 무관하게 기존 토큰 철회를 수행한다. 공개 개인정보처리방침·문의 정보는 사용자의 2026-11-09 테스트 배포 승인을 반영해 공개 상태다.


## 2026-11-09 — 베타 피드백: 반복 묶음·승인·캘린더 동기화

사용자 피드백과 배포 요청에 따라 개인 반복 일정의 묶음 삭제, 정기 활동, 가입 승인, 홈 범위·다가오는 일정, 그룹 읽음 표시, 이름 수정·로그아웃 확인을 추가한다. 최소 디자인과 네 탭은 유지한다.

- 배포된 기기 시간표는 V3에서 V4로 atomic migration한다. 기존 파일명은 유지하고 header version을 4로 올린다. 기존 계정·설치 ID·일정 ID·원문은 보존하며, 새 optional seriesID와 계정별 캘린더 연결 DTO를 저장한다. 미래 version은 여전히 unsupported이며 legacy demo V2 wire는 바꾸지 않는다.
- 새 개인 반복 등록은 하나의 seriesID를 공유하며 ‘이번 일정 / 선택한 주 / 전부’ 삭제는 단일 local commit이다. 이미 배포된 V3에는 묶음 정보가 없으므로 임의로 migration에서 묶지 않는다. UI가 같은 이름·요일·시각·길이 후보임과 삭제 개수를 명시한 경우에만 사용자가 일괄 삭제한다.
- 정기 활동은 종료일·요일을 실제 Event 회차로 전개하고 서버 transaction 하나로 생성한다(최대 366회, 1년 범위). operation key 재시도는 중복 생성하지 않는다. 참여와 조율은 회차별이고 묶음 취소는 앞으로의 회차에만 적용한다.
- 승인 필요 그룹은 코드 입력 시 membership 대신 가입 신청을 저장한다. 기존 require_member 권한 경계를 유지하므로 대기자는 활동·멤버에 접근하지 못한다. 운영자만 승인·거절/옵션 변경 가능하다. 기존 그룹 기본값은 바로 가입이며 설정을 끄더라도 남은 신청을 자동 승인하지 않는다.
- 그룹 변경 표시는 server revision과 계정별로 확인한 revision의 비교다. 이름·가입 신청·조율 변경도 revision에 반영한다. 푸시 서버·알림 권한을 추가하지 않는다.
- 사용자 선택은 **전용 Apple 캘린더**다. 개인 일정만 양방향 수정·삭제하고 참여 그룹 활동은 모여바에서 관리하는 사본으로 표시한다. 지난 1년~앞으로 2년, 앱 실행·복귀·EventKit 알림 시 반영한다. iOS 종료 상태 상시 동기화는 보장하지 않는다. 기존 다른 캘린더를 가져오거나 수정하지 않는다.
- EventKit 식별자 변경/중단 후 재시도는 계정별 URL과 baseline으로 수렴한다. 동시 수정은 UI에 안내한 모여바 우선이다. 캘린더 읽기 실패·권한 철회·캘린더 자체 삭제를 개인 일정 전체 삭제로 해석하지 않는다. 로그아웃 이후 비동기 응답은 외부 쓰기를 진행하지 않는다. app-owned 캘린더 사본은 조율 busy 입력에서 제외하여 자기 활동의 재조율을 방해하지 않는다.
- 개인정보 안내는 선택한 캘린더 계정(iCloud 등)에 사본이 보관될 수 있음, 해제 시 남은 사본과 삭제 범위를 갱신한다. 원문을 모델 학습·분석에 사용하지 않는다.
