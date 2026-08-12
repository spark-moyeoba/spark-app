# Moyeoba P0.3 구현 계획 — Product Model 정렬

이 문서는 완료된 P0.2 로컬 제품을 **[PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md)가 정의한 제품 방향에 정렬**하는 P0.3의 책임, 실행 순서와 완료 기준을 정의합니다. P0.3은 새 기능을 대량 추가하는 단계가 아니라 domain·flow를 제품 의도에 맞게 교정하는 단계이며, 기본 운영 단위는 A~F의 6개 통합 PR입니다. PR 수를 맞추기보다 두 핵심 가치(활동 참여 관리, 그룹 일정 조율)의 수직 정렬을 우선합니다.

- 제품 방향과 이 계획의 판단 기준: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md)
- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 완료된 P0.2 baseline: [P0_2_IMPLEMENTATION_PLAN.md](P0_2_IMPLEMENTATION_PLAN.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

이 계획은 구체적인 Swift 파일 수나 type 배치를 고정하지 않습니다. 명세에 나열된 type 목록을 파일 목록으로 해석하지 않으며, 필요한 abstraction은 실제 사용처가 생기는 묶음에서 도입합니다.

## 배경: 설계-구현 정렬 진단 (2026-08-13)

P0.2 merge 직후 코드베이스 전체를 PRODUCT_DIRECTION.md와 대조 감사한 결과입니다. P0.1/P0.2 구현이 잘못됐다는 판정이 아니라(§10·§12), 당시 계획이 고정한 interaction model이 새 제품 방향과 어긋나는 지점의 목록입니다.

### 확인된 주요 어긋남

1. **개별 `requiredParticipantIDs`가 축소 대상이 아니라 필수 invariant로 고정됨** (§6·§9·§11-4 충돌)
   - Domain: `Moyeoba/DomainModels.swift:224` — 비어 있으면 생성 불가(`eventHasNoRequiredParticipants`), creator 강제 포함(`creatorNotRequired`)
   - Repository·persistence: `Moyeoba/EventRepository.swift:909`, `Moyeoba/AppPersistence.swift:508` (`PersistedEventV1`의 필수 필드)
   - UI: `Moyeoba/EventBrowsingTabs.swift:1229` — 구성원마다 `초대 안 함 / 참가자 / 필수 참석` 3단 picker (§9가 배제한 "사람마다 필수/선택 지정" 그 자체)
   - Engine·테스트까지 같은 vocabulary(`requiredParticipantUnavailable`, `필수 참석` 라벨 단언)로 관통
2. **`ParticipantRole`(organizer/member)과 `AttendancePolicy`(everyone/allOrganizers/maximizeAttendance)가 코드베이스 전체에 부재** (§6·§11-5·6)
   - `Group`은 평평한 `memberIDs: [UUID]`뿐 (`Moyeoba/DomainModels.swift:58`). "전원"이 policy가 아니라 사람 label로 구현된 정반대 구조
3. **활동(시간 확정) 생성 flow가 없음 — 모든 생성이 scheduling flow를 강제 통과** (§2-A·§4 Flow 1·§11-2·3)
   - 유일한 생성 경로가 `EventCreationModel` scheduling flow이며 draft에 고정 start/end 입력 자체가 없음 (`Moyeoba/EventCreation.swift:29`, 생성은 항상 `RankedCandidate` 요구)
4. **참여 모델이 '참여하기'가 아니라 생성 시점에 닫히는 초대-응답(RSVP) 구조** (§4 Flow 1·§7·§13)
   - creator가 명단을 열거하고(`EventCreationInput.participantIDs`), 명단 밖 그룹 멤버는 `currentUserNotParticipant`로 거부 (`Moyeoba/EventRepository.swift:406`)
   - 활동 상세는 참석/미정/불참 3버튼 + `응답 대기`(pending) 재촉 모델 (`Moyeoba/EventDetail.swift:1097`), 참가자 이름 명단은 표시되지 않음
5. **시간 미정 "일정 조율 중" 상태가 domain·persistence에 존재하지 않음** (§2-B·§7·§11-3)
   - scheduling draft는 주최자 화면 안의 transient 상태로만 존재. §7의 `운영진 회의 [일정 조율 중]` 같은 노출이 구조적으로 불가능
6. **그룹이 제품의 중심 단위가 아니라 Event의 부가 속성** (§3·§11)
   - 홈/일정/모임/내 정보의 이벤트 중심 4-tab. 그룹 화면과 그룹 진입 navigation이 없고 그룹은 생성 form의 Picker와 프로필 Label로만 존재

### 이미 정렬되어 그대로 재사용하는 자산 (§10)

- **availability 보조 editor 구조가 이미 설계 §5와 일치** — automatic(내 일정+Calendar 자동 반영) 기본값 + 예외 cell만 override하는 3-state 모델 (`EventSchedulingScope.swift`, engine의 `AvailabilityOverrideStatus`). §11-7·8은 사실상 구현 완료이며 P0.3에서 위치만 유지
- **SchedulingEngine 메커니즘 전체** — busyIntervals 기반 자동 unavailable, required-set gating, `availableParticipantCount` 우선 ranking(사실상 maximizeAttendance), diverseTopCandidates, typed NoCandidateReason. policy는 이 위에 얇은 compile layer만 얹으면 됨
- **`Event.groupID` + 참가자⊆그룹 멤버 invariant** — 그룹 중심 정렬의 출발점이 데이터 계층에 이미 존재
- **transaction persistence 스택** (V1 codec 버전 분기, atomic replace, typed recovery)과 **AppBootstrap 상태 기계** — V2 schema 전환을 안전하게 실어 나를 기반
- **`EventRepository.respond()` 명령과 guard 체계** — `참여하기`의 실행 경로로 재사용
- **탭별 NavigationStack + SnapshotPhase reload 패턴, 결정적 DemoData factory, 책임별 테스트 구성**

## 범위와 계획 전제

### P0.2 baseline (회귀 방지 기준)

다음 흐름은 P0.3 어느 시점에도 동작해야 합니다.

- 개인 일정 CRUD와 시간표 기반 자동 availability
- `오늘 포함` preset·hard constraint·추천 우선 scheduling과 timeline
- 현재 사용자 availability 예외(automatic/available/unavailable)
- Event 수정·시간 재조정·취소, capacity·waitlist lifecycle
- single versioned JSON snapshot persistence, seed/reset/recovery
- Apple Calendar busy import(opt-in)와 one-way export

### P0.3 포함 범위

1. `ParticipantRole`(organizer/member) 도입과 Group 멤버십 재정의
2. 시간 확정 **활동** 직접 생성 flow (scheduling 미경유) + `location` 필드
3. `AttendancePolicy`(everyone/allOrganizers/maximizeAttendance) 도입과 개별 `requiredParticipantIDs` 제거
4. 참여 모델 전환: 닫힌 초대 명단 → 그룹 구성원 open `참여하기/참여 취소`, 참가자 명단 표시
5. 시간 미정 일정의 최소 "조율 중" 엔티티와 그룹 상세 진입점
6. persisted schema V2 전환 (아래 schema 전략)
7. 문서 세트(제품 정의·milestone·roadmap)를 새 방향으로 갱신

### P0.3 명시적 제외

- Backend, network repository, 실제 그룹 생성/가입, 초대 링크/코드 (P1)
- 홈 화면 전면 재편(내 그룹/예정된 활동/일정 조율 중 3-섹션)과 화면 수 축소 — **UI/UX Polish 단계** 소유. P0.3은 model과 최소 진입점까지만
- When2meet-style grid 신규 개발 — 현행 availability override editor가 §5의 보조 editor 요건을 이미 충족하므로 유지만 함
- Apple Calendar 연동 확장 — 현 상태 동결 (§11 P1 후보)
- 다른 구성원의 availability 예외를 추천 계산에 반영하는 engine 다중 override 일반화 — 실제 다중 사용자 데이터가 생기는 P1과 함께
- `MeetingSeries`/정기 모임 (§8 — 설계 문서가 초기 구축 불필요로 명시)
- 알림, deep link, OCR/시간표 import (P1)
- SchedulingEngine public API rename — 기존 required-set 메커니즘과 테스트를 회귀 방지망으로 유지하고, policy 언어 번역은 app adapter 경계에서 수행. engine vocabulary 정리는 P0.3 완료 후 별도 refactor PR 후보

### Persisted schema 전략: V1 → V2

P0.2 계획의 원칙("아직 배포된 legacy schema가 없다면 migration을 만들지 않습니다")을 그대로 적용합니다. 배포된 사용자가 없으므로:

- A에서 `schemaVersion: 2`로 올리고 V1→V2 migration은 만들지 않습니다.
- 기존 V1 파일은 `unsupportedVersion`이 아니라 **`legacyVersion`으로 구분되는 typed outcome**으로 분류하고, 기존 recovery 화면의 명시적 reset 경로를 재사용합니다. 미래 버전(`3` 이상)과 과거 버전(1)을 같은 사유로 뭉뚱그리지 않습니다.
- P0.3 내부에서는 V2가 배포 전 진화 상태이므로, 이후 묶음(B~E)이 V2 정의를 수정할 때 버전을 다시 올리지 않고 golden fixture를 함께 갱신합니다. V2 wire 계약의 최종 고정은 F gate에서 판정합니다.
- deterministic encode, canonical order, atomic full-root commit 규칙은 V1과 동일하게 유지합니다.

## 제품 흐름과 용어

### 두 개의 분리된 flow

```text
Flow 1 — 활동 (시간 확정)
활동 만들기: 제목 → 날짜/시간 → 장소(선택) → 생성
그룹 구성원: 활동 확인 → [참여하기] / [참여 취소]
결과: 참여 N명 + 이름 명단 자동 반영

Flow 2 — 일정 조율 (시간 미정)
일정 만들기: 제목 → 소요시간 → 가능한 기간 → 추천 기준(policy) 선택
→ 시간표 비교 → 추천 확인 → 일정 확정 → 활동(Event)으로 전환
확정 전에는 그룹에 [일정 조율 중]으로 표시
```

### 용어와 역할

| 개념 | 의미 | 사용자 표현 | lifecycle |
|---|---|---|---|
| 활동 (Event) | 시간이 확정된 그룹 모임. 참여하기의 대상 | 활동, 모임 | durable, active/cancelled |
| 일정 조율 (SchedulingSession) | 시간 미정 상태로 추천·확정을 기다리는 일정 | 일정, 일정 조율 중 | durable, coordinating → confirmed(eventID)/cancelled |
| `ParticipantRole` | 그룹 멤버십에 붙는 role: `organizer` / `member` | 운영진 / 일반 구성원 | Group durable state |
| `AttendancePolicy` | 일정 추천 기준: `everyone` / `allOrganizers` / `maximizeAttendance` | 전원 가능한 시간 / 운영진 전원 가능한 시간 / 가장 많이 참여할 수 있는 시간 | SchedulingSession durable state |
| 참여하기 | 그룹 구성원이 활동 참가 명단에 스스로 들어가는 단일 action | 참여하기 / 참여 취소 | `respond` 재사용 |

원칙: **"전원"은 사람에게 붙는 label이 아니라 추천 기준(policy)입니다.** 사람에게는 그룹 role(운영진/일반 구성원)만 둡니다. policy가 필요로 하는 engine의 required set은 사용자가 지정하는 값이 아니라 policy에서 파생되는 내부 값입니다.

```text
AttendancePolicy → engine required set compile (app adapter)
everyone            → 조율 대상 전원
allOrganizers       → 조율 대상 ∩ 그룹 organizer
maximizeAttendance  → 빈 set (availableParticipantCount 우선 ranking이 그대로 기준)
```

## 운영 원칙

### Commit은 작게, PR은 수직 흐름 단위로

각 묶음 안에서 domain → repository → feature → UI → verification 순의 작은 commit을 허용하되, 선행 commit만 merge되어 production 경로가 invariant를 잃는 상태를 만들지 않습니다. domain 변경은 같은 PR에서 V2 codec·fixture·화면까지 수직으로 완결합니다.

### DESIGN_DECISIONS 갱신 규칙

P0.3은 P0.2가 고정한 결정 일부를 명시적으로 뒤집습니다. 각 묶음은 자신이 바꾸는 결정을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 **supersede 기록**(기존 결정은 완료 이력으로 보존, 새 결정이 대체함을 명시)으로 남깁니다. 최소 대상:

- `requiredParticipantIDs`의 "immutable durable state" 계약 → `AttendancePolicy` 파생 값으로 대체 (C)
- 초대-응답(pending) 참여 모델 → open 참여하기 모델 (D)
- "scheduling이 유일한 primary flow"라는 P0.2 H의 UI 방향 → 두 flow 구조 (B·F)
- draft 비저장 원칙 중 "조율 중 일정" 부분 → SchedulingSession durable 엔티티 (E)

주요 domain invariant 변경이므로 각 묶음 시작 전 세 core member 합의를 전제로 합니다 (WORKFLOW의 Architecture와 Domain 결정 절).

### Hard dependency

```text
A 그룹 role + V2 schema 도입
→ B 활동/일정 생성 flow 분리
→ C AttendancePolicy 도입, requiredParticipant 제거
→ D 열린 참여 모델 (참여하기)
→ E 조율 중 일정 + 그룹 진입점
→ F 회귀·문서 정합 gate
```

B는 기술적으로 A와 독립이지만 V2 schema를 A가 소유하므로 A 뒤에 둡니다. C는 A(organizer 파생)와 B(policy가 일정 flow에만 붙는 구조)에 의존합니다. Stacked PR은 사용하지 않고 선행 PR merge 후 최신 `main`에서 시작합니다.

## 권장 통합 PR 구조

| 묶음 | 권장 branch / PR 목표 | 핵심 책임 | Hard dependency |
|---|---|---|---|
| A | `feat/group-member-roles` — 그룹 role 도메인 정렬 | `ParticipantRole`, `GroupMember` 재정의, V2 schema 도입과 V1 legacy 처리 | P0.2 baseline |
| B | `feat/activity-direct-creation` — 활동 직접 생성 | 생성 진입점 분리, 시간 직접 입력 활동 생성, `location` 필드 | A |
| C | `feat/attendance-policy` — 추천 기준 policy 전환 | `AttendancePolicy` picker, policy→required-set adapter, `requiredParticipantIDs` 제거 | A, B |
| D | `feat/open-participation` — 참여하기 모델 | open join/취소, 참가자 명단 표시, attendance 상태 축소, capacity 조건화 | B, C |
| E | `feat/scheduling-sessions` — 조율 중 일정과 그룹 진입점 | `SchedulingSession` 엔티티, 조율 재개·확정 전환, 그룹 상세 최소 화면 | C, D |
| F | `test/p0-3-release-gate` — 품질·문서·완료 판정 | 회귀·V2 계약 고정·문서 일치·제품 정의 갱신 검증 | A~E |

기본안은 6개입니다. 독립적인 review 가치와 build 가능한 경계가 확인될 때만 분리하며, 숫자를 맞추기 위한 분할이나 병합은 하지 않습니다.

## 작업 체크리스트

| 묶음 | 완료 기준과 필수 verification |
|---|---|
| A | Group이 role 있는 멤버십으로 재정의되고 V2 snapshot이 round-trip함. V1 파일은 legacy typed outcome으로 구분되어 명시적 reset 경로로 진입하며, 기존 전 흐름이 회귀 없이 동작함 |
| B | 활동 만들기가 engine 호출 없이 제목/일시/장소 입력만으로 Event를 정확히 한 번 저장함. 기존 scheduling flow와 reschedule이 회귀 없이 동작함 |
| C | 일정 flow의 추천 기준이 policy picker 하나로 선택되고 per-person 필수 지정 UI·domain 개념이 제거됨. 세 policy가 engine required set으로 올바르게 compile되고 기존 engine 테스트가 그대로 통과함 |
| D | 그룹 구성원 누구나 활동에 참여하기/참여 취소할 수 있고 참가자 명단이 이름으로 표시됨. 정원 없는 활동이 기본이며 waitlist는 정원 설정 활동에서만 동작함 |
| E | 일정 만들기가 조율 중 세션을 저장하고 재개·확정·취소가 동작하며, 확정 시 Event가 생성되고 세션이 종결됨. 그룹 상세에서 활동/조율 중 일정/구성원(role)을 확인함 |
| F | 전체 회귀와 V2 golden fixture가 고정되고 README·DESIGN_DECISIONS·CONTRIBUTING이 실제 구현·새 제품 정의와 일치함 |

## 작업별 핵심 계약

### A — Group Role & Schema V2 (`feat/group-member-roles`)

포함:

- `ParticipantRole` enum: `organizer` / `member`. UI 표현은 운영진 / 일반 구성원
- `Group` 멤버십을 `GroupMember(userID:role:)` 목록으로 재정의. 기존 호출부 파급을 줄이기 위해 `memberIDs` 파생 프로퍼티는 유지 가능
- Invariant: 그룹에는 organizer가 1명 이상, 멤버 중복 금지(기존 규칙 승계)
- DemoData: 운영진/일반 구성원이 섞인 결정적 시나리오 (기존 fixed UUID·reference clock 틀 재사용)
- `PersistedAppSnapshotV2` 도입: `schemaVersion: 2`, `GroupMember` 직렬화. V1 파일은 `legacyVersion` typed outcome → 기존 recovery 화면의 명시적 reset 재사용. migration 없음
- ProfileTab 소속 그룹 표시에 내 role 표기 (최소 UI)

제외:

- role 변경/관리 UI (P0.3 동안 role은 seed 고정)
- organizer 권한 규칙 확장 — Event 권한은 현행 creator 기준 유지, organizer 권한 도입 여부는 별도 결정
- Event/참여 모델 변경 (B~D)

Acceptance/verification:

- V2 round-trip과 deterministic encode가 V1과 같은 규칙으로 고정됨 (golden fixture 갱신)
- V1 fixture 파일 load가 corrupt/미래 버전과 구분되는 legacy 사유로 분류되고 reset 후 V2 seed로 재시작함
- 그룹 invariant 위반(운영진 0명, 중복 멤버)이 typed error로 거부됨
- 기존 App unit·UI 테스트 전체 회귀 통과

### B — 활동 직접 생성 (`feat/activity-direct-creation`)

포함:

- 생성 진입점 분리: `활동 만들기`(시간 확정)와 `일정 만들기`(시간 미정 → 기존 scheduling flow). 모임 탭의 단일 생성 버튼을 두 진입점으로 교체
- 활동 만들기 form: 제목, 날짜/시간 직접 입력, 장소(선택), 그룹 선택 → 즉시 생성. SchedulingEngine을 호출하지 않음
- `Event.location: String?` 추가 (V2 수정, 상세 화면 표시). 빈 문자열은 nil로 정규화
- 시간 검증은 기존 Event 규칙 승계 (미래 시각, `start < end`). 소요시간 기본값으로 종료 시각 초기화 가능
- 이 시점에는 `requiredParticipantIDs`가 아직 존재하므로 활동 만들기는 `{creator}`로 자동 채우고 UI에 노출하지 않음 (C에서 개념 자체 제거)
- 참가자 열거도 현행 계약(그룹 전원 기본)을 유지하되 활동 만들기 form에는 per-person 조정 UI를 노출하지 않음 (D에서 open 모델로 전환)

제외:

- scheduling flow 내부 변경, policy (C), 참여 모델·명단 표시 (D)
- 장소의 지도/검색 연동 (텍스트 한 줄만)

Acceptance/verification:

- 활동 만들기 happy path에서 feasibility/recommendation 계산이 0회 호출되고 repository mutation이 정확히 1회 발생함
- 과거 시각·역전 interval이 typed error로 거부됨
- location이 저장·복원·표시되고 비공개 정보(다른 참가자 일정)가 새 경로로 노출되지 않음
- 기존 scheduling 생성·reschedule UI 테스트 회귀 통과. 두 진입점 각각의 UI happy path 테스트 신설

### C — AttendancePolicy 전환 (`feat/attendance-policy`)

포함:

- `AttendancePolicy` enum: `everyone` / `allOrganizers` / `maximizeAttendance`
- 일정 만들기 form: per-person 3단 picker(`EventParticipantChoice`)를 제거하고 단일 policy picker로 교체. 카피는 `전원 가능한 시간 / 운영진 전원 가능한 시간 / 가장 많이 참여할 수 있는 시간`
- policy → engine required set compile을 app adapter(`EventSchedulingAdapter` 경계)에서 수행. engine 계약·구현·테스트는 변경하지 않음
- `Event`/`EventCreationInput`에서 `requiredParticipantIDs` 제거. `eventHasNoRequiredParticipants`·`creatorNotRequired`·`requiredParticipantNotFound` 등 관련 validation error를 domain·repository·feature에서 제거 (V2 수정)
- reschedule은 원본 일정의 policy를 read-only로 재사용 (기존 "required set read-only" 계약의 policy 버전)
- 추천 결과·no-candidate 카피를 policy 언어로 교체: `필수 참석자 모두 가능` → policy 충족 표현(예: `운영진 5/5 가능`), `필수 참석자가 모두 가능한 시간이 없어요` → 선택한 기준을 만족하는 시간이 없다는 표현. engine의 `requiredParticipantUnavailable`은 표시 계층에서 번역
- `minimumParticipants` 제거 (설계 문서에 없는 개념, validation 전용이었음). 인원 조건 표현은 maximizeAttendance의 추천 표시로 대체
- 테스트: EventCreationTests·EventRepositoryTests·EventBrowsingTests·UI 테스트의 required 시나리오를 policy 시나리오로 교체. engine package 테스트는 무변경 통과가 acceptance

제외:

- SchedulingEngine public API rename (명시적 제외 절 참조)
- 확정 Event에 policy를 durable로 저장 — 조율 기준은 E의 SchedulingSession이 소유하며 확정 Event에는 저장하지 않음

Acceptance/verification:

- 세 policy 각각의 compile 결과가 결정적으로 검증됨: everyone=대상 전원, allOrganizers=대상∩organizer(organizer가 대상에 없으면 no-candidate 아닌 입력 오류로 구분), maximizeAttendance=빈 set
- maximizeAttendance에서 추천이 `availableParticipantCount` 내림차순으로 유지됨 (기존 ranking 회귀 없음)
- `필수 참석` 라벨·문구가 앱 전체에서 제거됨 (UI 테스트 단언 교체)
- policy 변경 시 기존 추천·선택이 무효화되는 기존 revision 규칙 승계

### D — 열린 참여 모델 (`feat/open-participation`)

포함:

- 참여 의미 재정의: `Event.participants`는 초대된 명단이 아니라 **참여 의사를 밝힌 그룹 구성원의 집합**
- `EventCreationInput.participantIDs` 제거. 생성 직후 participants는 `[creator(.attending)]` 하나
- 그룹 구성원 누구나 활동 상세에서 참여 가능: 명단 밖 거부(`currentUserNotParticipant`)를 그룹 멤버십 검사로 대체. `respond`/waitlist 명령·guard 체계 재사용
- 활동 상세 primary action을 `[참여하기] / [참여 취소]` 단일 토글로 교체 (참석/미정/불참 3버튼 제거)
- `AttendanceStatus` 축소: `attending`과 `waitlisted`만 유지. `pending`/`maybe`/`declined`는 신규 경로에서 생성될 수 없으므로 domain에서 제거 (V2 수정). 미참여는 participants 부재로 표현
- 참여 취소는 participants에서 제거로 정규화 (declined 이력을 남기지 않음)
- 시간 변경(reschedule) 시 participants 처리: 참여자 유지, waitlist/offer 정리는 기존 규칙 승계. "전원 pending 리셋" 재투표 규칙과 pending 대상 reminder는 pending 제거와 함께 삭제
- 참가자 명단 표시: 활동 상세에 `참여 N명` + displayName 목록 (기존 catalog lookup 재사용)
- capacity optional화: 정원 없는 활동이 기본. 정원을 명시적으로 설정한 활동에서만 capacity·waitlist·offer UI와 규칙이 동작 (waitlist 서브시스템은 폐기하지 않고 조건화)

제외:

- 다른 구성원 계정으로의 실제 다중 사용자 참여 (로컬 데모에서는 DemoData 시나리오와 테스트로 검증)
- 알림·reminder 대체 기능

Acceptance/verification:

- 그룹 멤버(생성 시 미열거)가 참여하기 → 명단 반영 → 참여 취소 → 명단 제거의 왕복이 동작함
- 그룹 밖 사용자는 typed error로 거부됨
- 정원 없는 활동에서 waitlist 경로가 등장하지 않고, 정원 설정 활동에서 기존 waitlist lifecycle(승인·offer·만료·승급)이 회귀 없이 동작함
- V2 fixture에서 pending/maybe/declined가 제거되고 load 시 잔존 값이 typed corrupt로 거부됨
- 참여/취소가 atomic full-root commit 규칙을 유지함

### E — 조율 중 일정과 그룹 진입점 (`feat/scheduling-sessions`)

포함:

- `SchedulingSession` 도메인 엔티티: `id`, `groupID`, `creatorID`, `title`, `durationMinutes`, 후보 기간 요약(선택한 preset/기간), `AttendancePolicy`, `status`(`coordinating` / `confirmed(eventID:)` / `cancelled`)
- 일정 만들기 flow가 세션을 생성·저장하고, 주최자는 목록에서 재개해 추천 → 확정. 확정 시 Event 생성과 세션 `confirmed` 전환을 한 transaction에서 수행
- transient 계산 상태(materialized ranges, `notBefore`, 추천 결과, availability override, 선택 candidate)는 기존 원칙대로 **저장하지 않음**. 세션은 재개에 필요한 입력 요약만 durable로 가짐
- 그룹 상세 최소 화면: 그룹의 활동 목록 / `[일정 조율 중]` 세션 목록 / 구성원 목록(role 표시). 모임 탭 또는 홈에서 그룹으로 들어가는 진입점 1개 (route case 추가, 기존 navigation 패턴 재사용)
- V2 수정: sessions 레코드 추가. cancelled/confirmed 세션의 표시 정책(목록에서 숨김) 정의

제외:

- 다른 구성원의 조율 참여(가능 시간 제출·투표) — 로컬 단일 사용자 범위를 유지
- 홈 3-섹션 재편(UI/UX Polish), 세션 수정(제목 등 편집은 후속), 정기 시리즈

Acceptance/verification:

- 일정 만들기 → 앱 재실행 → 세션 재개 → 확정 → Event 생성·세션 종결의 수직 흐름이 동작함
- 확정 transaction 실패 시 세션과 Event 어느 쪽도 부분 상태를 남기지 않음
- 조율 중 세션이 그룹 상세에 `[일정 조율 중]`으로 표시되고 확정 후 활동 목록으로 이동함
- Seoul 자정 횡단 시 기존 stale 규칙 승계: 재개 시점에 horizon을 다시 materialize하고 조용히 연장하지 않음

### F — Quality, Documentation & Release Gate (`test/p0-3-release-gate`)

- SchedulingEngine package·App unit·UI 테스트 전체 회귀와 P0.1/P0.2 유지 흐름 확인
- V2 golden fixture 최종 고정과 deterministic encode 재검증 (이 시점 이후 V2 변경은 실제 V3 migration 필요)
- 두 flow 각각의 happy path와 경계(활동: 직접 생성·참여·정원, 일정: policy별 추천·확정)를 gate 사용자 흐름으로 검증
- Dynamic Type, VoiceOver, color-independent 상태, light/dark 확인 (신규 화면 포함)
- 문서 정합: README 첫 문장 제품 정의를 PRODUCT_DIRECTION §1로 교체, roadmap에 P0.3 반영, DESIGN_DECISIONS §2에 P0.3 milestone과 supersede 기록 정리, CONTRIBUTING의 현재 milestone 참조 갱신, P1 후보 목록을 PRODUCT_DIRECTION §11 기준으로 재정리
- 실행하지 않은 검증을 성공으로 기록하지 않고, 발견 결함은 책임 묶음의 작은 fix로 수정 후 관련 gate 재실행

## 묶음별 구현 순서

```text
A 그룹 role·V2 schema
  → B 활동 직접 생성 flow
    → C policy 전환·requiredParticipant 제거
      → D 열린 참여 모델
        → E 조율 중 세션·그룹 진입점
          → F 회귀·문서·완료 판정
```

Schema V2에 최종 반영되어야 하는 durable 의미와 소유 묶음:

- `GroupMember(userID:role:)` — A
- `Event.location` — B
- `requiredParticipantIDs` 제거 — C
- `AttendanceStatus` 축소(attending/waitlisted), capacity optional — D
- `SchedulingSession` 레코드 — E

## 결정 필요 항목 (묶음 시작 전 합의)

각 항목은 담당 묶음 시작 전에 세 core member가 결정하고 DESIGN_DECISIONS에 기록합니다. 계획의 권장안은 다음과 같습니다.

1. **V1 처리** (A): 권장 — migration 없이 legacy typed outcome + 명시적 reset. 대안: V1→V2 자동 변환기(비권장: 배포 전 비용)
2. **organizer 권한 범위** (A): 권장 — P0.3에서는 role을 policy 계산에만 사용하고 조작 권한은 현행 creator 기준 유지
3. **`declined`/`maybe` 제거 폭** (D): 권장 — domain에서 제거. 대안: UI만 숨기고 domain 보존(비권장: V2에 죽은 상태가 남음)
4. **capacity optional의 표현** (D): 권장 — `capacity: Int?` (nil=무제한). 대안: 별도 flag
5. **SchedulingSession의 저장 범위** (E): 권장 — 입력 요약만 durable, 계산 상태는 transient 유지
6. **확정 Event에 policy 보존 여부** (C/E): 권장 — 보존하지 않음 (조율 기준은 세션 소유)

## 검증 기준

현재 CI와 local 기본 명령은 P0.2와 동일하며 PR에 실제 사용한 환경을 기록합니다.

```bash
cd Packages/SchedulingEngine
swift test
cd ../..

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 clean build

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 -only-testing:MoyeobaTests test

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 -only-testing:MoyeobaUITests test
```

최종 gate에서 확인하는 사용자 흐름:

1. 활동 만들기(제목/일시/장소)로 scheduling 없이 활동이 생성되고 그룹 구성원이 참여하기/참여 취소로 명단에 반영됩니다.
2. 활동 상세에서 참여 인원과 이름 명단을 별도 조작 없이 확인합니다.
3. 일정 만들기에서 소요시간·기간·추천 기준(전원/운영진 전원/최대 참석)을 선택해 추천을 받고 확정하면 활동으로 전환됩니다.
4. 확정 전 세션이 그룹 상세에 `[일정 조율 중]`으로 보이고 앱 재실행 후 재개됩니다.
5. 운영진 전원 기준에서 organizer 한 명이 불가능한 시간이 추천에서 제외됩니다.
6. 정원을 설정한 활동에서만 waitlist lifecycle이 동작하고, 정원 없는 활동은 참여하기만으로 완결됩니다.
7. 개인 시간표·Calendar busy·모임별 예외가 반영된 자동 availability 계산이 회귀하지 않습니다.
8. V1 snapshot 파일이 legacy로 분류되어 명시적 reset 후 V2 seed로 재시작하고, V2 상태가 재실행 후 복원됩니다.
9. Event 수정·재조정·취소와 기존 P0.1/P0.2 흐름이 회귀하지 않습니다.
10. 앱 어디에도 사람 단위 "필수 참석" 지정 UI·문구가 남아 있지 않습니다.

## P0.3 완료 판정

P0.3은 PR 수나 파일 수가 아니라 다음 기준으로 판정합니다.

1. **두 flow의 분리:** 시간 확정 활동은 scheduling 없이 만들고 참여하기로 완결되며, 시간 미정 일정만 추천 flow를 통과합니다.
2. **Role/policy 정렬:** 사람에게는 운영진/일반 구성원 role만 있고, 추천 기준은 세 policy 중 하나로 선택되며, 개별 필수 참여자 개념이 domain·UI에서 사라졌습니다.
3. **열린 참여:** 그룹 구성원이면 초대 없이 활동에 참여/취소할 수 있고 명단이 자동 반영됩니다.
4. **조율 중 상태:** 시간 미정 일정이 durable 세션으로 존재해 그룹 안에서 보이고, 확정 시 활동으로 전환됩니다.
5. **재사용 원칙 준수:** SchedulingEngine·persistence·bootstrap·navigation을 재작성하지 않고 정렬했으며, availability 보조 editor 구조가 유지됩니다.
6. **Quality:** 기록된 환경에서 clean build와 package/unit/UI 테스트가 통과하고, README·DESIGN_DECISIONS·CONTRIBUTING이 새 제품 정의·실제 구현과 일치합니다.

P0.3 완료 후에는 PRODUCT_DIRECTION §11의 순서대로 **UI/UX Polish**(홈 3-섹션 재편, 화면 수 축소, 행동 중심 UI)를 진행하고, 그 뒤 P1(실제 그룹 생성/가입, backend, Apple Calendar 확장, 정기 모임, 알림, 초대 링크, 시간표 import)을 재정의합니다.
