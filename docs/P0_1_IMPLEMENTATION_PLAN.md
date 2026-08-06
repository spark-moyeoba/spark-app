# Moyeoba P0.1 구현 계획

이 문서는 P0.1을 coding agent가 한 번에 과도하게 확장하지 않도록 17개의 branch와 Pull Request로 나눈 실행 계획입니다.

- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

각 PR은 책임, 포함·제외 범위, invariant, acceptance criteria와 verification을 고정합니다. 구체적인 Swift 파일 이름과 type 배치는 고정하지 않으며 [파일·폴더 구성 원칙](WORKFLOW.md#파일폴더-구성-원칙) 안에서 agent가 합리적으로 결정합니다. 명세의 type 목록을 파일 목록으로 해석하지 않습니다.

## Dependency와 실행 원칙

**Hard dependency**는 선행 PR이 merge되지 않으면 다음 PR을 build하거나 구현할 수 없는 기술적 의존성입니다.

**권장 실행 순서**는 한 명의 agent가 충돌을 줄이며 순차적으로 진행할 merge 순서입니다. Hard dependency가 없는 작업은 여러 팀원이 병렬로 진행할 수 있습니다.

Dependent branch는 선행 PR이 `main`에 merge된 뒤 최신 `main`에서 생성합니다. Stacked PR은 기본적으로 사용하지 않습니다. CI Baseline은 대부분의 구현 PR에 기술적 hard dependency가 아니지만 이후 변경을 일찍 검증하기 위해 앞에 배치합니다.

## 전체 목록

| PR | Branch | 목표 | Hard dependency | 권장 순서 | 병렬 진행 |
|---|---|---|---|---:|---|
| PR-00 | `docs/collaboration-baseline` | 협업·agent 문서 | 없음 | 1 | 불가 |
| PR-01 | `chore/xcode-foundation` | Xcode project 기반 | PR-00 | 2 | 불가 |
| PR-02 | `chore/ci-baseline` | 기본 build/unit CI | PR-01 | 3 | PR-03, PR-05와 가능 |
| PR-03 | `feat/scheduling-engine-core` | Feasibility engine | PR-01 | 4 | PR-02, PR-05와 가능 |
| PR-04 | `feat/scheduling-recommendation` | Preference와 추천 | PR-03 | 5 | Domain/Data 계열과 가능 |
| PR-05 | `feat/core-domain` | Domain과 runtime support | PR-01 | 6 | PR-02, Engine 계열과 가능 |
| PR-06 | `feat/schedule-repository` | InMemory schedule source of truth | PR-05 | 7 | Engine 계열과 가능 |
| PR-07 | `feat/event-repository-environment` | Event invariant와 composition root | PR-05, PR-06 | 8 | Engine 계열과 가능 |
| PR-08 | `feat/app-shell-profile` | 실제 snapshot 기반 4-tab shell | PR-07 | 9 | PR-11과 조건부 가능 |
| PR-09 | `feat/schedule-crud` | 일정 CRUD 수직 흐름 | PR-06, PR-08 | 10 | PR-10, PR-11과 가능 |
| PR-10 | `feat/event-browsing` | 홈·모임 조회와 상세 | PR-07, PR-08 | 11 | PR-09, PR-11과 가능 |
| PR-11 | `feat/event-creation-logic` | 생성 validation과 adapter | PR-04, PR-06, PR-07 | 12 | PR-08~PR-10과 조건부 가능 |
| PR-12 | `feat/event-creation-ui` | 완전한 모임 생성 UI | PR-08, PR-10, PR-11 | 13 | PR-13, PR-14와 조건부 가능 |
| PR-13 | `feat/attendance-waitlist` | 참석·대기 수직 흐름 | PR-07, PR-10 | 14 | PR-11, PR-14와 조건부 가능 |
| PR-14 | `feat/reminder-flow` | Reminder preview와 mock 성공 | PR-07, PR-10 | 15 | PR-11, PR-13과 조건부 가능 |
| PR-15 | `test/p0-1-quality-completion` | 수직 흐름과 상태 품질 | 모든 기능 PR | 16 | 불가 |
| PR-16 | `docs/p0-1-documentation-gate` | 문서와 완료 판정 | PR-15 | 17 | 불가 |

PR-01 이후 CI, SchedulingEngine, Domain/Data 작업은 기술적으로 분리할 수 있습니다. PR-08 이후 PR-09, PR-10과 PR-11도 조건이 충족되면 병렬화할 수 있습니다. PR-12~PR-14는 병렬 구현할 수 있지만 Event Detail shared file의 integration과 merge는 순차적으로 진행합니다. 먼저 merge된 변경이 있으면 다음 branch는 최신 `main`을 반영하고 기존 Detail 기능이 보존되는지 함께 검증하며, 충돌을 피하려는 목적으로 새로운 coordinator, extension point 또는 미래 feature abstraction을 만들지 않습니다.

## PR-00 — Collaboration Baseline

- **Branch:** `docs/collaboration-baseline`
- **목표:** 구현 전에 경량 협업, 파일 구성과 agent 실행 기준을 확정합니다.
- **Hard dependency:** 없음
- **권장 순서:** 1
- **병렬 진행:** 최초 기준이므로 불가

### 포함

- `CONTRIBUTING.md`
- `docs/WORKFLOW.md`
- Pull Request template과 Issue template
- 이 구현 계획과 설계 결정 문서
- 경량 GitHub, secret·개인정보, AI-assisted development 규칙
- Architecture와 domain 변경 기록 방식

### 제외

- CODEOWNERS
- Swift, Xcode project, CI와 제품 구현
- Enterprise 수준 승인·review 규칙

### Acceptance criteria

- Issue가 필요한 작업과 생략 가능한 작업이 구분됩니다.
- `main`은 PR을 통해 변경하고 review는 필요에 따라 요청한다고 명시합니다.
- 한 agent 실행은 branch 하나와 PR 목표 하나만 담당합니다.
- 파일 수 hard limit와 type별 파일 강제가 없습니다.
- 문서 사이에 승인, verification과 CODEOWNERS 규칙 충돌이 없습니다.

### 필수 verification

- Markdown link, heading과 template 구조 확인
- Build/test는 `N/A`와 이유 기록

## PR-01 — Xcode Project Foundation

- **Branch:** `chore/xcode-foundation`
- **목표:** 이후 PR이 build/test할 수 있는 native Xcode 기반을 만듭니다.
- **Hard dependency:** PR-00
- **권장 순서:** 2
- **병렬 진행:** 불가

### 포함

- `Moyeoba`, `MoyeobaTests`, `MoyeobaUITests`
- Shared `Moyeoba` scheme과 version-controlled test plan
- iOS 18.0, iPhone only, portrait, Debug/Release
- Generated Info.plist와 임시 Bundle ID `io.github.spark-moyeoba.moyeoba`
- 최소 launch 가능한 app과 launch test
- 실제 Xcode, Swift compiler, app/test target build setting과 Simulator 환경 확인

### 제외

- 4-tab 제품 UI, domain, repository와 feature 구현
- 외부 dependency, 미래 capability와 signing team 고정
- 이후 PR을 위한 빈 feature folder와 placeholder Swift 파일
- 확인되지 않은 project setting과 임의 compiler flag

### Acceptance criteria

- 세 target과 shared scheme/test plan이 version control에 포함됩니다.
- Swift 6 language mode와 Strict Concurrency Complete를 확인합니다.
- Default Actor Isolation은 nonisolated이며 Approachable Concurrency의 실제 지원 여부와 setting 이름을 확인합니다.
- 목표 Swift 6.3.x가 환경에서 지원되지 않으면 임의로 완화하지 않고 결과를 보고합니다.

### 필수 verification

- Clean simulator build, unit test와 UI launch test
- Xcode version/build, Swift compiler, app/test target build setting과 Simulator model/OS 기록

## PR-02 — CI Baseline

- **Branch:** `chore/ci-baseline`
- **목표:** Shared scheme/test plan을 사용하는 기본 build와 unit test CI를 추가합니다.
- **Hard dependency:** PR-01
- **권장 순서:** 3
- **병렬 진행:** PR-03, PR-05와 가능

### 포함

- PR용 app build와 unit test workflow
- 사용한 Xcode 환경 명시

### 제외

- 모든 UI test, coverage, code scanning, signed commit, deployment와 TestFlight gate

### Acceptance criteria

- 실제 PR에서 workflow가 성공합니다.
- Local과 CI toolchain 차이를 기록합니다.
- CI Baseline merge만으로 required check를 활성화하지 않으며, 활성화 기준은 [WORKFLOW.md](WORKFLOW.md#main-보호와-ci)를 따릅니다.

### 필수 verification

- CI 실제 실행 결과와 log의 secret·개인정보 확인

## PR-03 — SchedulingEngine Core

- **Branch:** `feat/scheduling-engine-core`
- **목표:** Timezone과 제품 용어에 독립적인 feasibility engine을 만듭니다.
- **Hard dependency:** PR-01
- **권장 순서:** 4
- **병렬 진행:** PR-02, PR-05와 가능

Package value는 API 책임을 뜻하며 type별 파일을 강제하지 않습니다. Recommendation용 빈 type이나 파일을 미리 만들지 않습니다.

### 포함

- Local Swift Package와 package 전용 핵심 input/output value
- Engine-level typed input validation
- `start < end`, duration, 30분 boundary와 slot alignment
- Busy interval validation, 정렬·병합
- 반개구간 overlap, 30분 buffer, slot 생성
- 필수 참석자 hard constraint와 전체 가능한 후보
- 기본 no-candidate reason과 package unit test

### 제외

- Preference, avoidance ranking, time ordering, Top 3와 recommendation fact
- App adapter, Asia/Seoul과 제품 preset
- Generic error hierarchy

### Acceptance criteria

- Package는 app에서 day-scoped된 normalized input을 받습니다.
- Package의 Swift tools version, Swift 6 language mode와 실제 compiler 설정을 별도로 확인하며 app target 설정이 자동 적용된다고 가정하지 않습니다.
- Busy interval은 30분 경계일 필요가 없고 buffer 경계가 정확히 닿으면 충돌하지 않습니다.
- 필수 참석자가 불가능한 후보만 제거합니다.
- 후보 없음은 정상 result이고 잘못된 구조 입력만 throw합니다.
- App domain model에 의존하지 않습니다.

### 필수 verification

- Package의 tools version, language mode와 실제 compiler 설정 확인
- Package test
- Busy merge, boundary touch, buffer, invalid interval, duration, no-slot와 required-participant test

## PR-04 — SchedulingEngine Recommendation

- **Branch:** `feat/scheduling-recommendation`
- **목표:** Feasible candidate 전체를 보존하면서 preference에 따라 설명 가능하게 재정렬합니다.
- **Hard dependency:** PR-03
- **권장 순서:** 5
- **병렬 진행:** Domain/Data 계열과 가능

### 포함

- 복수 avoidance interval과 overlap minutes
- 참석 가능 인원 우선, time-order key와 stable sorting
- 동일 후보의 최초 range 유지
- 기본·이른·늦은 ordering
- 시작 시각 다양성을 적용한 Top 3
- Preference 정렬된 전체 후보와 typed fact

### 제외

- 식사·출퇴근 용어와 Seoul timezone 변환
- UI, repository, strategy protocol, weight table와 scalar weighted score

### Acceptance criteria

- 참석 가능 인원 수를 기본 순위로 사용하고 필수 참석자도 count에 포함합니다.
- Avoidance는 후보를 제거하거나 no-candidate 원인을 만들지 않습니다.
- 첫 추천은 최상위 후보이며 60분 시작 차이를 우선하고 부족하면 30분 후보로 보충합니다.
- 전체 가능한 후보는 폐기하지 않습니다.

### 필수 verification

- Stable tie, 복수 avoidance, early/late, duplicate, Top 3 다양성, 전체 후보 보존과 typed fact test

## PR-05 — Core Domain & Runtime Support

- **Branch:** `feat/core-domain`
- **목표:** P0.1에서 실제 사용하는 app domain과 deterministic runtime support를 정의합니다.
- **Hard dependency:** PR-01
- **권장 순서:** 6
- **병렬 진행:** PR-02, Engine 계열과 가능

아래 type은 domain 책임 목록이며 파일 목록이 아닙니다. 하나의 domain 개념을 구성하는 작은 보조 value는 탐색성을 유지하는 범위에서 함께 둘 수 있습니다.

### 포함

- `UserProfile`, `Group`, `ScheduleBlock`, `Event`
- `EventParticipant`, `WaitlistEntry`, `AttendanceStatus`
- Immutable DemoCatalog와 verified mock current user
- Asia/Seoul Calendar, Monday-first와 주입 가능한 clock
- Runtime UUID와 deterministic UUID sequence
- Test reference date `2026-03-02 09:00 Asia/Seoul`

### 제외

- Repository, persistence record, backend DTO와 mapper layer
- `draft`, `unconfirmed`, `selectingTime` 및 미래 model
- 불필요한 MainActor와 기계적인 Sendable 적용

### Acceptance criteria

- Repository PR 전에 필요한 domain type이 모두 존재합니다.
- DemoCatalog identity와 개인정보는 명백한 가상 데이터입니다.
- Calendar, reference date와 UUID test 결과가 재현 가능합니다.

### 필수 verification

- Domain validation, Seoul Calendar, Monday-first, fixed-clock와 deterministic UUID test

## PR-06 — ScheduleRepository

- **Branch:** `feat/schedule-repository`
- **목표:** 현재 사용자 일정과 다른 참가자 busy interval의 InMemory source of truth를 만듭니다.
- **Hard dependency:** PR-05
- **권장 순서:** 7
- **병렬 진행:** Engine 계열과 가능

Protocol, 구현, error와 fixture를 각각 별도 파일로 만들 필요는 없으며 fixture별 repository나 seed layer를 만들지 않습니다.

### 포함

- `@MainActor ScheduleRepository`와 일관된 `async throws`
- Mutable InMemory 구현과 snapshot
- 현재 사용자 일정 CRUD와 다른 참가자 busy interval seed
- 입력 validation

### 제외

- Persistence, publisher, event bus, AsyncStream
- Artificial delay, random error와 다른 참가자 일정 원문 UI

### Acceptance criteria

- 현재 사용자만 자기 일정을 mutation할 수 있습니다.
- 다른 참가자에게는 busy interval만 제공합니다.
- Repository instance별 상태가 독립되고 mutation 후 reload한 snapshot에 반영됩니다.
- 앱 재실행 지속성은 없습니다.

### 필수 verification

- CRUD, invalid interval, 권한, instance 격리와 빈 schedule/누락 participant 구분 test

## PR-07 — EventRepository & AppEnvironment

- **Branch:** `feat/event-repository-environment`
- **목표:** Event 상태 변화와 두 repository의 단일 composition root를 만듭니다.
- **Hard dependency:** PR-05, PR-06
- **권장 순서:** 8
- **병렬 진행:** Engine 계열과 가능

Data fixture 이름은 scenario 책임이며 fixture별 파일을 요구하지 않습니다.

### 포함

- `@MainActor EventRepository`, Mutable InMemory 구현과 snapshot
- 완성된 Event 생성, attendance와 waitlist mutation
- Creator와 participant local product rule
- AppEnvironment가 두 repository의 단일 instance 소유
- `standard`, `empty`, `capacityFull`, `currentUserWaitlisted`, `noSchedulingCandidates` data fixture

### 제외

- Draft 저장, 별도 final-time mutation과 기존 Event 시간 수정
- Persistence, backend 보안, reminder 저장과 change feed

### Acceptance criteria

- `attending`만 정원을 차지하고 자리가 있을 때만 attending으로 변경됩니다.
- 정원 마감은 `capacityFull`, attending 사용자의 불참은 declined입니다.
- 참가자는 자신의 상태만 바꾸고 완성 Event의 actor와 creator가 일치합니다.
- `.waitlisted`와 `WaitlistEntry`가 항상 양방향으로 정확히 하나 대응합니다.
- 대기 신청·취소는 status와 entry를 atomic하게 변경하고 중복 entry와 부분 상태를 금지합니다.
- 대기 신청·취소가 실패하면 mutation 전 repository state가 그대로 유지됩니다.
- Waitlisted 상태에서 attendance를 직접 변경할 수 없습니다.
- AppEnvironment가 repository를 재생성하지 않습니다.

### 필수 verification

- Capacity, attendance transition, waitlist atomicity/실패 시 state 보존/duplicate/corrupt seed, creator validation과 repository identity test

## PR-08 — App Shell & Profile

- **Branch:** `feat/app-shell-profile`
- **목표:** 폐기할 placeholder 없이 실제 snapshot을 표시하는 4-tab shell을 만듭니다.
- **Hard dependency:** PR-07
- **권장 순서:** 9
- **병렬 진행:** PR-11과 조건부 가능

Tab root는 지속되는 책임 경계입니다. 작은 root, route와 state는 합리적으로 함께 둘 수 있으며 네 tab이 반드시 네 파일이라는 의미가 아닙니다.

### 포함

- 홈·일정·모임·내 정보 tab과 tab별 NavigationStack
- Feature-local route와 AppEnvironment injection
- 홈, 일정, 모임의 실제 최소 snapshot 또는 실제 empty state
- Verified mock profile
- 화면 진입·탭 복귀 reload

### 제외

- Coming soon, 준비 중, 빈 NavigationStack과 이후 폐기할 View
- 동작하지 않는 CTA, 미래 버튼, global AppRouter, deep link와 event bus

### Acceptance criteria

- 네 tab이 실제 data 또는 실제 empty state를 표시합니다.
- 같은 AppEnvironment instance를 사용하고 tab 복귀 시 reload합니다.
- 이후 PR이 같은 root를 폐기하지 않고 확장할 수 있습니다.

### 필수 verification

- App launch, 네 tab 전환, standard/empty fixture, navigation 독립성과 profile 표시 확인

## PR-09 — Schedule CRUD

- **Branch:** `feat/schedule-crud`
- **목표:** 일정 탭에서 직접 일정 등록·수정·삭제를 완료합니다.
- **Hard dependency:** PR-06, PR-08
- **권장 순서:** 10
- **병렬 진행:** PR-10, PR-11과 가능

### 포함

- 일정 목록 확장, 등록·수정·삭제와 입력 validation
- 여러 화면 상태와 repository action을 조정하는 stateful flow의 `@Observable` model
- 화면 진입·탭 복귀·mutation 후 reload
- Empty/error state

### 제외

- View/subview별 model, OCR, 자연어 입력, 다른 참가자 일정 UI
- Persistence와 artificial loading delay

### Acceptance criteria

- 현재 사용자 일정만 편집하고 mutation 뒤 snapshot을 reload합니다.
- 잘못된 시간 범위를 저장하지 않습니다.
- 기존 tab root를 폐기하지 않고 확장합니다.

### 필수 verification

- Feature model, repository integration, CRUD UI smoke와 empty/error test

## PR-10 — Home & Event Browsing

- **Branch:** `feat/event-browsing`
- **목표:** 홈과 모임 탭에서 Event를 조회하고 실제 상세 화면으로 진입합니다.
- **Hard dependency:** PR-07, PR-08
- **권장 순서:** 11
- **병렬 진행:** PR-09, PR-11과 가능

### 포함

- 현재 월, Monday-first 주간 날짜 selector와 날짜별 Event card
- 예정 Event 목록과 실제 Event Detail root
- 현재 attendance/creator 상태 읽기 표시
- Feature-local navigation과 진입·탭 복귀 reload

### 제외

- Attendance/waitlist mutation, reminder와 Event 생성·수정
- 다른 참가자 시간표 원문
- 화면마다 기계적으로 분리한 feature model

### Acceptance criteria

- 선택 날짜에 맞는 Event를 표시합니다.
- 홈과 모임 탭이 같은 repository instance의 snapshot을 읽습니다.
- Detail root가 후속 PR에서 폐기 없이 확장 가능합니다.
- 다른 참가자는 가능 여부 외 시간표 정보를 노출하지 않습니다.

### 필수 verification

- Date filtering, Seoul calendar boundary, 홈/모임→상세 UI와 empty fixture test

## PR-11 — Event Creation Logic

- **Branch:** `feat/event-creation-logic`
- **목표:** Repository에 draft를 저장하지 않는 생성·추천 logic을 완성합니다.
- **Hard dependency:** PR-04, PR-06, PR-07
- **권장 순서:** 12
- **병렬 진행:** PR-08~PR-10과 조건부 가능

Scheduling adapter는 작은 변환 함수와 typed error로 구성합니다. Mapper protocol/class, strategy와 generic error hierarchy를 만들지 않습니다.

### 포함

- Feature-local draft와 form validation
- App-layer Scheduling adapter와 Asia/Seoul Calendar
- Candidate range same-Seoul-date 및 자정 초과 검증
- 식사·출퇴근 preset의 절대 interval 변환과 주말 commute 제외
- Seoul local-minute 생성
- App `EventCreationInputError`와 package `SchedulingInputError` 구분
- Top 3, 전체 후보와 no-candidate state
- 최종 후보 선택 뒤 완성 Event 한 번 생성

### 제외

- SwiftUI form, draft repository mutation와 Event lifecycle status
- 별도 final-time mutation, saved preference, AI와 Event 시간 수정

### Acceptance criteria

- 최종 시간 선택 전 repository mutation이 없습니다.
- Flow 중단 시 repository가 변하지 않고 최종 선택 후 Event를 한 번만 생성합니다.
- `minimumParticipants`는 표시·validation에만 사용합니다.
- Preference는 후보를 제거하지 않습니다.
- Candidate와 Event는 Seoul 자정을 넘지 않습니다.

### 필수 verification

- Feature model, mutation count, abandoned draft, same-date/cross-midnight, weekday/weekend preset, local-minute와 error-boundary test

## PR-12 — Event Creation UI

- **Branch:** `feat/event-creation-ui`
- **목표:** 모임 생성 진입부터 최종 저장까지 완전한 사용자 흐름을 제공합니다.
- **Hard dependency:** PR-08, PR-10, PR-11
- **권장 순서:** 13
- **병렬 진행:** PR-13, PR-14와 조건부 가능

### 포함

- 생성 form과 Group/참가자 선택
- Candidate range, duration, 인원과 preference 두 축 UI
- Top 3, 전체 가능한 시간과 typed fact의 한국어 표현
- 후보 없음·수정 안내, 최종 선택과 생성 후 reload

### 제외

- 반복 모임, 자연어·AI 생성, saved preference
- Draft 저장과 Event 수정·취소
- View, route와 작은 state의 기계적인 파일 분리

### Acceptance criteria

- 최종 시간 전 Event가 목록에 없고 생성 후 홈·모임에 나타납니다.
- Top 3와 전체 후보에 접근할 수 있습니다.
- 후보 없음에서 임의 후보를 만들지 않습니다.
- 기존 tab root를 폐기하지 않습니다.

### 필수 verification

- 생성 수직 흐름, no-candidate, 전체 후보, repository count와 reload UI test

## PR-13 — Attendance & Waitlist

- **Branch:** `feat/attendance-waitlist`
- **목표:** Event Detail에서 자신의 참석과 대기 상태를 변경합니다.
- **Hard dependency:** PR-07, PR-10
- **권장 순서:** 14
- **병렬 진행:** PR-11, PR-14와 조건부 가능

### 포함

- Pending/attending/declined/maybe 응답
- Capacity와 capacity-full 결과, waitlist CTA
- 대기 신청·취소와 mutation 후 reload
- Waitlisted 직접 attendance 변경 차단

### 제외

- 운영자 승인, 순차 초대, 만료, 자동 승급과 substitute
- 다른 참가자 상태 변경
- View와 작은 state의 기계적인 파일 분리

### Acceptance criteria

- 자리가 없으면 attending으로 변경하지 않고 대기 CTA를 표시합니다.
- 대기 신청·취소가 entry와 status를 atomic하게 변경합니다.
- `waitlisted → 대기 취소 → pending → attendance 응답`만 허용합니다.
- Attending에서 불참하면 declined입니다.

### 필수 verification

- Feature model, capacity-full, waitlist 신청·취소, waitlisted 차단, 소유권과 reload test

## PR-14 — Reminder Flow

- **Branch:** `feat/reminder-flow`
- **목표:** Creator가 pending 참가자에게 deterministic reminder를 preview하고 mock 성공을 확인합니다.
- **Hard dependency:** PR-07, PR-10
- **권장 순서:** 15
- **병렬 진행:** PR-11, PR-13과 조건부 가능

ReminderTemplate은 독립 test 가치가 있는 순수 logic이지만 별도 파일은 의무가 아닙니다.

### 포함

- Creator-only 진입과 pending 대상 filtering
- 대상 선택, ReminderTemplate, preview
- Feature-local transient mock success와 flow 종료 reset

### 제외

- Attending/declined/maybe/waitlisted 대상
- NotificationService, 실제 알림, delivery history, repository mutation과 AI

### Acceptance criteria

- Creator만 사용하고 pending 외 상태는 대상에 없습니다.
- Template 결과가 deterministic입니다.
- Mock 성공이 repository를 변경하지 않고 flow 종료 시 초기화됩니다.

### 필수 verification

- Template, target filtering, creator 권한, preview, reset과 repository 불변 test

## PR-15 — P0.1 Quality Completion

- **Branch:** `test/p0-1-quality-completion`
- **목표:** 기능을 확장하지 않고 P0.1 수직 흐름과 상태 품질을 검증합니다.
- **Hard dependency:** PR-03~PR-14의 모든 구현 PR. Dependency graph의 최종 leaf인 PR-09, PR-12, PR-13, PR-14가 모두 merge되어야 합니다.
- **권장 순서:** 16
- **병렬 진행:** 불가

Test와 stub은 behavior와 공유 setup을 기준으로 묶습니다. Production type별 test 파일이나 stub별 파일을 만들지 않습니다. Test helper는 여러 suite에서 같은 의미로 공유되고 이해 가능성을 높일 때만 추출합니다.

### 포함

- 핵심 UI/integration test
- `repositoryError` test stub과 필요한 `#if DEBUG` Preview stub
- Loading, empty, error와 light/dark 상태
- Data fixture와 behavior stub 경계 확인
- 전체 test plan 실행 준비와 결함 분리 보고

### 제외

- 새로운 기능, 큰 production 수정와 architecture 변경
- Artificial delay와 P0.2/P1 기능
- Test-only abstraction의 production target 추가

### Acceptance criteria

- 핵심 흐름이 독립적으로 재현됩니다.
- Test stub은 test target, 필요한 Preview stub은 `#if DEBUG`에만 있습니다.
- Runtime에 random error와 delay가 없습니다.
- 발견된 기능 결함은 별도 `fix/` PR로 분리합니다.
- Fix merge 후 Quality branch를 최신 `main`으로 갱신하고 재검증합니다.

### 필수 verification

- Schedule CRUD, home/detail, Event creation, attendance/waitlist와 reminder UI test
- Empty/error와 light/dark 확인
- MoyeobaTests와 MoyeobaUITests 실행 준비 및 결과 기록

## PR-16 — P0.1 Documentation & Gate

- **Branch:** `docs/p0-1-documentation-gate`
- **목표:** P0.1 완료 여부를 문서와 최종 검증 근거로 판정합니다.
- **Hard dependency:** PR-15
- **권장 순서:** 17
- **병렬 진행:** 불가

동일한 결정 내용을 여러 Markdown에 반복하지 않고 상세 기준을 소유한 문서로 link합니다.

### 포함

- README, architecture overview, feature roadmap와 known limitations
- P0.1 Definition of Done 결과
- 재실행 시 seed 초기화와 reminder mock 성공 명시
- 인증, AI, OCR, backend와 push 미구현 명시
- 최종 commit 기준의 실제 Xcode/Simulator 환경과 clean build/test 결과
- 미완료 사항의 P0.2/P1 후속 Issue 분리

### 제외

- 제품 기능과 architecture 변경
- Test를 통과시키기 위한 code 수정
- P0.2/P1 구현

### Acceptance criteria

- 기능 목록과 완료 조건이 분리됩니다.
- Clean build, 핵심 unit/UI test와 수직 흐름 완주 여부를 기록합니다.
- Known limitations와 README가 일치합니다.
- 실행하지 않은 검증을 성공으로 표시하지 않습니다.
- 검증에 실패하면 PR-16에서 수정하지 않고 해당 책임의 작은 `fix/` PR로 분리한 뒤 전체 gate를 다시 실행합니다.

### 필수 verification

- 최종 commit과 실제 Xcode/Simulator 환경 기록
- 최종 clean app build
- SchedulingEngine package test, MoyeobaTests와 합의된 핵심 MoyeobaUITests
- Shared test plan 결과와 문서 link 확인

## P0.1 완료 판정

P0.1은 기능 파일 수나 PR 개수가 아니라 다음 세 기준으로 판정합니다.

1. **Clean build:** 합의된 Xcode/Simulator 환경에서 Moyeoba가 clean build됩니다.
2. **핵심 test:** SchedulingEngine, domain/repository와 핵심 UI test가 통과합니다.
3. **수직 흐름:** 일정 CRUD, Event 생성과 추천, 홈·목록 reload, attendance/waitlist와 reminder preview 흐름을 완주할 수 있습니다.

완료 과정에서 발견된 결함은 해당 책임의 작은 `fix/` PR로 처리합니다. P0.2와 P1 기능을 완료 조건을 이유로 앞당기지 않습니다.
