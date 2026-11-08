# Moyeoba coding-agent working contract

이 파일은 구현·review 중 항상 적용하는 project-wide runtime contract의 single source of truth입니다. 단독 작업·검증 절차는 [WORKFLOW.md](docs/WORKFLOW.md), 제품·architecture 결정과 이력은 [DESIGN_DECISIONS.md](docs/DESIGN_DECISIONS.md), 현재 범위와 순서는 해당 implementation plan이 소유합니다.

현재 실행 기준: [2026-11-08 P1 개정 계획](docs/P1_IMPLEMENTATION_PLAN.md)과 사용자가 추가 승인한 [TestFlight 베타](docs/TESTFLIGHT_BETA_PLAN.md). P1-0~5, 튜토리얼, 계정 삭제 코드와 서버 migration이 반영되어 있습니다. 실제 Apple 로그인과 1.0(4) 업데이트 데이터 보존을 확인했습니다. 현재 추가 범위는 [베타 사용성 피드백](docs/BETA_FEEDBACK_PLAN.md)이며 기존 베타 범위에 우선합니다. 두 실제 계정의 참여·조율 관찰은 남아 있습니다. 사용자가 전체 개발을 진행하므로 과거 팀 합의·담당자 승인·필수 Issue/PR·선행 merge 대기는 적용하지 않습니다. P0.4 gate와 Gate 0는 과거 검증 증거이며 새 착수 gate가 아닙니다.

## Context loading

- 작업 시작 시 이 파일, 현재 묶음의 plan section, 수정할 symbol과 관련 test부터 읽고 필요한 dependency만 따라갑니다.
- `DESIGN_DECISIONS.md`는 현재 작업과 관련된 최신 결정·supersede 기록만 확인하며, 과거 milestone 문서를 매번 전체 재독하지 않습니다.
- Code, test, plan과 decision이 충돌하면 조용히 하나를 택하지 말고 executable behavior, test enforcement, 최신 authoritative decision과 stale description을 구분해 최소 범위에서 해소합니다.

## Always-on contracts

- 날짜 계산은 `Asia/Seoul`, 월요일 시작, 주입 clock을 사용하고 View에 직접 결합하지 않습니다. Test는 fixed clock·Seoul calendar·deterministic UUID를 사용합니다. → `docs/DESIGN_DECISIONS.md` §6–7
- Scheduling adapter는 Seoul 기준 같은 날짜의 range만 허용하고 자정을 넘는 candidate/Event를 거부하며 timezone 실패를 typed app error로 변환합니다. → `docs/DESIGN_DECISIONS.md` §11
- 현재 P0.3/P0.4 persisted root는 배포 전 V2이며 A–D의 최종 shape를 E golden fixture로 고정합니다. V2를 덮어쓰지 않고 다른 유효 version은 번호를 보존한 `unsupportedVersion`이며, encode는 deterministic/canonical이고 commit은 atomic full-root replace입니다. P1에서 **미배포 demo V2만** 실제 account로 import하지 않고 `DeviceAccountStoreV3`의 `discarded(sourceV2Digest)`로 default discard하는 예외를 Gate 0에서 확정했습니다. 그 외 미래 durable shape 변경은 명시적 migration/unsupported 계약을 따릅니다. → `docs/P0_3_IMPLEMENTATION_PLAN.md` “Persisted schema 전략”, `docs/DESIGN_DECISIONS.md` “P0.3 E — release gate와 V2 고정”, “P1 Gate 0 — 실계정과 server authority 전환”
- Domain type은 `Codable`로 만들지 않습니다. Persistence의 canonical wire는 유지하되 API는 타입·state·계정·권한 의미를 검증하고 불필요한 scalar 표기 강제는 하지 않습니다. API DTO는 persistence DTO와 재사용하지 않습니다. → `Moyeoba/AppPersistence.swift`, `Contracts/AccountV1/README.md`
- 현재 P0.3/P0.4 production durable state는 하나의 app snapshot이 authoritative하며 mutation 실패 시 snapshot과 revision을 바꾸지 않습니다. Repository command는 invariant가 성립한 새 root를 한 번만 commit합니다. P1에서는 shared state를 server authoritative로 옮기고 device Schedule은 account-keyed 문서(V4, V3에서 migration)에 durable하게 보존합니다. 전환 전까지 현행 snapshot 계약을 임의로 변경하지 않습니다. → `docs/DESIGN_DECISIONS.md` §8, §10 및 “P1 Gate 0 — 실계정과 server authority 전환”
- `AttendancePolicy`와 engine required set은 Event에 저장하지 않습니다. Policy는 조율 입력이며 확정 Event 재조율 때 다시 선택합니다. → `docs/DESIGN_DECISIONS.md` “P0.3 B — 일정 추천 정책”
- Participation status는 `attending`/`waitlisted`만 사용합니다. 미참여·참여 취소는 participant record 부재이며, 향후 RSVP·초대 응답은 별도 개념으로 검토합니다. → `docs/DESIGN_DECISIONS.md` “P0.3 C — 활동 생성과 participation 모델”
- 화면은 홈·그룹·시간표·설정 4탭이며 P0.4의 3탭·홈 날짜 selector 제거는 현재 목표가 아닙니다. 개인 정기 시간표는 기간·요일을 날짜별 Schedule로 전개해 batch 한 번으로 저장하고 각 회차를 수정합니다. 배포 기기 문서는 V3→V4 migration으로 반복 seriesID·계정별 캘린더 연결을 추가하며 이번 주/전체 삭제는 원자적으로 처리합니다. V2 wire에 recurrence field나 새 참여 status를 추가하지 않습니다. → `docs/DESIGN_DECISIONS.md` “디자인 의도 정정 — 2026-09-24”
- `SchedulingSession`에는 재개에 필요한 사용자 입력만 저장하고 추천 결과·materialization·선택 candidate는 저장하지 않습니다. 재개는 absolute deadline을 연장하지 않으며, 같은 Event에는 coordinating 재조율 세션을 하나만 허용합니다. Event 생성/재조율 확정과 세션 종결, Event 취소와 관련 재조율 세션 취소는 각각 하나의 root transaction입니다. → `docs/DESIGN_DECISIONS.md` “P0.3 D — 재개 가능한 일정 조율”
- Swift concurrency 검사를 완화하거나 `@unchecked Sendable`, 임의 actor annotation·queue 전환으로 오류를 숨기지 않습니다. 사용자 범위 안에서 필요한 repository/service/helper 추출은 진행하고 이유를 기록합니다. 미래 placeholder와 관련 없는 architecture 재편은 만들지 않습니다. → `docs/DESIGN_DECISIONS.md` §5–6, `docs/WORKFLOW.md` “코드 구조의 자율성”
- 실제 실행한 build/test와 결과만 기록합니다. 실행하지 못한 검증은 이유와 후속 방법을 명시합니다. → `docs/WORKFLOW.md` “변경과 검증”
- P1은 최소 계정 → 그룹 생성·가입 → 활동 참여를 먼저 완결하며 V3 시간표·추천·Pro를 선행 조건으로 두지 않습니다. Server의 과거 identity와 현재 membership 권한을 분리합니다. Legacy V2/root의 기존 검증은 회귀로 유지하되 그 closed-world shape를 새 server runtime에 강제하지 않습니다. → `docs/P1_IMPLEMENTATION_PLAN.md`
- P1 시간표의 local 검증/write 실패는 무변경이고, local commit 후 publish 실패는 새 데이터를 보존한 `sync pending`입니다. 계정 격리·권한·원자성은 협업 절차 간소화와 무관하게 유지합니다.

## Targeted review triggers

- 새 repository command, DTO/schema·persistence contract, async completion/state revision 처리, 이후 묶음이 재사용할 API/invariant는 도입 직후 targeted integration review를 합니다.
- 관련 infrastructure가 이미 있으면 command boundary guard, stale revision/race, DTO golden·forbidden key, persistence round-trip·schema compatibility failure를 같은 작업 단위의 guardrail test로 고정합니다.
- 표시 전용 UI·copy와 compiler/test가 직접 보호하는 국소 refactor에는 broad architecture review를 반복하지 않습니다.

Architecture-contract 변경 때 관련 규칙만 갱신합니다. 단순 UI·copy 변경에서 과거 gate·provenance를 반복 확인하지 않습니다. 현재 계획과 과거 문서가 충돌하면 최신 설계 supersede와 사용자 지시가 우선합니다.
