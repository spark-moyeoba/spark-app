# Moyeoba P0.1 구현 계획

이 문서는 P0.1의 책임과 실행 순서를 **17개 작업 항목**으로 유지하되, 이를 GitHub Pull Request와 1:1로 대응시키지 않는 실행 계획입니다. 기본 운영 단위는 7개의 통합 PR이고, 각 PR 안에서는 작은 commit으로 구현과 검증 과정을 남깁니다.

- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 후속 P0.2 실행 계획: [P0_2_IMPLEMENTATION_PLAN.md](P0_2_IMPLEMENTATION_PLAN.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)
- 실행·검증과 현재 제한: [../README.md](../README.md)

이 문서는 PR 개수보다 책임 누락 방지와 수직 흐름 완성을 우선합니다. 구체적인 Swift 파일 이름과 type 배치는 고정하지 않으며 [파일·폴더 구성 원칙](WORKFLOW.md#파일폴더-구성-원칙) 안에서 결정합니다. 명세의 type 목록을 파일 목록으로 해석하지 않습니다.

기존 설계 문서와 history에 남은 `PR-XX` 표기는 같은 번호의 `W-XX` 책임을 가리키는 legacy label로만 해석하며, 현재 GitHub PR 번호나 1:1 분할 규칙을 뜻하지 않습니다.

## 운영 원칙

### Commit은 작게, PR은 수직 흐름 단위로

```text
작은 구현 → local commit
다음 작은 구현 → local commit
기능 완성과 범위별 test → push
하나의 통합 PR 생성
```

다음 중 하나라면 같은 통합 PR에 둡니다.

- 같은 화면이나 사용자 흐름을 연속해서 수정합니다.
- 앞 작업 없이는 다음 작업을 실행하거나 검증할 수 없습니다.
- 구현과 test를 함께 봐야만 기능이 의미가 있습니다.
- 변경량과 독립적인 review 가치가 작습니다.
- 분리할수록 같은 파일을 반복 수정해 충돌 가능성이 커집니다.

독립적으로 build·검증 가능한 architecture 변경이나 서로 관련 없는 기능은 분리할 수 있습니다. PR을 나누더라도 아래 작업 항목의 책임, 순서와 verification은 생략하지 않습니다.

### Dependency

**Hard dependency**는 선행 작업 없이는 build, 구현 또는 의미 있는 검증을 할 수 없는 기술적 의존성입니다. 같은 통합 PR 안의 dependency는 작은 commit 순서로 해결합니다. 통합 PR 사이의 dependency는 선행 PR을 merge한 뒤 최신 `main`에서 다음 branch를 시작합니다. Stacked PR은 기본적으로 사용하지 않습니다.

## 권장 통합 PR 구조

아래 A~G는 같은 규모의 작업을 새로 계획할 때 사용하는 기본 묶음입니다. 이미 merge된 작업을 이 구조에 맞추려고 다시 branch로 나누거나 PR을 만들지 않습니다.

| 묶음 | 권장 branch / PR 목표 | 작업 항목 | Hard dependency |
|---|---|---|---|
| A | `docs/collaboration-baseline` — 협업 기준 확정 | W-00 | 없음 |
| B | `chore/project-foundation` — Xcode와 CI 기반 | W-01~W-02 | A |
| C | `feat/core-scheduling-foundation` — SchedulingEngine, domain과 InMemory data 기반 | W-03~W-07 | B |
| D | `feat/app-core-flows` — app shell, 일정 CRUD와 모임 조회 | W-08~W-10 | C |
| E | `feat/event-creation-flow` — 생성 logic과 UI 수직 흐름 | W-11~W-12 | C, D의 shell·조회 기반 |
| F | `feat/event-detail-interactions` — 참석·대기와 reminder | W-13~W-14 | C의 EventRepository, D의 Event Detail |
| G | `test/p0-1-release-gate` — 품질, README와 완료 판정 | W-15~W-16 | E, F |

기본안은 7개입니다. SchedulingEngine과 app domain/data를 각각 독립적으로 review할 가치가 크다면 C를 `W-03~W-04`와 `W-05~W-07`로 나눠 8개로 운영할 수 있습니다. 이미 협업 기준이 확정된 작은 초기 작업이라면 A와 B를 합쳐 6개로 운영할 수 있습니다. 숫자를 맞추기 위한 분할이나 병합은 하지 않습니다.

특히 W-13과 W-14는 같은 Event Detail을 확장하고 W-10 없이는 화면 검증이 불가능하므로 하나의 PR에서 순차 commit으로 구현합니다. 기능 구현과 그 test도 같은 PR에서 함께 검토합니다.

### P0.1 실제 진행 묶음

이 repository의 P0.1은 구현 중 선행 작업을 더 크게 통합해 다음 5개 PR로 진행했습니다. 권장 6~8개는 새 계획의 기준이지 이미 완료된 history를 다시 만드는 목표가 아닙니다.

| GitHub PR | 실제 작업 범위 |
|---|---|
| #1 | W-00 협업 기준 |
| #2 | W-01 Xcode 기반 |
| #3 | W-02 CI 기반 |
| #4 | W-03~W-14 SchedulingEngine, domain/data와 전체 app 수직 흐름 |
| #5 | W-03~W-04 검수 보완과 W-15~W-16 품질·문서 완료 gate |

## 17개 작업 체크리스트

아래 번호는 책임과 권장 순서를 나타내며 실제 GitHub PR 번호가 아닙니다. 완료 여부와 실제 검증 결과는 해당 통합 PR 설명에 기록합니다.

| 작업 | 책임 | 완료 기준과 필수 verification |
|---|---|---|
| W-00 | Collaboration Baseline | 협업, agent, secret·개인정보와 architecture 기록 규칙이 문서 사이에서 충돌하지 않음. Markdown link와 template 구조 확인 |
| W-01 | Xcode Project Foundation | iOS 18.0 app, unit/UI test target, shared scheme/test plan이 재현 가능함. 실제 toolchain 기록과 clean build, unit/UI launch test |
| W-02 | CI Baseline | shared scheme/test plan으로 SchedulingEngine, app build와 unit test를 검증함. 실제 workflow 결과와 log의 민감정보 확인 |
| W-03 | SchedulingEngine Core | normalized input의 30분 slot, busy merge, 반개구간 overlap, buffer와 필수 참석자 hard constraint 구현. package validation/boundary/no-candidate test |
| W-04 | SchedulingEngine Recommendation | 가능한 후보 전체를 유지하며 참석 가능 인원, avoidance, 시간 순서와 stable tie로 정렬하고 다양한 Top 3와 typed fact를 제공. package recommendation test |
| W-05 | Core Domain & Runtime Support | P0.1 domain invariant, verified DemoCatalog, Seoul calendar, 주입 가능한 clock/UUID가 재현 가능함. domain/runtime unit test |
| W-06 | ScheduleRepository | 현재 사용자 일정 CRUD와 다른 참가자의 busy interval snapshot을 InMemory source of truth로 제공. validation, 권한, 격리와 CRUD test |
| W-07 | EventRepository & AppEnvironment | Event 생성, attendance/waitlist atomic mutation과 repository 단일 instance 구성. capacity, 전이, 실패 시 state 보존과 identity test |
| W-08 | App Shell & Profile | 홈·일정·모임·내 정보 tab이 같은 environment에서 실제 snapshot 또는 empty state를 표시하고 복귀 시 reload함. launch, tab 전환과 fixture 확인 |
| W-09 | Schedule CRUD | 일정 등록·수정·삭제, form validation, loading/empty/error와 mutation 후 reload가 동작함. feature/repository integration 및 CRUD UI 확인 |
| W-10 | Home & Event Browsing | Seoul 날짜 기준 홈 selector, 예정 모임 목록과 실제 상세 진입이 같은 repository snapshot을 사용함. filtering, navigation과 empty state test |
| W-11 | Event Creation Logic | feature-local draft를 검증하고 SchedulingEngine adapter로 추천한 뒤 최종 선택 시 완성 Event를 한 번만 저장함. adapter/error boundary/mutation count test |
| W-12 | Event Creation UI | 생성 form, Top 3, 전체 후보, 후보 없음과 저장 후 홈·목록 reload가 하나의 수직 흐름으로 동작함. creation/no-candidate UI test |
| W-13 | Attendance & Waitlist | 자신의 참석 상태, capacity-full 결과와 대기 신청·취소를 Event Detail에서 처리하고 reload함. 소유권, atomicity, waitlisted 차단 test |
| W-14 | Reminder Flow | creator가 pending 대상만 선택해 deterministic preview와 transient mock 성공을 확인함. 권한, filtering, reset과 repository 불변 test |
| W-15 | P0.1 Quality Completion | 기능을 확장하지 않고 핵심 흐름, loading/empty/error, light/dark와 fixture 경계를 검증함. package, unit 및 합의한 UI test 결과 기록 |
| W-16 | P0.1 Documentation & Gate | README의 architecture, 실행, roadmap와 제한이 실제 구현과 일치함. 최종 환경, clean build/test 결과와 문서 link 확인 |

### 작업별 핵심 계약

아래 계약은 표의 한 줄 설명을 보완합니다. 구체적인 파일·type 배치는 고정하지 않지만 포함·제외 범위, acceptance와 verification은 생략하지 않습니다.

#### W-00 — Collaboration Baseline

- 포함: 기여·workflow 문서, PR/Issue template, secret·개인정보와 AI-assisted development 규칙.
- 제외: Swift/Xcode 구현, CI, CODEOWNERS와 enterprise 승인 절차.
- Acceptance/verification: Issue 생략 기준, `main` PR 원칙과 agent 범위가 문서 사이에서 충돌하지 않아야 하며 Markdown link·heading·template 구조를 확인합니다.

#### W-01 — Xcode Project Foundation

- 포함: app/unit/UI target, shared scheme/test plan, iOS 18.0 최소 실행 app와 실제 toolchain 설정.
- 제외: 제품 4-tab UI, domain/repository, 외부 dependency, 미래 placeholder와 확인되지 않은 compiler flag.
- Acceptance/verification: Swift 6 language mode와 concurrency setting을 실제 환경에서 확인하고 clean build, unit test와 UI launch test의 Xcode·Swift·Simulator 정보를 기록합니다.

#### W-02 — CI Baseline

- 포함: PR에서 shared scheme/test plan으로 SchedulingEngine, app build와 unit test를 실행하는 workflow.
- 제외: 모든 UI test의 required check화, coverage, scanning, 배포와 TestFlight gate.
- Acceptance/verification: local과 CI toolchain 차이를 기록하고 실제 workflow 결과 및 log의 secret·개인정보 노출 여부를 확인합니다. 외부 서비스 장애는 코드 실패와 구분합니다.

#### W-03 — SchedulingEngine Core

- 포함: normalized input validation, busy 정렬·병합, 반개구간 overlap, 30분 buffer/slot과 필수 참석자 hard constraint.
- 제외: preference ranking, Top 3, 앱 domain·Seoul timezone adapter와 generic error hierarchy.
- Acceptance/verification: 경계가 맞닿는 busy interval은 충돌하지 않고 후보 없음은 정상 result여야 합니다. Package 설정과 merge/boundary/buffer/invalid/no-slot test를 확인합니다.

#### W-04 — SchedulingEngine Recommendation

- 포함: 복수 avoidance overlap, 참석 가능 인원·시간·stable tie 정렬, 이른/늦은 ordering, 다양한 Top 3와 typed fact.
- 제외: 제품 용어, timezone 변환, UI/repository, weight table과 scalar score.
- Acceptance/verification: avoidance는 후보를 제거하지 않고 전체 후보를 보존해야 합니다. Stable tie, duplicate, early/late, 다양성과 typed fact test를 실행합니다.

#### W-05 — Core Domain & Runtime Support

- 포함: P0.1 domain value, 가상 DemoCatalog, Seoul Monday-first calendar, 주입 clock/UUID와 고정 reference date.
- 제외: repository, persistence/backend DTO, 미래 lifecycle model과 기계적인 concurrency annotation.
- Acceptance/verification: 모든 identity는 명백한 가상 정보이고 calendar·clock·UUID 결과가 재현 가능해야 합니다. Domain validation과 runtime unit test를 실행합니다.

#### W-06 — ScheduleRepository

- 포함: `@MainActor async throws` repository, InMemory snapshot, 현재 사용자 CRUD와 다른 참가자의 busy interval.
- 제외: persistence, publisher/event bus, artificial delay/random error와 다른 참가자의 일정 원문 UI.
- Acceptance/verification: 본인만 mutation할 수 있고 instance 상태가 격리되며 mutation 뒤 snapshot에 반영돼야 합니다. CRUD·권한·invalid interval·빈 일정 participant와 누락 participant 구분을 test합니다.

#### W-07 — EventRepository & AppEnvironment

- 포함: Event 생성, attendance/waitlist atomic mutation, 단일 repository composition root와 named fixture.
- 제외: draft/시간 수정, persistence/backend, reminder 저장과 change feed.
- Acceptance/verification: `attending`만 정원을 차지하고 waitlisted status와 entry가 1:1로 대응하며 실패 시 전체 state가 보존돼야 합니다. Capacity, 전이, duplicate/corrupt seed, creator validation과 repository identity를 test합니다.

#### W-08 — App Shell & Profile

- 포함: 실제 snapshot/empty state를 표시하는 네 tab, feature-local navigation, environment injection과 verified profile.
- 제외: placeholder/동작하지 않는 CTA, global router, deep link와 event bus.
- Acceptance/verification: 네 tab이 같은 environment를 사용하고 진입·복귀 시 reload돼야 합니다. Launch, tab 전환, navigation 독립성 및 standard/empty fixture를 확인합니다.

#### W-09 — Schedule CRUD

- 포함: 일정 목록, 등록·수정·삭제 validation, 필요한 feature model과 loading/empty/error state.
- 제외: View별 model, OCR·자연어, 다른 참가자 일정 UI, persistence와 artificial delay.
- Acceptance/verification: 본인 일정만 편집하고 잘못된 범위를 저장하지 않으며 mutation 뒤 reload해야 합니다. Model/repository integration, 오류 복구와 CRUD UI를 test합니다.

#### W-10 — Home & Event Browsing

- 포함: Monday-first 날짜 selector, 예정 Event 목록·상세, attendance/creator 읽기 표시와 reload.
- 제외: attendance/waitlist mutation, reminder, Event 생성·수정과 다른 참가자의 일정 원문.
- Acceptance/verification: 홈과 모임은 같은 repository snapshot을 읽고 Seoul 날짜 경계와 privacy를 지켜야 합니다. Filtering, navigation, 상세 진입과 empty fixture를 test합니다.

#### W-11 — Event Creation Logic

- 포함: feature-local draft, form/Seoul 날짜 validation, SchedulingEngine adapter, 추천/no-candidate와 최종 Event 1회 저장.
- 제외: SwiftUI form, draft repository, saved preference, AI와 Event 시간 수정.
- Acceptance/verification: 최종 후보 선택 전에는 mutation하지 않고 중단 시 state를 보존하며 retry가 중복 저장하지 않아야 합니다. Adapter error, preset, local-minute, cross-midnight와 mutation count를 test합니다.

#### W-12 — Event Creation UI

- 포함: 생성 form, 참가자·범위·duration·preference 입력, Top 3/전체 후보, typed fact, 후보 없음과 저장 후 reload.
- 제외: 반복 모임, 자연어·AI, saved preference, draft 저장과 Event 수정·취소.
- Acceptance/verification: 최종 저장 전 Event가 나타나지 않고 저장 후 홈·모임에 보여야 하며 임의 후보를 만들지 않습니다. Happy path, no-candidate와 전체 후보 UI를 test합니다.

#### W-13 — Attendance & Waitlist

- 포함: 자신의 attendance 응답, capacity-full 결과, waitlist 신청·취소와 mutation 후 reload.
- 제외: 운영자 승인, 자동 승급, 만료, substitute와 다른 참가자 상태 변경.
- Acceptance/verification: 자리가 없으면 attending으로 바꾸지 않고 `waitlisted → 취소 → pending → 응답` 전이만 허용합니다. Atomicity, 소유권, 실패 보존과 reload를 test합니다.

#### W-14 — Reminder Flow

- 포함: creator-only 진입, pending 대상 선택, deterministic template/preview와 transient mock 성공.
- 제외: pending 외 대상, 실제 NotificationService, delivery history, repository mutation과 AI.
- Acceptance/verification: creator만 사용할 수 있고 mock 성공은 repository를 바꾸지 않으며 종료 시 state를 초기화해야 합니다. Filtering, 권한, preview와 reset을 test합니다.

#### W-15 — P0.1 Quality Completion

- 포함: 핵심 UI/integration, loading/empty/error, 실제 light/dark 렌더링과 fixture/stub 경계 검증.
- 제외: 새 기능, 큰 architecture 변경, runtime artificial delay/random error와 production test abstraction.
- Acceptance/verification: 수직 흐름이 독립적으로 재현되고 fixture는 UI-testing 경계 안에 있어야 합니다. Package, unit, CRUD/생성/상세/reminder UI와 light/dark 결과를 기록합니다.

#### W-16 — P0.1 Documentation & Gate

- 포함: README architecture/roadmap/limitations, 최종 toolchain, clean build/test 근거와 후속 범위.
- 제외: 제품·architecture 변경, test를 통과시키기 위한 기능 수정과 P0.2/P1 구현.
- Acceptance/verification: 기능과 완료 조건을 분리하고 실행하지 않은 검증을 성공으로 쓰지 않습니다. 최종 commit 기준 clean build, package/unit/UI test와 모든 문서 link를 확인합니다.

## 묶음별 구현 순서

### A — Collaboration Baseline

- W-00에서 `CONTRIBUTING.md`, `WORKFLOW.md`, template, 설계 결정과 이 계획의 책임을 확정합니다.
- CODEOWNERS나 복잡한 승인 절차를 추가하지 않습니다.
- 문서만 변경했다면 build/test는 `N/A`와 이유를 기록할 수 있습니다.

### B — Project Foundation

1. W-01에서 native Xcode project, 세 target, shared scheme과 test plan을 만듭니다.
2. W-02에서 안정화된 clean build와 unit test만 PR CI 기본값으로 연결합니다.

외부 dependency, 미래 capability, signing team과 확인되지 않은 compiler setting은 미리 추가하지 않습니다. 전체 UI test는 매 PR의 required check가 아니라 별도 quality gate로 실행할 수 있습니다.

### C — Core Scheduling Foundation

두 개의 독립적인 local commit 흐름으로 진행할 수 있습니다.

```text
W-03 SchedulingEngine Core → W-04 Recommendation
W-05 Domain/Runtime → W-06 ScheduleRepository → W-07 EventRepository/AppEnvironment
```

SchedulingEngine은 app의 `Event`, `Group`, `UserProfile`과 timezone에 의존하지 않습니다. app 변환은 작은 adapter가 담당합니다. Repository API는 `async throws`이고 InMemory 구현에 artificial delay, random error, persistence record, backend DTO나 미래 service를 추가하지 않습니다.

핵심 invariant는 다음과 같습니다.

- 후보 없음은 정상 결과이며 구조적으로 잘못된 입력만 throw합니다.
- Preference와 avoidance는 가능한 후보를 제거하지 않습니다.
- `attending`만 정원을 차지합니다.
- `.waitlisted` 상태와 `WaitlistEntry`는 정확히 하나씩 양방향으로 대응합니다.
- 실패한 attendance/waitlist mutation은 이전 repository state를 보존합니다.

### D — App Core Flows

1. W-08에서 폐기할 placeholder 없이 실제 snapshot을 표시하는 네 tab root를 만듭니다.
2. W-09와 W-10에서 같은 root를 유지한 채 일정 CRUD와 모임 조회·상세를 확장합니다.

Global router, event bus, 동작하지 않는 CTA와 다른 참가자의 일정 원문 UI는 추가하지 않습니다. 화면 진입, tab 복귀와 mutation 후에는 repository snapshot을 다시 불러옵니다.

### E — Event Creation Flow

1. W-11에서 draft validation, Seoul calendar adapter, 추천/no-candidate state와 최종 1회 저장을 구현합니다.
2. W-12에서 form부터 추천, 전체 후보, 최종 저장과 목록 reload까지 연결합니다.

최종 시간을 선택하기 전에는 repository를 변경하지 않습니다. Flow를 중단해도 draft를 저장하지 않으며 `minimumParticipants`는 표시와 입력 validation에만 사용합니다. 반복 모임, saved preference, 자연어·AI 생성과 기존 Event 수정은 제외합니다.

### F — Event Detail Interactions

W-13과 W-14는 같은 Event Detail 및 feature model을 수정하므로 하나의 PR 안에서 작은 commit으로 순차 구현합니다.

- W-13은 자신의 attendance와 waitlist만 변경합니다. 자리가 없으면 attending 전이를 적용하지 않고 대기 CTA를 제공합니다.
- W-14는 creator에게 pending 대상만 제공하며 reminder preview와 mock 성공이 repository를 변경하지 않도록 합니다.

운영자 승인, 자동 승급, 응답 만료, substitute, 실제 NotificationService와 delivery history는 제외합니다.

### G — Quality, Documentation & Gate

1. W-15에서 새 기능 없이 unit/integration/UI coverage와 상태 품질을 점검합니다.
2. 발견된 production 결함은 같은 quality commit에 숨기지 않고 책임이 명확한 작은 `fix/` 작업으로 수정한 뒤 다시 검증합니다.
3. W-16에서 README와 설계 문서를 실제 구현에 맞추고 최종 commit, toolchain과 수행한 검증 결과를 PR에 기록합니다.

실행하지 않은 build나 test를 성공으로 표시하지 않습니다. 문서만 바꾸는 commit은 link, 구조와 내용 일관성을 확인하고 build/test를 생략할 수 있습니다.

## 검증 기준

현재 CI 기준은 Xcode 26.6과 iPhone 17 Pro / iOS 26.5입니다. 로컬에서는 설치된 Simulator로 destination을 바꿀 수 있으며, PR에는 실제로 사용한 Xcode와 Simulator 환경을 기록합니다.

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

최종 gate에서는 다음 사용자 흐름을 실제로 확인합니다.

1. 내 일정 등록·수정·삭제 후 reload
2. 모임 생성 form에서 추천 또는 후보 없음 확인
3. 추천 후보 선택과 Event 저장 후 홈·모임 목록 reload
4. Event Detail에서 attendance와 waitlist 변경
5. Creator reminder 대상 선택, preview와 mock 성공 확인

## P0.1 완료 판정

P0.1은 파일 수나 PR 개수가 아니라 다음 세 기준으로 판정합니다.

1. **Clean build:** 기록된 Xcode/Simulator 환경에서 Moyeoba가 clean build됩니다.
2. **핵심 test:** SchedulingEngine, domain/repository, feature와 합의한 핵심 UI test가 통과합니다.
3. **수직 흐름:** 일정 CRUD, Event 생성·추천·저장, 홈·목록 reload, attendance/waitlist와 reminder preview를 완주할 수 있습니다.

README에는 앱 재실행 시 data가 초기화되고 reminder가 실제 알림이 아니며 인증, OCR, 자연어·AI, backend, push와 persistence가 구현되지 않았음을 명시합니다.

[P0.2 계획](P0_2_IMPLEMENTATION_PLAN.md)의 local persistence, Event 수정·취소와 확장 waitlist, P1의 인증·backend·실제 알림·OCR·AI는 P0.1 완료 조건에 포함하지 않습니다. 완료 과정에서 발견된 결함은 해당 책임의 작은 `fix/` 작업으로 처리하고 전체 gate를 다시 실행합니다.
