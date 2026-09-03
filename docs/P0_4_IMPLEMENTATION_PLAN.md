# Moyeoba P0.4 구현 계획 — UI/UX Polish

기존 문서들이 "UI/UX Polish"라는 이름으로 P0.3과 P1 사이에 배치한 단계([PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11, [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §2)를 **P0.4로 공식 명명**합니다. A 착수 PR에서 README roadmap·DESIGN_DECISIONS §2·CONTRIBUTING·PRODUCT_DIRECTION §11의 해당 명칭에 P0.4를 병기해 문서 정합을 맞춥니다.

P0.4는 새 기능을 추가하지 않고 **P0.3이 정렬한 product model 위에서 화면을 제품 방향에 맞게 재구성**하는 단계입니다. 핵심 원칙(PRODUCT_DIRECTION §11): 화면 수를 줄이고, 사용자가 domain 개념을 학습할 필요가 없게 하며, 주 행동을 화면당 하나로 두고, 설명보다 행동 중심의 UI를 지향합니다.

- 제품 방향: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11
- 공통 작업 규칙: [WORKFLOW.md](WORKFLOW.md)
- P0.3 baseline과 잔여 sign-off: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md), [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md)
- 후속 P1 계획(P0.4 결과가 입력): 별도 branch에서 제안 검토 중 — merge 후 `P1_IMPLEMENTATION_PLAN.md` (merge 순서상 이 문서보다 뒤이므로 여기서 링크하지 않음)
- CI 사용량 소진 기간 임시 운영: [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md) (이 문서보다 먼저 merge하는 것을 전제로 링크; 복구 시 ledger 삭제 commit이 이 링크를 함께 제거)

> 개정 이력: 2026-08-21 초안 작성 — P1 계획 초안의 "시작 전 선행 단계" 절에서 분리하고 P0.4 명명을 제안. 같은 날 세 core member 합의로 P0.4 명명과 A~E 범위·실행 순서를 확정. 2026-08-25 사용자 결정으로 external E를 생략하고 미검증 위험을 수용한 채 P1 Gate 0로 이동합니다. 이는 E의 원래 acceptance 통과나 외부 사용자 검증 완료를 뜻하지 않습니다. 2026-09-03 모든 code PR의 Quick/Xcode unit과 actual main `fa36a8a`의 Xcode Gate full을 통과해 승인된 external-validation waiver 아래 자동 gate를 완료했습니다.

## 시작 전제

- P0.3은 **잠정 계속(provisional continuation)** 상태에서 P0.4를 시작할 수 있습니다: 원격 full gate의 UI 실패 중 **첫 건은 test 준비 상태 판정 결함으로 확정**되었고 **둘째 건은 동일 계열로 추정**됩니다(재발 시 확정할 진단 보강 포함 — 기록은 release gate 문서 소유). 두 자리 모두 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 수정하며, 원격 재검증과 VoiceOver 수동 확인은 보류 항목으로 이월되어 있습니다. P0.3 완료 선언은 원격 full 재실행과 VoiceOver 기록 후에 합니다.
- Actions 사용량 소진 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 merge-less queue와 local 대체 검증 규율을 따릅니다. **Queue 순서상 P0.4 작업은 PR #16 뒤에 위치합니다** (#16이 UI test 파일을 선점).
- **P0.4의 V2 snapshot과 검증 중 생성·수정한 값은 demo/fixture 데이터입니다.** P1의 실제 Apple 계정으로 자동 승계되지 않으며, P0.4는 데이터 보존이나 migration을 약속하지 않습니다. 사용자 검증은 이 경계를 사전에 고지한 disposable fixture로 수행합니다.

## 범위와 묶음

```text
A 구조 분리 → B 홈 재편 → C 흐름 정리 → D 최종 audit → E internal pre-validation 반영 / external validation 생략
```

각 묶음은 별도 branch·별도 PR의 merge 가능한 단위입니다. 권장 branch는 A `refactor/split-event-browsing-tabs`, B `feat/p0-4-home`, C `feat/p0-4-flow`, D `test/p0-4-ui-gate`, E `test/p0-4-user-validation`이며, 뒤 묶음은 앞 묶음의 실제 main merge 뒤 최신 main에서 시작합니다. Actions outage 중 local queue를 사용할 때도 이 논리적 경계와 검증 provenance를 유지합니다.

### A — 구조 분리 refactor (`refactor/split-event-browsing-tabs`)

동작 무변경 분리로 B·C의 diff 충돌 면적을 줄입니다. 계획은 책임 경계만 고정하고 구체적인 Swift 파일 수·type 배치는 구현자가 구조적 자율성에 따라 결정합니다([WORKFLOW.md](WORKFLOW.md) "구조적 자율성").

- `EventBrowsingTabs.swift`(약 103KB)가 함께 소유한 scheduling 생성 화면 구성, 홈·모임 tab root, route·presentation·ordering·요약 표현의 책임을 탐색 가능한 경계로 분리
- 이미 분리된 `EventCreation.swift` model과 View 조합의 방향은 유지하되 새 architecture layer·repository·global abstraction은 만들지 않음
- Acceptance: **동작 무변경** — `git diff --check`, `swift-format lint --strict`, SchedulingEngine package test, app build·unit, 구조 이동 영향 UI suite 통과. V2 golden byte 불변

### B — 홈 3-섹션 재편

**착수 전 제품 결정(세 명 합의, navigation 구조 변경)** — 구현 중 재론하지 않도록 다음을 먼저 확정합니다:

- 최종 탭 구성(홈·모임 탭 중복 해소 후 몇 개의 어떤 탭인가)
- 기존 홈의 주간 날짜 selector(day browser) 유지·이동·제거 여부
- 활동/일정 생성 CTA의 위치(홈 vs 그룹 상세 vs 둘 다)
- 소속 그룹이 0개일 때의 홈 상태(빈 섹션 vs 안내 화면)
- `[일정 조율 중]` 세션의 소속 표면(홈 섹션과 그룹 상세의 관계, group-scoped 진입)

구현:

- 홈을 **내 그룹 / 예정된 활동 / 일정 조율 중** 3-섹션으로 재편 (`GroupDetailRoot`의 3-섹션 List 패턴이 동작하는 템플릿)
- 현재 흩어져 있는 소재의 이동: 내 그룹(모임 탭 GroupEntryStrip), 예정된 활동(모임 탭 목록), 일정 조율 중(그룹 상세 내부 섹션)
- **이 묶음이 깨뜨리는 UI 테스트는 이 묶음에서 함께 갱신합니다** — 중간 PR을 red 상태로 만들지 않는 PR 단위 검증 계약([WORKFLOW.md](WORKFLOW.md) "Verification과 Definition of Done") 준수
- README의 현재 제품 흐름·tab/Architecture 설명과 화면 screenshot을 같은 PR에서 새 구조에 맞게 갱신

Acceptance: 착수 전 다섯 결정을 DESIGN_DECISIONS 또는 PR decision record로 고정. 결정한 tab·day browser·CTA·0-group·session 위치가 직접 실행과 UI test로 고정되고, relaunch 없이 동일 상태를 다시 찾을 수 있음. B가 영향 준 기존 UI test와 README가 같은 PR에서 green·정합 상태임

### C — 화면 흐름 정리

착수 전에 `현재 route/state → 목표 route/state → 상태별 primary action → 유지/제거 근거 → 대응 test` 표를 확정합니다. “화면당 주 행동 하나”는 모든 사용자에게 하나의 고정 button이라는 뜻이 아니라 **각 사용자 role·Event/session 상태에서 우선 행동이 하나**라는 뜻입니다.

- 활동 상세: outsider, capacity full, waitlist requested/approved/offered, offer 수락·거절, organizer 관리, 종료·취소 상태를 표에 포함
- 일정 flow: 기본·advanced 조건, availability editor, Calendar 권한·fetch 실패 fallback, 추천·다른 시간·전체 후보, no-candidate draft/session, reschedule·resume와 target unavailable을 표에 포함
- route 제거는 해당 상태가 도달 불가능해졌거나 동등한 대체 경로가 있음을 제품 결정과 test로 입증할 때만 허용

- 활동 상세: 주 행동을 `참여하기/참여 취소` 하나로 유지·강화, 부가 행동 정리
- 일정 만들기 → 추천 → 확정 flow의 화면 수 축소, 죽은 진입점·중복 진입 경로 제거
- When2meet-style grid가 보조 availability editor 위치를 유지하는지 확인(신규 개발 없음)
- domain 용어 노출 제거: 사용자 문구를 행동 중심으로
- **이 묶음이 깨뜨리는 UI 테스트는 이 묶음에서 함께 갱신합니다** (B와 동일한 PR 단위 검증 계약)

Acceptance: 상태표의 모든 유지 상태가 목표 route에서 접근 가능하고 기존 draft 보존·resume·waitlist 의미를 유지함. 제거된 route마다 대체 경로 또는 도달 불가 근거가 기록됨. 관련 UI test는 의미 assertion을 완화하지 않고 새 navigation에 맞게 같은 PR에서 갱신됨

### D — 테스트 정합 audit과 접근성 검증

B·C가 각자의 테스트 갱신을 완료한 뒤, D는 재작성이 아니라 다음을 소유합니다:

- 전체 UI suite에 대한 **최종 impact audit**: 남은 stale identifier·중복·죽은 시나리오 정리
- P0.3 release-gate 제품 흐름 matrix의 각 의미 assertion을 B·C의 새 route에 매핑. B·C의 승인된 제품 결정 없이 기존 edge 시나리오를 삭제하거나 assertion을 완화하지 않음
- B·C 갱신 과정에서 중복된 테스트 helper의 공통화(같은 의미로 여러 suite가 공유할 때만)
- 접근성 audit 대상 화면 목록 갱신과 Dynamic Type·light/dark 확인
- **P0.2 release gate 승계 범위 고정**: P0.4는 `P0_2_RELEASE_GATE.md` L58–69의 최대 Dynamic Type, light/dark, Product UX gate를 재구성된 P0.4 build에서 실행·기록합니다. L51–56의 Calendar 실기기·Data Protection·backup 항목은 P1 F가 소유하며 P0.4 완료 조건에 포함하지 않습니다. L57의 실제 VoiceOver 수동 검증은 2026-08-25 사용자 결정으로 P0.4 D에서 생략하며, 자동 accessibility audit의 label·value·hint·trait 검증은 유지합니다.

Acceptance: 전체 UI suite와 의미 matrix가 green이고, 재구성 화면의 자동 accessibility label·value·hint·trait, 최대 Dynamic Type, light/dark 및 Product UX 결과가 build SHA·기기/OS와 함께 기록됨. 실제 VoiceOver 미실행은 위 사용자 결정과 함께 release gate에 명시함

### E — 사용자 검증

> **2026-08-25 상태: external participant validation 생략.** 아래 프로토콜과 acceptance는 실행되지 않았으며 충족된 것으로 간주하지 않습니다. Internal pre-validation observation과 그에 따른 UI-only 수정·자동 검증만 [사용자 검증 기록](P0_4_USER_VALIDATION.md)에 남기고, 외부 근거 없이 P1 Gate 0로 이동하는 위험을 명시적으로 수용합니다.

Polish 빌드로 **실제 사용자 검증**을 실행하고 기록합니다. 프로토콜을 착수 전에 고정합니다:

Internal pre-validation observation과 E의 external participant 결과는 [P0.4 E 사용자 검증 기록](P0_4_USER_VALIDATION.md)에서 분리해 관리합니다. Internal observation은 검증 가설과 E 전 blocking UI 수정의 근거일 뿐 최소 참가자 수나 external 성공 결과에 포함하지 않습니다.

- **참가자**: 대상 사용자군(동아리·학회 구성원) **최소 3명**, 그중 core team 외부 최소 1명. 충족하지 못하면 E와 P0.4를 완료하지 않고 사유·재모집 계획만 기록
- **환경·동의 기록**: build SHA, 기기·OS, 일시, 관찰·익명 기록에 대한 참가자 동의 여부와 **검증 데이터가 P1 실제 계정으로 자동 승계되지 않는다는 사전 고지**
- **과업 정의**: 최소 2개 — (1) creator 역할에서 활동을 직접 생성하고, participant 역할 fixture에서 해당 활동 확인 → 참여 → 참여 취소, (2) 시간 미정 일정 생성 → availability 수정 → 추천 → 다른 시간/전체 후보 확인 → 확정. 적어도 한 참가자는 no-candidate draft 재진입 또는 기존 session resume 보조 과업도 수행합니다. 또한 적어도 한 참가자는 **사전 정의한 가상 주간 시간표 카드 전체를 기존 Schedule CRUD로 처음부터 재입력**해 P1 재입력 부담 판단 자료를 만듭니다. 역할별 시작·종료 상태와 시나리오 문장을 사전에 고정하고, 실제 개인정보·실제 개인 시간표 대신 사전 정의한 가상 활동·시간표 fixture를 사용합니다.
- **성공 기준**: 진행자 도움 없이 과업 완료 여부, 화면 이동 횟수, 이해 장애 지점(막힌 위치·발화). 가상 주간 시간표 재입력은 완료 시간·오입력/수정 횟수·도움 필요 여부를 별도로 기록
- **판정 규칙**: blocking 관찰(과업 실패·오해로 인한 잘못된 행동)이 나오면 해당 화면을 수정하고 같은 과업으로 재검증. 비-blocking 관찰은 P1 범위 재확정의 입력으로 기록
- **익명화·정리**: 참가자 실명·연락처를 기록에 남기지 않고(개인정보 원칙 — [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §14), 검증 종료 후 기기의 fixture/V2 입력값 reset·cleanup 결과를 기록

이 결과가 **P1 계획의 범위를 재확정하는 공식 입력**입니다. Handoff는 P1 A~F별 `관찰 근거 / 유지·변경·연기 / 미검증 / Gate 0 질문 / owner` 결정표로 작성합니다. 여기에 **Schedule 재입력 부담과 명시적인 1회 Schedule import 필요성**을 관찰 근거와 함께 별도 기록합니다. 이는 보존 약속이 아니라 P1 Gate 0에서 기본 폐기 정책을 유지할지, 사용자가 인증 후 직접 동의하는 Schedule-only import를 검토할지 판단하기 위한 입력입니다. 관찰하지 않은 auth·backend·transaction 영역은 “검증됨”이 아니라 “미검증”으로 남기고, blocking 관찰 수정·재검증 결과와 함께 후속 P1 계획에 반영한 뒤 세 core member 합의 링크를 기록합니다.

Acceptance: 최소 인원·두 핵심 과업·보조 edge 과업·가상 주간 시간표 재입력 관찰·익명화 조건 충족, no-carryover 사전 고지와 fixture cleanup 결과 기록, 재입력 완료 시간·오입력·도움 필요 여부 기록, 모든 blocking 관찰 재검증 완료, Schedule 재입력 부담·optional import 필요성의 근거를 포함한 P1 A~F 결정표와 갱신된 P1 계획·세 core member 합의 기록 존재

## 명시적 제외

- durable schema 변경 일절 — V2 유지, V2 golden byte 불변이 각 PR의 merge 조건
- P0.4 V2 demo/fixture 데이터를 P1 실제 계정으로 승계하는 migration 또는 silent owner remapping
- 새 기능·새 domain 개념 (P1 소유: 인증, backend, multi-user availability 등)
- P1 항목의 선행 구현(placeholder 금지) — 진입점 자리만 설계에 반영하고 코드로 만들지 않음
- SchedulingEngine·persistence·repository 변경

## 완료 판정

1. 두 제품 flow(활동 직접 생성·참여, 일정 조율·확정)가 재구성된 화면에서 회귀 없이 완주
2. 홈 3-섹션과 축소된 화면 구조가 PRODUCT_DIRECTION §11의 원칙(행동 중심, 화면당 주 행동 1개)을 충족
3. 전체 회귀(engine·unit·UI)와 재구성 화면의 Dynamic Type·appearance·Product UX 확인. 실제 VoiceOver는 D의 사용자 승인 생략으로 기록. Outage 중 local 결과는 `local-preverified`일 뿐이며 **P0.4 완료 선언은 복구 후 모든 code PR의 Quick/unit과 최종 actual-main Xcode Gate `full` 통과 뒤**에만 가능
4. **예외 종결** — 최소 3명의 external 사용자 검증과 blocking 재검증은 2026-08-25 사용자 결정으로 생략되어 원래 acceptance를 충족하지 않음. 미측정 가설을 검증 결과로 승계하지 않고, Schedule 재입력 부담 근거가 없으므로 P1은 legacy V2 전체 기본 폐기를 유지하며 explicit Schedule import를 채택하지 않음
5. 문서 정합: P0.4 명명 병기(README·DESIGN_DECISIONS·CONTRIBUTING·PRODUCT_DIRECTION), 화면 구조 변경의 DESIGN_DECISIONS 기록, README 현재 흐름·tab/Architecture·screenshot 갱신

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). 각 code PR은 PR Quick Gate와 Xcode Gate `unit`, 영향 UI test, 직접 실행·주요 화면 확인을 완료하고 provenance를 남깁니다. D는 전체 UI suite를 소유하며, external E 생략과 무관하게 P0.4 code의 최종 actual `main` Xcode Gate `full`은 Actions 복구 후 실행해야 합니다. 실행하지 않은 검증을 성공으로 기록하지 않습니다. Actions 소진 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 local 대체 검증을 수행하되 `local-preverified`로만 기록하고 원격 gate를 생략하지 않습니다.
