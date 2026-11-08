# Moyeoba P0.2 구현 계획

이 문서는 완료된 P0.1 InMemory prototype을 **지속 가능한 로컬 제품**으로 확장하는 P0.2의 책임, 실행 순서와 완료 기준을 정의합니다. 기본 기능·품질 운영 단위는 A~G의 7개 통합 PR이며, 그 뒤 H에서 이미 구현된 계약을 유지한 채 제품 UI/UX를 마무리합니다. PR 수를 맞추기보다 핵심 scheduling·Event 운영·persistence 흐름을 수직으로 완성하는 것을 우선합니다.

- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 완료된 P0.1 baseline: [P0_1_IMPLEMENTATION_PLAN.md](P0_1_IMPLEMENTATION_PLAN.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)
- 현재 구현·실행·검증 상태: [../README.md](../README.md)

이 계획은 구체적인 Swift 파일 수나 type 배치를 고정하지 않습니다. 필요한 abstraction은 실제 두 번째 사용처나 durable 의미가 생기는 묶음에서 도입하며, 미래 migration·sync·provider 계층을 미리 만들지 않습니다.

## 범위와 계획 전제

### P0.1 baseline

P0.1의 다음 흐름은 이미 동작하는 회귀 방지 기준입니다.

- 자신의 일정 수동 CRUD
- 참가자·필수 참가자·날짜별 candidate range·duration을 이용한 후보 계산
- 참석 가능 인원과 avoidance·이른/늦은 선호에 따른 Top 3와 전체 후보
- 최종 후보 선택 후 완성 Event 한 번 생성
- 홈·모임 목록·상세 조회
- attendance, 기본 waitlist와 transient reminder preview

P0.2는 이 흐름을 대체하지 않고 다음 방향으로 확장합니다.

### P0.2 포함 범위

- 추천 우선 scheduling UX와 필요할 때 보는 전체 availability timeline
- 명시적인 검색 종료 상한과 `latestCandidateEnd` hard constraint
- Seoul 기준 당일을 포함하는 scheduling과 과거 시간 제외
- 현재 사용자만 모임별 availability 예외 수정
- 생성 뒤 수정되지 않는 Event의 영속적인 `requiredParticipantIDs`
- Organizer의 Event 수정·시간 재조정·취소와 capacity 관리
- 승인, 순차 offer, 응답 만료와 자동 승급을 포함한 waitlist lifecycle
- `schemaVersion: 1`인 single JSON snapshot local persistence와 원자 저장
- 최초 seed, 명시적 reset, reopen과 typed recovery
- Apple Calendar의 현재 사용자 busy interval 반영
- 확정 Event의 Apple Calendar one-way copy와 최소 share
- 개인정보 masking 계약과 release 품질 보강

### P0.2 명시적 제외

- Backend, network repository, 실제 인증·권한 보안 경계
- Push/local notification delivery, deep link와 durable outbox
- Apple Calendar와 Event의 full synchronization
- Calendar background refresh, durable busy cache와 external Event linkage
- 다른 참가자의 Calendar 원격 import 또는 개인 일정 원문 공개
- 시간표 screenshot/OCR와 masking 선택 UI
- 자연어·AI 생성, 반복 Event, substitute와 대타
- Scheduling draft autosave와 개인화 ranking

시간표 import 구현과 OCR/masking UI는 P1입니다. 다만 P0.2에서 privacy 의미는 먼저 고정합니다. 세부정보 보존을 선택해도 원문은 현재 사용자에게만 보이며 scheduling·공유에는 busy interval만 사용합니다. 시간만 사용을 선택하면 과목명·강의실 같은 원문을 저장하지 않습니다. P0.2 schema에 사용되지 않는 import source나 masking flag를 미리 추가하지 않습니다.

## 제품 흐름과 UI 원칙

### Scheduling 기본 흐름

```text
개인 수동 일정
+ 현재 사용자가 선택한 Apple Calendar busy interval
+ 모임별 현재 사용자 availability 예외
→ 검색 종료 상한과 날짜별 candidate ranges 생성
→ 전체 duration window 평가
→ hard constraint를 만족하는 후보 추천
→ Top 추천 먼저 표시
→ 필요할 때 전체 availability timeline
→ Creator가 최종 시간 선택
→ 완성 Event 생성 또는 기존 Event 시간 변경
```

- 처음부터 거대한 availability grid를 입력하게 하지 않습니다.
- 자동 계산이 기본이고 수동 수정은 현재 사용자의 모임별 예외 interaction입니다.
- 모임 card는 제목·일시·핵심 상태만 표시합니다.
- 상세 화면에는 primary action 하나를 명확히 두고 Calendar/share는 작은 secondary icon으로 둡니다.
- Timeline은 별도 대형 graph를 전제로 하지 않고 날짜별 duration window와 aggregate availability를 간결하게 보여줍니다.
- 특정 visual branding을 이 계획에서 고정하지는 않습니다. 다만 기본 `Form`/`List`를 연결하는 것만으로 완료로 보지 않으며, 일반 사용자가 핵심 흐름과 primary action을 별도 설명 없이 이해할 수 있는 interaction design과 information hierarchy는 P0.2 완료 조건에 포함합니다.

### Scheduling 용어와 역할

| 개념 | 의미 | 후보 집합에 미치는 영향 | lifecycle |
|---|---|---|---|
| `candidateRanges` | 모임을 열 수 있는 날짜별 시간 창의 합집합 | 범위 밖 후보 제거 | materialized feasibility request |
| `searchStartDay` | Scheduling subdraft를 시작할 때 capture한 Seoul calendar date의 시작 | horizon의 첫 날짜 제한 | feature-local draft |
| `searchThroughDay` | `latestCandidateEnd`에서 파생한 마지막 Seoul 검색 날짜, inclusive | range 생성 날짜 제한 | derived feature value |
| `latestCandidateEnd` | 사용자가 선택한 모든 range의 절대 종료 상한 | 상한을 넘는 후보 제거 | feature-local draft / feasibility request |
| `evaluationNow` / `notBefore` | 계산마다 capture한 현재 시각 / 그 시각을 올린 첫 30분 경계 | 당일의 과거 slot 제거 | feature-local calculation revision / derived value |
| `earlier/later` | 하루 중 이른/늦은 시간 선호 | 후보를 유지하고 순서만 변경 | recommendation request |
| `requiredParticipantIDs` | 시간 계산 때 반드시 가능해야 하는 참가자 집합 | hard constraint | creation에서 확정되는 immutable Event durable state |

Field나 type에 `deadline`이라는 일반 이름만 사용하지 않습니다. Scheduling 상한은 `latestCandidateEnd`, 향후 참석 응답 마감은 `responseDeadline`, waitlist offer 만료는 `offerExpiresAt`처럼 구분합니다.

현재 `earlier/later`는 참석 가능 인원과 avoidance를 먼저 비교한 뒤 Seoul local-minute를 비교합니다. UI도 `하루 중 이른 시간 우선`, `하루 중 늦은 시간 우선`으로 표현하며 “가장 가까운 날짜”나 deadline 근접 선호로 바꾸지 않습니다.

### Deadline preset과 candidate range 생성

P0.2 preset은 `3일`처럼 모호하게 표시하지 않고 `오늘 포함 3일`, `오늘 포함 1주`, `오늘 포함 2주`처럼 시작 기준을 드러냅니다. 당일 scheduling은 P0.2 지원 범위이며 과거 시간은 후보로 만들지 않습니다. Primary UI에는 preset만 보이고, `직접 선택`에서만 마지막 날짜와 종료 시각을 한 번에 조정합니다.

생성 규칙은 다음과 같습니다.

1. Scheduling subdraft를 열 때 `searchStartDay`를 `Asia/Seoul` 기준 오늘 00:00으로 한 번 capture합니다.
2. N일 preset은 captured `searchStartDay`부터 정확히 N개의 calendar date를 포함합니다. 오늘 쓸 수 있는 slot이 없어도 보상용 날짜를 뒤에 덧붙이지 않습니다.
3. `searchThroughDay`는 마지막 포함 날짜이며 `latestCandidateEnd`에서 파생합니다.
4. 각 날짜의 기본 range는 `09:00–18:00`이고 주말도 포함합니다.
5. 계산을 시작할 때 exact `evaluationNow`를 한 번 capture하고 `notBefore = ceilTo30Minutes(evaluationNow)`로 정합니다. 시각이 정확히 00분/30분 경계이면 그대로 두고 그 외에는 다음 경계로 올립니다.
6. `evaluationNow`가 속한 오늘 range의 시작은 `max(originalRange.start, notBefore)`입니다. 시작이 종료 이상이면 그 range를 생략하며 Advanced range도 같은 clipping을 받습니다.
7. 날짜 증가는 초 단위 덧셈이 아니라 Seoul Calendar의 `.day` 연산을 사용합니다.
8. 각 range는 같은 Seoul 날짜 안에 있고 시작·종료가 30분 경계여야 합니다.
9. Preset의 `latestCandidateEnd`는 마지막 날짜의 18:00입니다.
10. `직접 선택`은 captured start부터 최대 14개의 calendar date 안에서 exact `latestCandidateEnd`를 정하며 30분 경계로 강제 반올림하지 않습니다.
11. 후보는 range 안에 있으면서 `candidate.end <= latestCandidateEnd`를 만족해야 하며 equality를 허용합니다.

한 calculation revision의 timeline과 추천은 같은 `evaluationNow/notBefore`와 materialized ranges를 사용하므로 계산 중 clock 변화로 조용히 이동하지 않습니다. 결과에는 evaluated `notBefore`와 Seoul 날짜를 함께 보존합니다. Recommendation 화면이 활성인 동안 다음 30분 경계와 Seoul 자정에만 동작하는 transient clock task가 값을 다시 비교해 stale 추천·선택을 즉시 무효화합니다. 이 task는 저장하거나 background 실행을 보장하지 않으며 foreground 복귀 시 다시 구성합니다. 비동기 계산 완료, 후보 선택과 confirm에서도 같은 검사를 반복합니다. Confirm은 `candidate.start >= ceilTo30Minutes(now)`를 마지막으로 검증하며 실패 시 Event를 저장하지 않습니다. 이렇게 feature 경계에서 과거 선택을 차단하므로 SchedulingEngine에 wall-clock 의존성을 넣지 않습니다.

Subdraft가 Seoul 자정을 넘으면 horizon을 조용히 연장하지 않습니다. Scheduling 결과를 stale로 만들고, preset은 사용자의 `계속` action에서 새 오늘을 day 1로 다시 적용합니다. 직접 선택한 `latestCandidateEnd`는 그대로 두되 새 오늘부터의 유효 범위만 다시 materialize합니다. 제목·참가자·duration 같은 비-scheduling 입력은 보존하고 지난 날짜의 range override와 availability cell override는 제거하며 다음 날짜로 이동시키지 않습니다.

`latestCandidateEnd`의 Seoul local time이 정확히 00:00이면 그 시각을 exclusive day boundary로 해석해 `searchThroughDay`는 전날입니다. 14일 제한은 feature UI와 Calendar 조회량을 제한하는 정책이며 SchedulingEngine의 generic 구조 오류가 아닙니다.

예를 들어 Seoul 기준 2026-08-10 10:10에 `오늘 포함 3일`을 선택하면 다음 range를 만듭니다.

```text
2026-08-10 10:30–18:00
2026-08-11 09:00–18:00
2026-08-12 09:00–18:00
latestCandidateEnd = 2026-08-12 18:00 KST
```

같은 날 17:45라면 첫날은 생략하고 8월 11일과 12일만 생성합니다. 이 경우에도 horizon은 8월 10일부터 12일까지의 3개 calendar date이며 8월 13일을 자동 추가하지 않습니다.

Advanced 조정은 deadline 안에서 특정 날짜를 제외하거나 그 날짜의 시간 창을 교체·분할하는 기능입니다. Horizon 밖 날짜를 추가할 수 없고 먼저 `latestCandidateEnd`를 변경해야 합니다. Feature-local `searchStartDay + preset/custom end + 기본 시간 창 + 날짜별 range override`가 horizon 입력의 유일한 source of truth이고 `evaluationNow/notBefore`는 계산 때 파생합니다. SchedulingEngine에 전달하는 `[CandidateRange]`는 매 계산 때 materialize한 결과이며 기존 mutable `EventCreationDraft.candidateRanges`와 새 입력을 독립적인 source로 함께 유지하지 않습니다.

날짜별 range override는 같은 Seoul 날짜 안의 30분 정렬 interval 합집합입니다. 겹치거나 경계가 맞닿는 interval은 materialize 전에 정렬·병합하고 `searchThroughDay` 뒤 날짜의 override만 제거합니다. 오늘 override도 `notBefore` 이전 slot을 복원할 수 없습니다. Exact cap이 17:10이어도 마지막 날의 aligned 09:00–18:00 range를 자르거나 floor하지 않고 `latestCandidateEnd`는 Engine에서만 적용합니다. Preset·deadline·range·duration·참가자·availability 예외가 바뀌면 기존 추천과 선택을 즉시 무효화합니다.

### Hard constraint와 전체 availability

모든 평가 window는 다음을 만족해야 합니다.

```text
candidate.start >= range.start
candidate.end <= range.end
candidate.end <= latestCandidateEnd
```

- Deadline은 30분 경계일 필요가 없지만 non-finite 값은 typed input error입니다.
- Deadline이 range보다 이르거나 duration 하나도 들어가지 않으면 구조 오류가 아니라 정상 no-candidate입니다.
- 원래 range가 짧은 경우와 deadline 때문에 유효 길이가 부족한 경우를 구분하는 typed reason을 제공합니다.
- Busy interval의 30분 buffer는 충돌 계산 규칙이며 deadline의 의미를 바꾸지 않습니다.
- Timeline은 deadline으로 잘린 candidate ranges 내부의 duration window만 평가합니다.
- 범위 밖은 “모두 바쁨”이 아니라 “검색 범위 밖”입니다.
- 필수 참가자가 불가능한 window도 aggregate 비교를 위해 표시할 수 있지만 선택은 불가합니다.
- 추천은 같은 평가 결과 중 모든 hard constraint를 통과한 subset이어야 합니다.
- 기본 표시는 `가능 인원 / 전체 인원`과 필수 참가자 충족 여부이며 타인의 일정 제목·장소·원문 시간표를 표시하지 않습니다.

기존 Engine은 required constraint를 통과한 `FeasibleCandidate`만 반환하므로 A에서 결과 계약을 확장합니다. 한 번의 enumeration이 범위 안의 모든 duration window에 대해 interval, source range, available participant IDs, 충족하지 못한 required IDs와 선택 가능 여부를 반환해야 합니다. 선택 가능한 evaluation만 recommendation 입력으로 사용하고, 선택 가능한 후보가 0개여도 timeline evaluation은 보존합니다. App이 같은 window를 별도로 재계산하거나 두 번째 TimelineEngine을 만들지 않습니다.

### 현재 사용자 availability 예외

현재 사용자만 모임별 30분 cell에 다음 세 상태를 지정할 수 있습니다.

- `automatic`: 수동 일정과 선택된 Calendar busy source를 그대로 사용
- `available`: 자동 busy 결과보다 우선하는 명시적 가능 예외
- `unavailable`: 자동 결과와 관계없이 불가능 처리

Override는 candidate range와 같은 Seoul 날짜·30분 경계의 cell start를 key로 하므로 서로 겹치지 않습니다. Engine은 automatic busy interval을 먼저 정렬·병합하고 30분 buffer를 적용한 뒤 현재 사용자 override를 cell별로 적용합니다.

```text
unavailable → 해당 cell은 항상 busy
available   → 해당 cell 안에서는 automatic busy와 그 buffer를 mask
automatic   → buffered automatic 결과 사용
```

Candidate가 여러 cell에 걸치면 모든 cell이 최종 free여야 현재 사용자가 available입니다. Duration 변경은 같은 cell override를 새 candidate 길이로 다시 평가합니다. Range나 deadline 변경 시 범위 밖 override를 제거합니다. 예외는 scheduling draft에만 존재하고 확정 Event나 persistence schema에 저장하지 않습니다. 다른 참가자의 availability를 Organizer가 수정하거나 원문을 보는 기능은 포함하지 않습니다.

## 운영 원칙

### Commit은 작게, PR은 수직 흐름 단위로

각 묶음 안에서 domain → repository → feature → UI → verification 순으로 작은 commit을 남길 수 있습니다. 그러나 선행 commit만 merge되어 production 경로가 새 invariant를 버리거나 persisted schema와 domain이 어긋나는 상태를 만들지 않습니다.

### Hard dependency

```text
A Scheduling 계약
→ B Event 수정·취소
→ C Waitlist·capacity
→ D Persistence schema
→ E Seed/reset/recovery
→ F Calendar/share
→ G Release gate
→ H Product UI/UX finalization
```

F의 Calendar busy input은 기술적으로 A와 B에만 의존하지만, 외부 source failure와 app persistence recovery를 혼동하지 않도록 기본 실행 순서는 E 뒤로 둡니다. Stacked PR은 기본적으로 사용하지 않고 선행 PR merge 후 최신 `main`에서 다음 branch를 시작합니다.

## 권장 통합 PR 구조

| 묶음 | 권장 branch / PR 목표 | 핵심 책임 | Hard dependency |
|---|---|---|---|
| A | `feat/scheduling-scope-ux` — 검색 범위와 availability 계약 | 오늘 포함 deadline preset, hard constraint, timeline, 현재 사용자 예외 | P0.1 baseline |
| B | `feat/event-operations` — Event 수정·취소 수직 흐름 | immutable durable required 참가자, create/reschedule 재사용, cancel 정규화 | A |
| C | `feat/waitlist-capacity-lifecycle` — 대기 운영 완성 | 승인, offer, expiry, 자동 승급과 capacity 변경 | B |
| D | `feat/local-persistence` — single versioned JSON source of truth | V1 snapshot, mapping, shared store와 atomic full-root 저장 | B, C |
| E | `feat/persistence-recovery` — seed/reset/recovery | bootstrap, reopen, 명시적 reset, typed recovery | D |
| F | `feat/calendar-share` — optional Calendar source와 외부 action | busy import, fallback, one-way export, share | A, B, E |
| G | `test/p0-2-release-gate` — 품질·문서·완료 판정 | 회귀, integration/UI, 실기기 Calendar, 문서 일치 | A~F |

기본안은 7개입니다. 새 abstraction이나 PR을 추가하는 것이 목적이 아니며, 독립적인 review 가치와 build 가능한 경계가 확인될 때만 분리합니다.

## 작업 체크리스트

| 묶음 | 완료 기준과 필수 verification |
|---|---|
| A | 오늘 포함 preset이 deterministic day-scoped ranges를 만들고 과거 slot과 global end 상한 밖 후보를 제거함. Timeline과 추천이 같은 평가를 사용하며 preference는 후보 집합을 바꾸지 않음 |
| B | 생성된 Event가 immutable required set을 보존하고 creator가 같은 scheduling flow로 시간을 변경하거나 Event를 취소함. Cancel은 active queue/offer와 `.waitlisted` 상태를 원자적으로 정규화함 |
| C | Waitlist 상태·offer·capacity reservation이 원자적으로 일치하고 승인된 순서, expiry와 다음 승급이 injected clock으로 재현 가능함 |
| D | 앱 재실행 뒤 Schedule/Event/waitlist가 single V1 JSON snapshot에서 복원되고 full-root write failure가 이전 memory/file state를 보존함 |
| E | missing/valid/corrupt/unsupported/reset 상태가 구분되고 silent seed fallback 없이 사용자가 복구 경로를 선택함 |
| F | Calendar 없이도 scheduling이 동작하고 성공 시 busy interval만 반영함. Export/share는 local Event를 바꾸지 않고 reschedule baseline 정책을 지킴 |
| G | P0.1 회귀와 P0.2 수직 흐름, privacy, accessibility, light/dark 및 실제 수행한 build/test 결과가 문서와 일치함 |

## 작업별 핵심 계약

### A — Scheduling Scope & Availability UX

포함:

- `latestCandidateEnd` preset, derived `searchThroughDay`와 날짜별 range materialization
- Seoul 기준 오늘을 day 1로 하는 same-day horizon과 계산 시점의 `notBefore` clipping
- `latestCandidateEnd`를 feasibility hard constraint에 추가
- deadline으로 잘린 전체 duration window evaluation과 추천 가능 subset
- `searchHorizonTooShort`에 해당하는 typed no-candidate 사유
- 추천 우선 결과, 날짜별 전체 availability timeline
- 현재 사용자 event-local `automatic/available/unavailable` 예외
- 하루 중 earlier/later 문구와 기존 ranking 의미 보존

제외:

- Event·draft persistence
- Calendar/EventKit API
- 14일을 넘는 custom horizon
- 다른 참가자의 raw availability grid
- 새로운 generic ranking strategy나 별도 TimelineEngine

Acceptance/verification:

- `오늘 포함 N일`은 오늘을 day 1로 정확히 N개의 Seoul calendar date를 포함하고 오늘 range가 비어도 horizon을 연장하지 않습니다.
- 09:00 이전, 정확한 30분 경계, 경계 직후와 18:00 부근에서 `notBefore`를 올바르게 계산하고 과거 slot을 생성하지 않습니다.
- 17:30 exact reference의 30분 후보는 18:00 equality로 허용하고 60분 후보는 오늘에 만들지 않으며, 17:30 직후에는 오늘 기본 range를 생략합니다.
- 주말, 월·연도·윤년 경계를 Calendar day 연산으로 처리합니다.
- 각 range는 같은 Seoul 날짜, 30분 경계이고 마지막 날짜가 inclusive입니다.
- Candidate end가 range와 deadline에 정확히 닿으면 허용합니다.
- Multiple ranges는 하나의 global cap으로 잘리고 cap 밖 후보는 생성되지 않습니다.
- Deadline이 비정렬이어도 이전 30분 candidate end까지만 허용합니다.
- Deadline·range·duration·override 변경은 stale 추천과 선택을 제거합니다.
- 계산 중 slot 경계 통과, foreground 복귀와 Seoul 자정 변경은 clock-stale 추천·선택을 폐기하고 confirm에서 과거 후보 저장을 차단합니다.
- 활성 recommendation 화면의 transient clock task는 다음 slot/day 경계에서 결과를 무효화하고 background task나 persisted timer로 확장되지 않습니다.
- Earlier/later 변경 전후 feasible candidate set은 동일합니다.
- No-candidate에서도 전체 evaluation을 보존하고 추천은 selectable subset에서만 만듭니다.
- Automatic busy의 merge·buffer 뒤 cell override를 적용하며 timeline과 추천이 같은 결과를 사용합니다.
- `.available`은 지정 cell 안에서만 automatic busy/buffer를 mask하고 `.unavailable`에는 추가 buffer를 적용하지 않습니다.
- Range materialization은 겹치거나 맞닿는 interval을 canonical merge하고 unique source range ID를 만듭니다.

A의 test target 책임은 다음처럼 나눕니다.

- App domain test: captured today를 사용한 Seoul preset 날짜 생성, `ceilTo30Minutes`·midnight boundary, same-day clipping, range override 정규화와 deterministic source ID
- SchedulingEngine package test: cap validation·equality·비정렬 경계, 전체 evaluation과 selectable subset, override precedence
- Feature test: 입력 revision 변경, 계산 중/화면 idle 중 slot·day 변경, preset/direct 자정 처리와 confirm guard에 따른 stale recommendation·selection 무효화

시간 test는 fixed sleep이 아니라 explicit `now`와 controllable clock을 사용합니다. 한 calculation revision 안에서는 materialized range가 조용히 이동하지 않고, 자정 뒤에는 cap을 자동 연장하지 않은 채 scheduling horizon을 명시적으로 다시 적용하는 경우를 App domain과 feature test에서 확인합니다.

Deadline preset 생성, Engine 경계와 recommendation 무효화 test는 모두 A가 소유합니다. E의 seed/reset/recovery test로 이 책임을 옮기지 않습니다.

### B — Event Update, Reschedule & Cancel

`requiredParticipantIDs`는 생성에서 확정된 뒤 P0.2 동안 수정되지 않는 Event의 영속적인 단일 source of truth입니다.

```text
EventCreationDraft.requiredParticipantIDs
→ EventCreationInput.requiredParticipantIDs
→ EventRepository.create
→ Event.requiredParticipantIDs
```

Invariant:

- required set은 Event participant IDs의 subset입니다.
- creator는 항상 participant이자 required이며 required set은 비어 있지 않습니다.
- required는 시간 계산 hard constraint이며 attendance 강제·좌석 예약·reminder 대상 의미가 아닙니다.
- Required 선택은 Event 생성 전 draft에서만 허용하고 생성 input의 exact set을 저장합니다.
- Reschedule은 기존 required set을 read-only로 사용하며 Event edit/reschedule UI에 required 변경 control을 두지 않습니다.
- P0.2의 title, capacity, time, cancel과 waitlist command는 replacement required set을 입력으로 받지 않고 기존 값을 보존합니다. Generic whole-Event update보다 이 필드를 노출하지 않는 좁은 command 경계를 사용합니다.
- Participant/required 역할 편집은 P0.2에서 제외합니다. 향후 participant 제거를 추가하더라도 required participant를 required set에 둔 채 제거하는 mutation은 거부해야 합니다.
- Required 인원수와 capacity 사이에는 새 제약을 만들지 않습니다.

Event 시간 변경은 별도 engine을 만들지 않고 생성 scheduling flow를 create/reschedule mode로 재사용합니다.

- Reschedule draft는 기존 participant, read-only required set, duration으로 시작합니다.
- Search deadline, ranges와 preference는 새 draft에서 선택하고 Event에 저장하지 않습니다.
- 기존 시간을 availability 후보가 아닌 `현재 일정 유지` baseline으로 표시합니다.
- Baseline에는 availability count를 표시하지 않습니다.
- 후보 계산·화면 이동만으로 repository를 변경하지 않습니다.
- 최종 새 시간 confirm에서 Event ID/group/creator를 유지해 한 번 update합니다.
- 실제 시간 변경 시 creator는 attending, 나머지 참가자는 pending으로 되돌리고 waitlist·active offer를 한 transaction에서 비웁니다.
- Baseline 유지나 title-only 수정은 시간 변경 reset을 일으키지 않습니다.
- Scheduling flow 취소·no-candidate·저장 실패 시 기존 Event 전체를 보존합니다.

Event 취소는 row 삭제가 아니라 durable lifecycle 변경으로 다룹니다. Creator만 예정 active Event를 취소할 수 있고 다음 변경을 한 repository transaction에서 적용합니다.

```text
Event.lifecycle = cancelled
active WaitlistEntry(requested/approved/offered) = []
.waitlisted participant status = .pending
active offer reservation = 0
```

`.declined`는 사용자의 명시적 응답 의미이므로 취소 정규화에 사용하지 않습니다. `.waitlisted`가 아닌 attendance, Event identity/시간/capacity와 `requiredParticipantIDs`는 그대로 보존합니다. 취소 transaction은 C의 일반 reconcile을 호출하지 않으며 queue를 비운 뒤 다음 offer를 만들지 않습니다. 취소된 Event는 waitlist가 비어 있고 `.waitlisted` participant가 없어야 합니다. Cancelled lifecycle은 terminal이므로 title/capacity/time 수정, reschedule, attendance와 waitlist command를 모두 차단합니다. 동일 creator의 반복 취소만 추가 저장과 side effect가 없는 idempotent no-op입니다. UI는 참가자별 응답 CTA와 organizer edit CTA를 숨기고 Event 전체의 취소 상태를 표시합니다. 실제 알림과 Calendar copy 삭제는 포함하지 않습니다.

Acceptance/verification:

- 생성 시 선택한 exact required set이 Event에 보존됩니다.
- Invalid required subset과 missing creator를 조용히 보정하지 않습니다.
- 생성 뒤 B가 소유한 title/capacity/time/baseline/cancel command에서 exact required set이 보존되며 edit/reschedule에는 변경 control이 없습니다.
- 생성과 reschedule이 같은 validation·feasibility·ranking을 사용합니다.
- Confirm 전 mutation count는 0이고 성공 시 정확히 한 번입니다.
- 시간 변경의 attendance/waitlist reset은 interval update와 원자적입니다.
- Baseline 유지에는 불필요한 time mutation이나 reset이 없습니다.
- Cancel은 lifecycle 변경, 모든 active entry/offer 제거와 `.waitlisted → .pending`을 원자적으로 적용하고 다른 attendance와 required set을 보존합니다.
- Cancel·failure·retry가 중복 mutation, 다음 offer 생성이나 partial state를 남기지 않습니다.

### C — Waitlist & Capacity Lifecycle

P0.1의 `waitlisted status ↔ active WaitlistEntry 하나` invariant를 유지하면서 entry state를 확장합니다.

```text
requested → approved → offered(expiresAt) → attending
    │           │              ├→ declined
    └───────────┴──────────────└→ removed
```

- `WaitlistEntry`는 active request만 나타내며 terminal history를 보존하지 않습니다.
- `requested`, `approved`, `offered` 동안 participant attendance는 `.waitlisted`입니다.
- Queue 순서는 `requestedAt` 오름차순, 동률이면 participant UUID 문자열 순입니다. Approval 시각은 순서를 바꾸지 않습니다.
- Organizer가 거절하거나 사용자가 대기를 취소하면 entry를 제거하고 attendance를 `.pending`으로 되돌립니다.
- Approved entry만 queue 순서대로 offer 대상이 됩니다.
- 빈 좌석마다 active offer를 하나 만들 수 있고 `attending count + active offer count <= capacity`를 유지합니다.
- P0.2 offer 기간은 생성 시각부터 24시간이며 절대 `offerExpiresAt`으로 저장합니다.
- Offer는 `now < offerExpiresAt`일 때만 수락할 수 있고 equality부터 만료입니다.
- 수락하면 예약 좌석을 attending으로 전환하고 entry를 제거합니다.
- 명시적 offer 거절은 entry를 제거하고 attendance를 `.declined`로 변경합니다.
- Offer 만료는 entry를 제거하고 attendance를 `.pending`으로 되돌립니다.
- 거절·만료·좌석 해제 후의 “다음 승급”은 자동 attending이 아니라 다음 approved entry에 offer를 만드는 동작입니다.
- Capacity를 `attending count + active offer count` 아래로 낮추는 변경은 거부합니다.
- Capacity 증가와 빈 좌석 수만큼의 다음 offer 생성은 한 repository mutation에서 처리합니다.
- 모든 advance/reconcile policy는 explicit `now` 또는 제어 가능한 injected clock을 사용합니다.
- 앱이 실행 중이지 않을 때 timer delivery를 보장하지 않고 다음 launch/reload에서 idempotent catch-up합니다.
- 실제 notification delivery는 P1입니다.

승인, 좌석 해제, capacity 변경, offer 응답과 reload는 모두 같은 reconcile 순서를 사용합니다.

```text
1. now >= offerExpiresAt인 offer 만료 처리
2. 현재 사용자/organizer action 적용
3. approved queue 순서대로 빈 좌석 수만큼 offer 생성
4. 전체 invariant 검증 후 한 transaction으로 저장
```

따라서 승인 시 빈 좌석이 있으면 같은 transaction에서 즉시 offer를 만들고, expiry와 정확히 같은 시각의 accept는 먼저 만료되어 수락할 수 없으며 다음 eligible entry까지 진행합니다. `approved + 빈 좌석`인데 active offer가 없는 정체 상태를 command/reload 경계에 남기지 않습니다.

Scheduling availability count는 confirmed attendance/capacity count가 아니며 Calendar 변화가 attendance, waitlist 순서나 offer를 자동 변경하지 않습니다. Baseline 유지는 시간 변경이 아니므로 reset trigger가 아닙니다.

Cancelled Event에는 reconcile을 실행하지 않습니다. B의 cancel transaction이 `requested/approved/offered` entry와 offer reservation을 모두 제거하며, C는 cancelled lifecycle에서 새 offer를 만들거나 waitlist command를 적용하지 않습니다.

Acceptance/verification:

- Duplicate entry/offer와 capacity over-reservation을 거부합니다.
- Request ordering, 승인, 수락·거절·expiry와 다음 offer 생성이 제어 가능한 clock으로 재현됩니다.
- 여러 빈 좌석에는 queue 순서대로 그 수만큼만 offer를 만들고 expiry equality를 일관되게 처리합니다.
- Approval과 reload 후에도 approved queue와 빈 좌석이 방치되지 않고 같은 reconcile 결과를 냅니다.
- Requested/approved/offered가 섞인 Event를 취소해도 entry·offer가 모두 사라지고 다음 offer를 만들지 않습니다.
- Request/approve/offer/accept/decline/expire/reconcile 전후 exact required set을 보존합니다.
- Mixed-state cancel은 `.waitlisted`만 `.pending`으로 바꾸고 다른 attendance와 required set을 보존합니다.
- Mutation 실패 시 status, entry, offer, capacity가 모두 이전 상태를 유지합니다.
- Repeated catch-up과 duplicate action은 같은 결과를 내며 두 명을 같은 좌석에 승급하지 않습니다.

### D — Local Persistence & Schema

D는 B와 C에서 확정한 durable 의미를 **app-owned single versioned JSON snapshot**에 반영합니다. P0.2 production persistence 형식은 여기서 고정하며 database, append log, repository별 JSON이나 sidecar index를 선택지로 남기지 않습니다. Atomic replace를 위한 sibling temporary file은 commit 중간 산출물일 뿐 두 번째 source of truth가 아닙니다.

Conceptual root는 다음 하나입니다.

```text
PersistedAppSnapshotV1
├─ schemaVersion: 1
├─ current user와 Event/Schedule이 참조하는 local user/group catalog records
├─ current-user ScheduleBlock records
├─ Calendar가 아닌 participant busy-interval records
└─ Event records
   ├─ identity, lifecycle, title, final start/end, capacity
   ├─ participants와 attendance
   ├─ requiredParticipantIDs
   └─ ordered waitlist state, active offer와 offerExpiresAt
```

`schemaVersion`은 app/seed version과 별개인 integer wire-schema version입니다. File 없음은 version 0 migration이 아니라 E의 first-seed 상태입니다. P0.1의 `DemoCatalog`는 최초 snapshot을 만드는 seed 재료와 preview/test fixture로만 사용하고, 첫 commit 뒤에는 snapshot 안의 catalog records가 authoritative합니다. Seed 내용이 바뀌어도 기존 valid snapshot과 merge하거나 덮어쓰지 않습니다.

Schedule/Event repository가 각각 파일이나 독립 cache를 소유하지 않고 `AppEnvironment`의 shared local store 한 instance를 바라봅니다. Process 안에서는 commit된 memory root, reopen 뒤에는 이 JSON file이 source of truth이며 store가 mutation을 직렬화해 stale full snapshot이 다른 repository 변경을 덮어쓰지 못하게 합니다. Demo/preview/test의 ephemeral InMemory store는 production file을 공유하지 않습니다.

Persisted state:

- 현재 사용자와 Event/Schedule reference 검증에 필요한 local user/group catalog records
- 현재 사용자의 `ScheduleBlock`
- Calendar가 아닌 참가자의 busy interval. 타 참가자 원문 일정이 아니라 scheduling에 필요한 interval만 저장
- Event identity, lifecycle, title, final start/end와 capacity
- Event participants와 attendance
- Event-level `requiredParticipantIDs`
- Waitlist ordering, approval, active offer와 `offerExpiresAt`

저장하지 않는 state:

- Search deadline, candidate ranges/range ID와 preference
- Recommendation, timeline evaluation과 selected candidate UI state
- 현재 사용자 availability override와 fallback acknowledgement
- Calendar permission, raw Event, busy interval/cache와 export identifier
- OCR/import metadata와 사용되지 않는 masking flag
- Timer/task와 transient reminder state
- 현재처럼 validation-only인 `minimumParticipants`

계약:

- Production state는 `schemaVersion: 1`인 JSON document 하나에만 저장합니다.
- Domain type에 편의상 synthesized `Codable`을 붙이지 않고 V1 DTO와 explicit mapper가 wire schema를 소유합니다. Domain business rule은 codec에 복제하지 않고 mapping 뒤 전체 invariant를 검증합니다.
- UUID는 canonical lowercase string으로 encode합니다. Date는 finite `timeIntervalSinceReferenceDate`를 동일한 `Double` bit pattern으로 decode할 수 있는 lossless canonical decimal string으로 encode하며 millisecond 단위로 자르거나 반올림하지 않습니다. JSON key와 의미상 unordered top-level collection/Set은 명시한 canonical order로 encode해 같은 snapshot이 byte-for-byte 같은 payload를 만듭니다.
- `requiredParticipantIDs`는 UUID 순으로 encode하고 decode에서 duplicate를 Set으로 조용히 합치지 않습니다. Waitlist queue는 domain ordering이므로 encoder 편의를 위해 다시 정렬하지 않습니다.
- 첫 실제 persisted schema에 immutable required set, cancelled Event 정규화 invariant와 확장 waitlist 의미를 포함합니다.
- 아직 배포된 legacy schema가 없다면 migration을 만들지 않습니다.
- 실제 V2가 필요할 때만 `V1 decode → explicit conversion → current invariant validation → atomic V2 replace`와 golden fixture를 추가합니다. Migration write가 실패하면 V1 원본을 보존하며 E가 version 선택이나 field 보정을 하지 않습니다.
- Root header의 version 누락·비정수는 `corrupt(.invalidVersionHeader)`, 알려지지 않은 미래 version은 `unsupportedVersion`, V1 record decode 실패는 `corrupt(.malformedRecord)`, mapping 뒤 domain invariant 실패는 `corrupt(.domainInvalid)`로 분류합니다. E는 세부 corrupt reason을 표시할 수 있지만 별도 business recovery를 만들지 않습니다.
- Event update/cancel, waitlist transition과 Schedule mutation은 모두 full-root transaction입니다. Cancel의 lifecycle, queue/offer 제거와 `.waitlisted → .pending`도 snapshot 하나에서 함께 commit됩니다.
- Corrupt data를 seed나 InMemory state로 자동 대체하지 않습니다.

Atomic commit 순서는 다음과 같습니다.

```text
현재 committed root 복사
→ repository command로 candidate root 생성
→ 전체 domain invariant 검증
→ deterministic V1 JSON encode
→ 같은 directory의 temporary file write
→ atomic replace
→ memory root와 revision/ID state publish
```

- Replace 성공 전에는 새 state를 repository snapshot이나 UI에 노출하지 않습니다.
- 정상적으로 반환된 encode/write/replace failure는 memory root, revision/ID state와 기존 JSON을 mutation 전 상태로 보존합니다. Process interruption 뒤에는 old 또는 new의 완전한 JSON 중 하나만 보여야 하며 partial JSON은 허용하지 않습니다. Orphan temporary file을 valid store로 자동 채택하지 않습니다.
- 첫 seed write 실패도 memory-only 성공으로 처리하지 않습니다.

Acceptance/verification:

- V1 golden fixture와 Schedule/Event/waitlist의 deterministic round-trip, 그리고 C의 post-load catch-up 전 exact snapshot load를 검증합니다.
- 같은 root를 반복 encode한 JSON이 byte-for-byte 같고 UUID/Date/order wire format과 Date의 lossless round-trip이 고정됨을 확인합니다.
- Schedule mutation이 Event를 보존하고 Event mutation이 Schedule을 보존하는 cross-repository transaction을 검증합니다.
- Invalid required participant, invalid lifecycle/offer와 unsupported version을 typed failure로 분류합니다.
- Duplicate `requiredParticipantIDs` payload를 조용히 합치지 않고 invalid persisted state로 거부합니다.
- Cancelled Event에 active waitlist/offer 또는 `.waitlisted` status가 남은 payload를 거부합니다.
- Encoded payload에 scheduling draft와 Calendar metadata가 없음을 확인합니다.
- 반환된 encode/write/replace failure는 이전 valid JSON과 memory root를 보존하고, process interruption 뒤에는 완전한 old/new snapshot 중 하나로 reopen합니다.

### E — Seed, Reset & Recovery

E는 persistence의 운영과 복구만 소유하며 scheduling·waitlist business rule을 새로 정의하지 않습니다.

E는 JSON bytes와 version-specific DTO를 직접 해석하지 않고 D가 반환한 typed load outcome만 소비합니다. V1에서 D는 `missing`, `loaded(valid V1 snapshot)`, `corrupt`, `unsupportedVersion`, `readFailure`를 구분하고 write/reset failure도 typed error로 반환합니다. `migrationFailure`는 실제 V2 migration이 생길 때 함께 추가하며, E가 unknown version을 current DTO로 재시도하거나 partially decoded state를 seed와 합치는 fallback은 없습니다.

- 자동 bootstrap seed는 Store가 처음 없을 때만 생성합니다. 사용자가 확인한 explicit reset은 별도로 새 seed를 생성할 수 있습니다.
- Valid single JSON snapshot은 seed와 섞거나 field를 보정하지 않고 D에서 load한 뒤 environment를 구성합니다. 그 다음 필요한 overdue waitlist 처리는 C의 idempotent catch-up만 호출해 별도 full-root transaction으로 commit합니다.
- Corrupt/unsupported/read-failure store는 원본 path를 변경하지 않은 채 typed recovery state로 진입합니다.
- 사용자가 확인한 reset만 app-owned store를 새 seed로 원자 교체합니다.
- Reset 뒤 repository와 화면 cache를 같은 새 environment에서 다시 구성합니다.
- Waitlist의 overdue catch-up은 C가 정의한 순수 정책을 호출하고 E에서 다시 구현하지 않습니다.
- Reset은 Apple Calendar Event, OS permission과 외부 share 결과를 검색·변경·삭제하지 않습니다.

E test는 D의 typed outcome을 사용한 missing/valid/corrupt/unsupported/read failure/reset/repeated recovery 상태 전이만 판정합니다. JSON decoding, migration, deadline preset 생성, candidate boundary, required subset, waitlist 승급 순서와 Calendar fallback test를 E에 두지 않습니다. Valid fixture에서는 seed merge나 field 보정 없이 environment를 구성하고 C catch-up을 호출한다는 orchestration만 확인하며, waitlist 결과 자체는 C test가 판정합니다.

### F — Apple Calendar & Share

Calendar는 두 방향의 서로 다른 기능으로 구현합니다.

#### Apple Calendar → Moyeoba

- 현재 사용자에게만 적용되는 optional busy interval source입니다.
- 사용자가 `Apple Calendar 반영`을 명시적으로 켤 때만 읽기 권한을 요청하며 launch, seed와 scheduling 화면 진입만으로 prompt를 띄우지 않습니다.
- P0.2는 Calendar 선택 UI를 만들지 않고 opt-in 시 읽을 수 있는 모든 Event Calendar를 사용합니다.
- Scheduling 계산 또는 명시적 refresh에서 필요한 범위만 on-demand 조회합니다.
- 각 effective candidate range를 Engine buffer만큼 앞뒤로 확장하고 겹치거나 경계가 맞닿는 query range만 merge한 뒤 각각 조회합니다.
- Import adapter에서는 30분 buffer를 다시 적용하지 않습니다.
- EventKit 객체는 adapter 밖으로 전달하지 않고 title·location·notes·attendees 없이 normalized busy interval로 즉시 투영합니다.
- Canceled Event와 availability가 `.free`인 Event는 제외합니다. `.tentative`, `.busy`, `.unavailable`, `.notSupported`는 보수적으로 busy로 취급합니다.
- All-day, 반복 instance와 Seoul 자정을 넘는 Event는 실제 start/end를 query range와 교차시킨 busy interval로 정규화하고 scheduling candidate의 same-day 규칙을 바꾸지 않습니다.
- 수동 `ScheduleBlock` busy와 Calendar busy를 합쳐 현재 사용자의 automatic availability를 만듭니다.
- Calendar 변경을 감지하면 현재 추천을 stale로 만들고 필요한 범위를 다시 조회합니다.
- Background sync와 durable busy cache는 만들지 않습니다.

Fallback:

- 연결하지 않음·notDetermined: prompt 없이 수동 일정만으로 계산하고 `Apple Calendar 미포함` 표시
- denied·restricted·writeOnly: import 없이 수동 일정만으로 계산하고 설정 안내 제공
- full access + 조회 성공: 수동 일정과 Calendar busy를 합쳐 계산
- 일시적 조회 실패: `다시 시도`와 `수동 일정만으로 계속` 제공
- Fetch 실패를 조용히 완전한 결과로 표시하지 않고 fallback 선택 뒤에도 source 상태를 유지
- Retry/fallback에서 Event draft, deadline과 ranges 보존
- Calendar failure는 persistence recovery를 유발하지 않음

#### Moyeoba → Apple Calendar

- 확정 Event를 system Calendar editor에 prefill하는 사용자 주도 one-way copy입니다.
- Import용 full access가 없어도 export action은 독립적으로 제공하며 system editor의 저장 권한 흐름을 따릅니다.
- 저장·취소와 Calendar 선택은 사용자가 최종 결정합니다.
- Export 결과가 Moyeoba repository를 변경하지 않습니다.
- External identifier, export tag, exported flag와 sync status를 저장하지 않습니다.
- Event 수정·취소가 Calendar copy를 자동 갱신·삭제하지 않습니다.

#### Export 후 reschedule self-conflict

P0.2는 imported busy에서 현재 interval을 추측으로 빼거나 Calendar metadata로 self Event를 식별하지 않습니다.

- Reschedule 화면은 현재 Event interval을 항상 `현재 일정` baseline으로 제공합니다.
- Baseline은 재계산된 가능 후보가 아니므로 availability count를 표시하지 않습니다.
- Engine 결과에 같은 interval이 있으면 대안 목록에서만 중복 제거합니다.
- Exported copy 때문에 현재 시간 주변 후보가 buffer와 함께 제외될 수 있음을 known limitation으로 둡니다.
- 새 시간 확정 후 기존 Calendar copy가 자동 변경되지 않는다고 안내합니다.
- Managed Calendar link와 update/delete는 P1입니다.

#### Share와 privacy

- Share payload는 확정 Event의 제목·일시와 필요한 최소 그룹 정보만 포함합니다.
- 참가자 이메일·전체 명단, availability, waitlist, 개인 일정과 Calendar metadata를 포함하지 않습니다.
- 구현되지 않은 deep link를 넣지 않습니다.
- Calendar/share는 상세 화면의 secondary icon이며 primary Event action을 밀어내지 않습니다.

Acceptance/verification:

- Calendar permission 거부 상태에서도 수동 일정 기반 후보를 계산합니다.
- Fetch failure는 명시적 fallback 전 완전한 추천으로 보이지 않습니다.
- Per-range query 확장·merge 결과가 deterministic하고 buffer가 이중 적용되지 않습니다.
- Free/canceled와 그 밖의 availability, all-day·반복·자정 횡단 Event mapping을 검증합니다.
- Raw Calendar metadata가 domain, persistence, log, share와 accessibility value에 없습니다.
- Baseline은 Calendar busy와 겹쳐도 유지 가능하며 availability 주장을 하지 않습니다.
- Export 저장·취소와 share가 local Event state를 변경하지 않습니다.
- Reset·cancel·reschedule이 Calendar side effect를 발생시키지 않습니다.

### G — Quality, Documentation & Release Gate

G는 새 product rule을 만드는 PR이 아니라 A~F 계약의 일치와 기존 P0.1 회귀를 확인하는 gate입니다.

- SchedulingEngine package, app domain/repository와 feature unit test
- Persistence round-trip, reopen, atomic failure와 recovery integration test
- 생성·reschedule·cancel·capacity·waitlist lifecycle UI 흐름
- Calendar permission/fetch fake를 사용한 deterministic feature test
- 실기기 또는 적절한 실제 환경의 Calendar 허용·거부·변경·system editor 저장/취소 확인
- Recommendation-first 정보 구조, primary/secondary action과 한 화면 정보량 점검
- Dynamic Type, 자동 접근성 label·hint·trait, color-independent 상태, light/dark 확인
- Privacy fixture, log, screenshot, share와 accessibility text 검수
- README, roadmap, known limitations와 설계 문서를 실제 구현 상태에 맞게 갱신

Persistence 도입 뒤에도 test가 실행 순서에 의존하지 않도록 다음 격리 기준을 적용합니다.

- 각 UI test는 고유 temporary store 또는 명시적인 seed/reset launch mode를 사용합니다.
- Test 사이에서 persisted state를 공유하지 않고 production user store를 열지 않습니다.
- 자동화 test는 Calendar fake source를 사용하며 실제 permission dialog는 실기기 수동 gate에서만 확인합니다.
- Baseline 중복 제거, baseline에 availability count가 없다는 점과 새 시간 확정 전 mutation 0회를 자동 검증합니다.
- Reschedule·cancel·app reset 뒤 Calendar copy가 변경되지 않고 persisted/share/accessibility payload에 Calendar metadata가 없는지 확인합니다.

G에서 발견한 결함은 책임이 명확한 묶음의 작은 fix로 수정하고 전체 관련 gate를 다시 실행합니다. 실행하지 않은 검증을 성공으로 기록하지 않습니다.

### H — Product UI/UX Finalization

H는 새 product rule이나 durable state를 추가하지 않고 A~G에서 완성한 기능을 scheduling 중심의 consumer UX로 정리하는 완료 작업입니다.

- Core scheduling flow의 information hierarchy를 정리하고 `언제까지 만나야 하나요?`와 가능한 시간 찾기를 primary flow로 드러냅니다.
- 현재 사용자 전용 30분 availability override를 모바일에 맞는 날짜별 timeline과 즉시 반영되는 tap interaction으로 제공합니다.
- Recommendation-first 결과를 유지하면서 전체 availability를 날짜·시간 분포, 가능 인원과 required constraint를 함께 이해할 수 있는 형태로 시각화합니다.
- Home, Events와 Event Detail에서 핵심 정보·primary action을 먼저 보이고 관리·Calendar·share 같은 secondary action은 낮은 visual weight로 구분합니다.
- Domain, persistence와 SchedulingEngine semantics는 변경하지 않습니다. `latestCandidateEnd`, range materialization, `notBefore`, ranking, Calendar busy 처리, Event/waitlist lifecycle과 recovery 계약을 그대로 사용합니다.

H의 완료 여부는 decoration의 양이 아니라 생성 → 추천 → 전체 가능 시간 → 선택 → 확정 흐름의 이해 가능성, availability 수정 효율, selected/disabled 상태의 color-independent 전달과 주요 화면의 실제 visual check로 판정합니다.

## 묶음별 구현 순서

```text
A deadline/range/evaluation contract
  → B Event durable meaning와 create/reschedule/cancel
    → C waitlist/capacity lifecycle
      → D persisted schema와 repository source of truth
        → E bootstrap/reset/recovery
          → F optional Calendar input와 one-way external actions
            → G regression, privacy, UI와 release documentation
              → H product UI/UX finalization과 manual UX gate
```

Schema를 고정하기 전에 다음 durable 의미가 B/C에서 확정되어야 합니다.

- Event active/cancelled lifecycle
- 생성 뒤 immutable인 Event-level required participant invariant
- Cancel 시 active waitlist/offer 제거와 `.waitlisted → .pending` 정규화
- 실제 시간 변경 시 attendance/waitlist reset
- Capacity와 active offer reservation 계산
- Waitlist ordering, approval와 `offerExpiresAt`

Scheduling deadline, ranges, preferences, recommendation, availability override와 Calendar state는 schema 결정의 선행 항목이 아닙니다. 모두 draft 또는 transient integration state입니다.

## 검증 기준

현재 CI와 local 기본 명령은 P0.1과 동일하게 실제 설치된 Xcode/Simulator 환경을 PR에 기록합니다.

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

최종 gate에서는 다음 사용자 흐름을 확인합니다.

1. 앱 재실행 뒤 single V1 JSON snapshot에서 수동 일정과 확정 Event/waitlist가 유지됩니다.
2. `오늘 포함` deadline preset에서 과거 시간을 제외한 여러 날짜의 candidate ranges가 생성되고 추천·전체 timeline을 확인합니다.
3. 현재 사용자 availability 예외를 바꾼 뒤 추천이 다시 계산됩니다.
4. Event 생성 시 required set이 확정되고 이후 수정 control 없이 reschedule에 다시 사용됩니다.
5. 현재 일정 baseline을 유지하거나 새 시간을 확정하고 atomic reset 차이를 확인합니다.
6. Organizer가 active waitlist/offer가 있는 Event를 취소하고 queue 제거와 `.waitlisted → .pending` 정규화를 확인합니다.
7. App reset과 corrupt/unsupported store recovery를 각각 완료합니다.
8. Calendar 권한 거부·조회 실패에서도 수동 일정으로 계속합니다.
9. Calendar busy 반영, one-way export와 share가 local Event를 변경하지 않음을 확인합니다.
10. 기존 P0.1 일정 CRUD, Event 생성, attendance/waitlist와 reminder preview가 회귀하지 않습니다.

## P0.2 완료 판정

P0.2는 PR 수나 파일 수가 아니라 다음 기준으로 판정합니다.

1. **Scheduling 핵심 흐름:** 당일의 미래 slot을 포함한 자동 availability, 명시적 search end, 추천 우선, 전체 timeline, 현재 사용자 예외와 reschedule을 완주할 수 있습니다.
2. **Durable Event 운영:** Immutable required participant, Event lifecycle, cancel 정규화, capacity와 확장 waitlist가 재실행 후에도 invariant를 유지합니다.
3. **Persistence와 recovery:** Single versioned JSON snapshot의 valid state를 복구하고 failure에서 silent seed fallback이나 partial mutation 없이 명시적 recovery/reset을 제공합니다.
4. **Optional Calendar:** Calendar 없이도 scheduling이 완주되고 사용 시 busy-only input과 one-way export 경계를 지킵니다.
5. **Privacy와 UI:** 개인 일정 원문을 노출하지 않고 추천 우선·단일 primary action·작은 secondary action 원칙을 지킵니다. 생성·availability 수정·추천/전체 시간 선택과 Event 탐색의 interaction design 및 information hierarchy가 일반 사용자에게 이해 가능한 제품 흐름을 이룹니다.
6. **Quality:** 기록된 환경에서 clean build와 합의한 package/unit/UI test가 통과하고 README·설계 문서·known limitations가 실제 구현과 일치합니다.

P1에서는 인증/backend, 실제 알림과 deep link, OCR/masking UI, Calendar managed link/background sync, 반복 Event와 AI/substitute를 별도 scope로 다룹니다.
