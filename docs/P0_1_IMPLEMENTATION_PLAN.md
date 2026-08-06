# Moyeoba P0.1 구현 계획

이 문서는 P0.1을 총 8개의 branch와 Pull Request로 완성하는 실행 계획입니다. 이미 merge된 기반 PR 3개는 유지하고, 남은 구현 책임은 5개의 큰 PR 안에서 작은 작업 단위와 local commit으로 관리합니다.

- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

각 PR은 사용자가 확인할 수 있는 수직 흐름 또는 독립적으로 검증할 수 있는 architecture 변경을 완성합니다. 세부 책임, 포함·제외 범위, invariant, acceptance criteria와 verification은 PR 내부 작업 체크리스트로 유지합니다. 구체적인 Swift 파일 이름과 type 배치는 고정하지 않으며 [파일·폴더 구성 원칙](WORKFLOW.md#파일폴더-구성-원칙) 안에서 agent가 합리적으로 결정합니다. 명세의 type 목록을 파일 목록으로 해석하지 않습니다.

## 실행 원칙

### PR과 commit의 경계

- PR은 독립적으로 build하고 검증할 수 있는 architecture 변경 또는 완성된 작은 vertical slice를 기준으로 나눕니다.
- PR 내부의 각 작업 단위는 가능한 한 별도 local commit으로 남깁니다.
- 한 번의 coding agent 실행은 하나의 명확한 작업 단위와 그 검증을 기본 범위로 삼습니다.
- 같은 화면이나 shared file을 연속으로 수정하고 앞 단계 없이는 검증할 수 없는 작업은 별도 PR로 나누지 않습니다.
- 기능 구현과 그 기능의 unit/integration test는 같은 PR에 포함합니다.
- PR 전체 acceptance criteria와 필수 verification이 충족된 뒤 한 번 push하고 PR을 생성합니다. 중간 공유가 필요할 때만 draft PR을 사용합니다.
- Squash merge를 사용하므로 merge 전에는 작은 commit 경계를 유지하고, `main`에는 완성된 PR 단위로 반영합니다.

### Dependency와 진행

**Hard dependency**는 선행 PR이 merge되지 않으면 다음 PR을 build하거나 구현할 수 없는 기술적 의존성입니다. Dependent branch는 선행 PR이 `main`에 merge된 뒤 최신 `main`에서 생성합니다. Stacked PR은 기본적으로 사용하지 않습니다.

SchedulingEngine과 Domain/Data PR은 서로 다른 파일과 책임을 가지므로 병렬화할 수 있습니다. 이후 App Core Flows와 Event Workflows는 같은 app shell, navigation과 Event Detail을 확장하므로 순서대로 진행합니다. 충돌을 피하려는 목적으로 새로운 coordinator, extension point 또는 미래 feature abstraction을 만들지 않습니다.

## 전체 목록

| PR | Branch | 목표 | Hard dependency | 상태 |
|---|---|---|---|---|
| PR-01 | `docs/collaboration-baseline` | 협업·agent 문서 | 없음 | merge 완료 (`46b3fec`) |
| PR-02 | `chore/xcode-foundation` | Xcode project 기반 | PR-01 | merge 완료 (`0b01e99`) |
| PR-03 | `chore/ci-baseline` | 기본 build/unit CI | PR-02 | merge 완료 (`898d87e`) |
| PR-04 | `feat/scheduling-engine` | Feasibility와 recommendation engine | PR-02 | 예정 |
| PR-05 | `feat/domain-data-environment` | Domain, repository와 composition root | PR-02 | 예정 |
| PR-06 | `feat/app-core-flows` | 4-tab shell, 일정 CRUD와 Event 조회 | PR-05 | 예정 |
| PR-07 | `feat/event-workflows` | Event 생성, 참석·대기와 reminder | PR-04, PR-05, PR-06 | 예정 |
| PR-08 | `test/p0-1-quality-release` | 통합 품질, 문서와 완료 판정 | PR-04~PR-07 | 예정 |

PR 번호는 이 문서의 실행 순서를 나타냅니다. 이미 merge된 PR-01~PR-03의 GitHub 번호와 일치하며, 이후 GitHub 번호 자체를 제품 규칙으로 사용하지 않습니다.

## 완료된 기반 PR

### PR-01 — Collaboration Baseline

- `CONTRIBUTING.md`, `docs/WORKFLOW.md`, Pull Request/Issue template, 구현 계획과 설계 결정 문서를 추가했습니다.
- 경량 GitHub, secret·개인정보, AI-assisted development 규칙과 architecture/domain 변경 기록 방식을 확정했습니다.
- CODEOWNERS, Swift/Xcode 구현과 enterprise 수준 승인 규칙은 포함하지 않았습니다.
- Markdown link, heading과 template 구조를 확인했고 문서 전용 변경이므로 build/test는 생략했습니다.

### PR-02 — Xcode Project Foundation

- `Moyeoba`, `MoyeobaTests`, `MoyeobaUITests`, shared scheme과 version-controlled test plan을 추가했습니다.
- iOS 18.0, iPhone only, portrait, Debug/Release, generated Info.plist와 임시 Bundle ID를 설정했습니다.
- 이후 기능을 위한 placeholder 없이 최소 launch 가능한 app과 launch test를 구성했습니다.
- 실제 Xcode/Swift 설정과 Simulator에서 clean build, unit test와 UI launch test를 확인했습니다.

### PR-03 — CI Baseline

- Shared scheme/test plan을 사용하는 app build와 unit test workflow를 추가했습니다.
- 모든 UI test, coverage, code scanning, signing과 deployment gate는 포함하지 않았습니다.
- CI merge만으로 required check를 강제하지 않으며 활성화 기준은 [WORKFLOW.md](WORKFLOW.md#main-보호와-ci)를 따릅니다.

## PR-04 — SchedulingEngine

- **Branch:** `feat/scheduling-engine`
- **목표:** Timezone과 제품 용어에 독립적인 feasible candidate 계산과 설명 가능한 preference recommendation을 하나의 package 변경으로 완성합니다.
- **Hard dependency:** PR-02
- **병렬 진행:** PR-05와 가능

Package value는 API 책임을 뜻하며 type별 파일을 강제하지 않습니다. Core와 recommendation은 아래 순서의 작은 commit으로 구현하되, recommendation까지 함께 검증된 뒤 하나의 PR로 제출합니다.

### 작업 단위 04-A — Feasibility Core

#### 포함

- Local Swift Package와 package 전용 핵심 input/output value
- Engine-level typed input validation
- `start < end`, duration, 30분 boundary와 slot alignment
- Busy interval validation, 정렬·병합
- 반개구간 overlap, 30분 buffer와 slot 생성
- 필수 참석자 hard constraint와 전체 가능한 후보
- 기본 no-candidate reason과 package unit test

#### 제외

- Preference, avoidance ranking, time ordering, Top 3와 recommendation fact
- App adapter, Asia/Seoul과 제품 preset
- Generic error hierarchy

#### Acceptance criteria

- Package는 app에서 day-scoped된 normalized input을 받습니다.
- Package의 Swift tools version, Swift 6 language mode와 실제 compiler 설정을 별도로 확인하며 app target 설정이 자동 적용된다고 가정하지 않습니다.
- Busy interval은 30분 경계일 필요가 없고 buffer 경계가 정확히 닿으면 충돌하지 않습니다.
- 필수 참석자가 불가능한 후보만 제거합니다.
- 후보 없음은 정상 result이고 잘못된 구조 입력만 throw합니다.
- App domain model에 의존하지 않습니다.

#### Verification

- Package의 tools version, language mode와 실제 compiler 설정 확인
- Busy merge, boundary touch, buffer, invalid interval, duration, no-slot와 required-participant package test

### 작업 단위 04-B — Recommendation

#### 포함

- 복수 avoidance interval과 overlap minutes
- 참석 가능 인원 우선, time-order key와 stable sorting
- 동일 후보의 최초 range 유지
- 기본·이른·늦은 ordering
- 시작 시각 다양성을 적용한 Top 3
- Preference 정렬된 전체 후보와 typed fact

#### 제외

- 식사·출퇴근 용어와 Seoul timezone 변환
- UI, repository, strategy protocol, weight table와 scalar weighted score

#### Acceptance criteria

- 참석 가능 인원 수를 기본 순위로 사용하고 필수 참석자도 count에 포함합니다.
- Avoidance는 후보를 제거하거나 no-candidate 원인을 만들지 않습니다.
- 첫 추천은 최상위 후보이며 60분 시작 차이를 우선하고 부족하면 30분 후보로 보충합니다.
- 전체 가능한 후보는 폐기하지 않습니다.

#### Verification

- Stable tie, 복수 avoidance, early/late, duplicate, Top 3 다양성, 전체 후보 보존과 typed fact package test
- PR 최종 commit에서 SchedulingEngine package 전체 test

## PR-05 — Domain, Data & AppEnvironment

- **Branch:** `feat/domain-data-environment`
- **목표:** P0.1 app domain, deterministic runtime support, 두 InMemory repository와 단일 composition root를 완성합니다.
- **Hard dependency:** PR-02
- **병렬 진행:** PR-04와 가능

Domain, ScheduleRepository와 EventRepository/AppEnvironment를 순서대로 commit합니다. Protocol, 구현, error, fixture와 작은 보조 value를 기계적으로 별도 파일로 만들지 않습니다.

### 작업 단위 05-A — Core Domain & Runtime Support

#### 포함

- `UserProfile`, `Group`, `ScheduleBlock`, `Event`
- `EventParticipant`, `WaitlistEntry`, `AttendanceStatus`
- Immutable DemoCatalog와 verified mock current user
- Asia/Seoul Calendar, Monday-first와 주입 가능한 clock
- Runtime UUID와 deterministic UUID sequence
- Test reference date `2026-03-02 09:00 Asia/Seoul`

#### 제외

- Repository, persistence record, backend DTO와 mapper layer
- `draft`, `unconfirmed`, `selectingTime` 및 미래 model
- 불필요한 MainActor와 기계적인 Sendable 적용

#### Acceptance criteria

- Repository 구현에 필요한 P0.1 domain type이 모두 존재합니다.
- DemoCatalog identity와 개인정보는 명백한 가상 데이터입니다.
- Calendar, reference date와 UUID test 결과가 재현 가능합니다.

#### Verification

- Domain validation, Seoul Calendar, Monday-first, fixed-clock와 deterministic UUID test

### 작업 단위 05-B — ScheduleRepository

#### 포함

- `@MainActor ScheduleRepository`와 일관된 `async throws`
- Mutable InMemory 구현과 snapshot
- 현재 사용자 일정 CRUD와 다른 참가자 busy interval seed
- 입력 validation

#### 제외

- Persistence, publisher, event bus와 AsyncStream
- Artificial delay, random error와 다른 참가자 일정 원문 UI

#### Acceptance criteria

- 현재 사용자만 자기 일정을 mutation할 수 있습니다.
- 다른 참가자에게는 busy interval만 제공합니다.
- Repository instance별 상태가 독립되고 mutation 후 reload한 snapshot에 반영됩니다.
- 앱 재실행 지속성은 없습니다.

#### Verification

- CRUD, invalid interval, 권한, instance 격리와 빈 schedule/누락 participant 구분 test

### 작업 단위 05-C — EventRepository & AppEnvironment

#### 포함

- `@MainActor EventRepository`, Mutable InMemory 구현과 snapshot
- 완성된 Event 생성, attendance와 waitlist mutation
- Creator와 participant local product rule
- AppEnvironment가 두 repository의 단일 instance 소유
- `standard`, `empty`, `capacityFull`, `currentUserWaitlisted`, `noSchedulingCandidates` data fixture

#### 제외

- Draft 저장, 별도 final-time mutation과 기존 Event 시간 수정
- Persistence, backend 보안, reminder 저장과 change feed

#### Acceptance criteria

- `attending`만 정원을 차지하고 자리가 있을 때만 attending으로 변경됩니다.
- 정원 마감은 `capacityFull`, attending 사용자의 불참은 declined입니다.
- 참가자는 자신의 상태만 바꾸고 완성 Event의 actor와 creator가 일치합니다.
- `.waitlisted`와 `WaitlistEntry`가 항상 양방향으로 정확히 하나 대응합니다.
- 대기 신청·취소는 status와 entry를 atomic하게 변경하고 중복 entry와 부분 상태를 금지합니다.
- 대기 신청·취소가 실패하면 mutation 전 repository state가 그대로 유지됩니다.
- Waitlisted 상태에서 attendance를 직접 변경할 수 없습니다.
- AppEnvironment가 repository를 재생성하지 않습니다.

#### Verification

- Capacity, attendance transition, waitlist atomicity/실패 시 state 보존/duplicate/corrupt seed, creator validation과 repository identity test
- PR 최종 commit에서 domain과 repository 전체 test

## PR-06 — App Core Flows

- **Branch:** `feat/app-core-flows`
- **목표:** 실제 data를 사용하는 4-tab shell 위에서 일정 CRUD와 홈·모임 조회/상세 진입을 완성합니다.
- **Hard dependency:** PR-05
- **병렬 진행:** 없음. 같은 shell, navigation과 snapshot을 순차적으로 확장합니다.

아래 세 작업 단위는 app shell과 tab root를 공유합니다. 각 단위를 별도 commit과 관련 test로 검증하되, 폐기할 placeholder나 다음 작업을 위한 빈 화면을 만들지 않습니다.

### 작업 단위 06-A — App Shell & Profile

#### 포함

- 홈·일정·모임·내 정보 tab과 tab별 NavigationStack
- Feature-local route와 AppEnvironment injection
- 홈, 일정, 모임의 실제 최소 snapshot 또는 실제 empty state
- Verified mock profile
- 화면 진입·탭 복귀 reload

#### 제외

- Coming soon, 준비 중, 빈 NavigationStack과 이후 폐기할 View
- 동작하지 않는 CTA, 미래 버튼, global AppRouter, deep link와 event bus

#### Acceptance criteria

- 네 tab이 실제 data 또는 실제 empty state를 표시합니다.
- 같은 AppEnvironment instance를 사용하고 tab 복귀 시 reload합니다.
- 다음 작업 단위가 같은 root를 폐기하지 않고 확장할 수 있습니다.

#### Verification

- App launch, 네 tab 전환, standard/empty fixture, navigation 독립성과 profile 표시 확인

### 작업 단위 06-B — Schedule CRUD

#### 포함

- 일정 목록 확장, 등록·수정·삭제와 입력 validation
- 여러 화면 상태와 repository action을 조정하는 stateful flow의 `@Observable` model
- 화면 진입·탭 복귀·mutation 후 reload
- Empty/error state

#### 제외

- View/subview별 model, OCR, 자연어 입력과 다른 참가자 일정 UI
- Persistence와 artificial loading delay

#### Acceptance criteria

- 현재 사용자 일정만 편집하고 mutation 뒤 snapshot을 reload합니다.
- 잘못된 시간 범위를 저장하지 않습니다.
- 기존 tab root를 폐기하지 않고 확장합니다.

#### Verification

- Feature model, repository integration, CRUD UI smoke와 empty/error test

### 작업 단위 06-C — Home & Event Browsing

#### 포함

- 현재 월, Monday-first 주간 날짜 selector와 날짜별 Event card
- 예정 Event 목록과 실제 Event Detail root
- 현재 attendance/creator 상태 읽기 표시
- Feature-local navigation과 진입·탭 복귀 reload

#### 제외

- Attendance/waitlist mutation, reminder와 Event 생성·수정
- 다른 참가자 시간표 원문
- 화면마다 기계적으로 분리한 feature model

#### Acceptance criteria

- 선택 날짜에 맞는 Event를 표시합니다.
- 홈과 모임 tab이 같은 repository instance의 snapshot을 읽습니다.
- Detail root가 PR-07에서 폐기 없이 확장 가능합니다.
- 다른 참가자는 가능 여부 외 시간표 정보를 노출하지 않습니다.

#### Verification

- Date filtering, Seoul calendar boundary, 홈/모임→상세 UI와 empty fixture test
- PR 최종 commit에서 clean app build와 관련 unit/UI smoke test

## PR-07 — Complete Event Workflows

- **Branch:** `feat/event-workflows`
- **목표:** Event 생성부터 조회, 자신의 참석·대기 상태 변경과 creator reminder preview까지 하나의 완성된 vertical flow로 연결합니다.
- **Hard dependency:** PR-04, PR-05, PR-06
- **병렬 진행:** 없음. Event Detail, navigation과 repository reload를 공유하므로 순차적으로 통합합니다.

생성 logic, 생성 UI, Detail action과 reminder를 각각 작은 commit으로 구현합니다. 각 commit은 관련 test를 포함하고, PR 최종 상태에서는 기존 일정 CRUD와 Event 조회 기능도 함께 보존되어야 합니다.

### 작업 단위 07-A — Event Creation Logic

Scheduling adapter는 작은 변환 함수와 typed error로 구성합니다. Mapper protocol/class, strategy와 generic error hierarchy를 만들지 않습니다.

#### 포함

- Feature-local draft와 form validation
- App-layer Scheduling adapter와 Asia/Seoul Calendar
- Candidate range same-Seoul-date 및 자정 초과 검증
- 식사·출퇴근 preset의 절대 interval 변환과 주말 commute 제외
- Seoul local-minute 생성
- App `EventCreationInputError`와 package `SchedulingInputError` 구분
- Top 3, 전체 후보와 no-candidate state
- 최종 후보 선택 뒤 완성 Event 한 번 생성

#### 제외

- SwiftUI form, draft repository mutation와 Event lifecycle status
- 별도 final-time mutation, saved preference, AI와 Event 시간 수정

#### Acceptance criteria

- 최종 시간 선택 전 repository mutation이 없습니다.
- Flow 중단 시 repository가 변하지 않고 최종 선택 후 Event를 한 번만 생성합니다.
- `minimumParticipants`는 표시·validation에만 사용합니다.
- Preference는 후보를 제거하지 않습니다.
- Candidate와 Event는 Seoul 자정을 넘지 않습니다.

#### Verification

- Feature model, mutation count, abandoned draft, same-date/cross-midnight, weekday/weekend preset, local-minute와 error-boundary test

### 작업 단위 07-B — Event Creation UI

#### 포함

- 생성 form과 Group/참가자 선택
- Candidate range, duration, 인원과 preference 두 축 UI
- Top 3, 전체 가능한 시간과 typed fact의 한국어 표현
- 후보 없음·수정 안내, 최종 선택과 생성 후 reload

#### 제외

- 반복 모임, 자연어·AI 생성과 saved preference
- Draft 저장과 Event 수정·취소
- View, route와 작은 state의 기계적인 파일 분리

#### Acceptance criteria

- 최종 시간 전 Event가 목록에 없고 생성 후 홈·모임에 나타납니다.
- Top 3와 전체 후보에 접근할 수 있습니다.
- 후보 없음에서 임의 후보를 만들지 않습니다.
- 기존 tab root를 폐기하지 않습니다.

#### Verification

- 생성 수직 흐름, no-candidate, 전체 후보, repository count와 reload UI test

### 작업 단위 07-C — Attendance & Waitlist

#### 포함

- Pending/attending/declined/maybe 응답
- Capacity와 capacity-full 결과, waitlist CTA
- 대기 신청·취소와 mutation 후 reload
- Waitlisted 직접 attendance 변경 차단

#### 제외

- 운영자 승인, 순차 초대, 만료, 자동 승급과 substitute
- 다른 참가자 상태 변경
- View와 작은 state의 기계적인 파일 분리

#### Acceptance criteria

- 자리가 없으면 attending으로 변경하지 않고 대기 CTA를 표시합니다.
- 대기 신청·취소가 entry와 status를 atomic하게 변경합니다.
- `waitlisted → 대기 취소 → pending → attendance 응답`만 허용합니다.
- Attending에서 불참하면 declined입니다.

#### Verification

- Feature model, capacity-full, waitlist 신청·취소, waitlisted 차단, 소유권과 reload test

### 작업 단위 07-D — Reminder Flow

ReminderTemplate은 독립 test 가치가 있는 순수 logic이지만 별도 파일은 의무가 아닙니다.

#### 포함

- Creator-only 진입과 pending 대상 filtering
- 대상 선택, ReminderTemplate, preview
- Feature-local transient mock success와 flow 종료 reset

#### 제외

- Attending/declined/maybe/waitlisted 대상
- NotificationService, 실제 알림, delivery history, repository mutation과 AI

#### Acceptance criteria

- Creator만 사용하고 pending 외 상태는 대상에 없습니다.
- Template 결과가 deterministic입니다.
- Mock 성공이 repository를 변경하지 않고 flow 종료 시 초기화됩니다.

#### Verification

- Template, target filtering, creator 권한, preview, reset과 repository 불변 test
- PR 최종 commit에서 Event 생성→목록 reload→상세→참석/대기→reminder preview 수직 흐름
- Clean app build, SchedulingEngine package test, 관련 unit test와 핵심 UI test

## PR-08 — P0.1 Quality & Release Gate

- **Branch:** `test/p0-1-quality-release`
- **목표:** 기능을 확장하지 않고 전체 수직 흐름과 상태 품질을 보완한 뒤 문서와 실제 검증 근거로 P0.1 완료 여부를 판정합니다.
- **Hard dependency:** PR-04~PR-07
- **병렬 진행:** 불가

Test와 stub은 behavior와 공유 setup을 기준으로 묶습니다. Production type별 test 파일이나 stub별 파일을 만들지 않습니다. Test helper는 여러 suite에서 같은 의미로 공유되고 이해 가능성을 높일 때만 추출합니다.

검증 중 발견한 범위 내 작은 결함은 이 PR 안에서 원인별 별도 commit으로 수정하고 관련 test를 함께 추가합니다. 새로운 기능, 큰 production 변경 또는 architecture 변경이 필요하면 별도 Issue/PR로 분리하고 이 branch는 최신 `main`을 반영한 뒤 전체 gate를 다시 실행합니다.

### 작업 단위 08-A — Quality Completion

#### 포함

- 핵심 UI/integration test
- `repositoryError` test stub과 필요한 `#if DEBUG` Preview stub
- Loading, empty, error와 light/dark 상태
- 접근성 label, Dynamic Type와 주요 interaction 확인
- Data fixture와 behavior stub 경계 확인
- 전체 test plan 실행 준비와 결함 기록

#### 제외

- 새로운 기능과 P0.2/P1 범위
- 범위가 큰 production 수정와 architecture 변경
- Artificial delay와 runtime random error
- Test-only abstraction의 production target 추가

#### Acceptance criteria

- 핵심 흐름이 독립적으로 재현됩니다.
- Test stub은 test target, 필요한 Preview stub은 `#if DEBUG`에만 있습니다.
- Runtime에 random error와 delay가 없습니다.
- 범위 내 작은 결함은 원인과 test가 드러나는 별도 commit으로 수정됩니다.
- 별도 PR이 필요한 큰 결함은 merge 후 Quality branch를 최신 `main`으로 갱신하고 재검증합니다.

#### Verification

- Schedule CRUD, home/detail, Event creation, attendance/waitlist와 reminder UI test
- Empty/error, light/dark, 접근성과 Dynamic Type 확인
- MoyeobaTests와 MoyeobaUITests 실행 및 결과 기록

### 작업 단위 08-B — Documentation & Gate

#### 포함

- README, architecture overview, feature roadmap와 known limitations
- P0.1 Definition of Done 결과
- 재실행 시 seed 초기화와 reminder mock 성공 명시
- 인증, AI, OCR, backend와 push 미구현 명시
- 최종 commit 기준의 실제 Xcode/Simulator 환경과 clean build/test 결과
- 미완료 사항의 P0.2/P1 후속 Issue 분리

#### 제외

- 제품 기능과 architecture 변경
- 검증하지 않은 성공 기록
- P0.2/P1 구현

#### Acceptance criteria

- 기능 목록과 완료 조건이 분리됩니다.
- Clean build, 핵심 unit/UI test와 수직 흐름 완주 여부를 기록합니다.
- Known limitations와 README가 일치합니다.
- 실행하지 않은 검증을 성공으로 표시하지 않습니다.

#### Verification

- 최종 commit과 실제 Xcode/Simulator 환경 기록
- 최종 clean app build
- SchedulingEngine package test, MoyeobaTests와 합의된 핵심 MoyeobaUITests
- Shared test plan 결과와 문서 link 확인

## P0.1 완료 판정

P0.1은 기능 파일 수, commit 수나 PR 개수가 아니라 다음 세 기준으로 판정합니다.

1. **Clean build:** 합의된 Xcode/Simulator 환경에서 Moyeoba가 clean build됩니다.
2. **핵심 test:** SchedulingEngine, domain/repository와 핵심 UI test가 통과합니다.
3. **수직 흐름:** 일정 CRUD, Event 생성과 추천, 홈·목록 reload, attendance/waitlist와 reminder preview 흐름을 완주할 수 있습니다.

완료 과정에서 발견된 범위 내 작은 결함은 PR-08의 별도 commit으로 처리합니다. 큰 architecture 변경이 필요한 결함은 별도 PR로 처리한 뒤 전체 gate를 다시 실행합니다. P0.2와 P1 기능을 완료 조건을 이유로 앞당기지 않습니다.
