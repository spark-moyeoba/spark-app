# Moyeoba coding-agent working contract

이 파일은 구현·review 중 항상 적용하는 project-wide runtime contract의 single source of truth입니다. Branch·PR·협업·검증 절차는 [WORKFLOW.md](docs/WORKFLOW.md), 제품·architecture 결정과 이력은 [DESIGN_DECISIONS.md](docs/DESIGN_DECISIONS.md), 현재 묶음의 범위와 순서는 해당 implementation plan이 소유합니다.

Contract cache verified through: P0.4 final automated gate (`fa36a8a`); P1 Gate 0 and design intent correction recorded 2026-09-24; active bundle: [P1 A1 account foundation](docs/P1_A1_IMPLEMENTATION_PREP.md). A1 starts from `main` `e74658f` after entry-contract reconciliation.

## Context loading

- 작업 시작 시 이 파일, 현재 묶음의 plan section, 수정할 symbol과 관련 test부터 읽고 필요한 dependency만 따라갑니다.
- `DESIGN_DECISIONS.md`는 현재 작업과 관련된 최신 결정·supersede 기록만 확인하며, 과거 milestone 문서를 매번 전체 재독하지 않습니다.
- Code, test, plan과 decision이 충돌하면 조용히 하나를 택하지 말고 executable behavior, test enforcement, 최신 authoritative decision과 stale description을 구분해 최소 범위에서 해소합니다.

## Always-on contracts

- 날짜 계산은 `Asia/Seoul`, 월요일 시작, 주입 clock을 사용하고 View에 직접 결합하지 않습니다. Test는 fixed clock·Seoul calendar·deterministic UUID를 사용합니다. → `docs/DESIGN_DECISIONS.md` §6–7
- Scheduling adapter는 Seoul 기준 같은 날짜의 range만 허용하고 자정을 넘는 candidate/Event를 거부하며 timezone 실패를 typed app error로 변환합니다. → `docs/DESIGN_DECISIONS.md` §11
- 현재 P0.3/P0.4 persisted root는 배포 전 V2이며 A–D의 최종 shape를 E golden fixture로 고정합니다. V2를 덮어쓰지 않고 다른 유효 version은 번호를 보존한 `unsupportedVersion`이며, encode는 deterministic/canonical이고 commit은 atomic full-root replace입니다. P1에서 **미배포 demo V2만** 실제 account로 import하지 않고 `DeviceAccountStoreV3`의 `discarded(sourceV2Digest)`로 default discard하는 예외를 Gate 0에서 확정했습니다. 그 외 미래 durable shape 변경은 명시적 migration/unsupported 계약을 따릅니다. → `docs/P0_3_IMPLEMENTATION_PLAN.md` “Persisted schema 전략”, `docs/DESIGN_DECISIONS.md` “P0.3 E — release gate와 V2 고정”, “P1 Gate 0 — 실계정과 server authority 전환”
- Domain type은 `Codable`로 만들지 않습니다. Wire shape와 엄격한 mapping은 versioned persistence DTO/codec와 API DTO 경계에 둡니다. API DTO는 persistence DTO와 재사용하지 않습니다. → `Moyeoba/AppPersistence.swift`, `docs/P1_A1_IMPLEMENTATION_PREP.md` §2
- 현재 P0.3/P0.4 production durable state는 하나의 app snapshot이 authoritative하며 mutation 실패 시 snapshot과 revision을 바꾸지 않습니다. Repository command는 invariant가 성립한 새 root를 한 번만 commit합니다. P1에서는 shared state를 server authoritative로 옮기고 device Schedule만 account-keyed V3에 durable하게 보존합니다. 전환 전까지 현행 snapshot 계약을 임의로 변경하지 않습니다. → `docs/DESIGN_DECISIONS.md` §8, §10 및 “P1 Gate 0 — 실계정과 server authority 전환”
- `AttendancePolicy`와 engine required set은 Event에 저장하지 않습니다. Policy는 조율 입력이며 확정 Event 재조율 때 다시 선택합니다. → `docs/DESIGN_DECISIONS.md` “P0.3 B — 일정 추천 정책”
- Participation status는 `attending`/`waitlisted`만 사용합니다. 미참여·참여 취소는 participant record 부재이며, 향후 RSVP·초대 응답은 별도 개념으로 검토합니다. → `docs/DESIGN_DECISIONS.md` “P0.3 C — 활동 생성과 participation 모델”
- 화면은 홈·그룹·시간표·설정 4탭이며 P0.4의 3탭·홈 날짜 selector 제거는 현재 목표가 아닙니다. 개인 정기 시간표는 기간·요일을 날짜별 Schedule로 전개해 batch 한 번으로 저장하고 각 회차를 수정합니다. V2 wire에 recurrence field나 새 참여 status를 추가하지 않습니다. → `docs/DESIGN_DECISIONS.md` “디자인 의도 정정 — 2026-09-24”
- `SchedulingSession`에는 재개에 필요한 사용자 입력만 저장하고 추천 결과·materialization·선택 candidate는 저장하지 않습니다. 재개는 absolute deadline을 연장하지 않으며, 같은 Event에는 coordinating 재조율 세션을 하나만 허용합니다. Event 생성/재조율 확정과 세션 종결, Event 취소와 관련 재조율 세션 취소는 각각 하나의 root transaction입니다. → `docs/DESIGN_DECISIONS.md` “P0.3 D — 재개 가능한 일정 조율”
- Swift concurrency 검사를 완화하거나 `@unchecked Sendable`, 임의 actor annotation·queue 전환으로 오류를 숨기지 않습니다. 새 architecture layer, repository/service, global utility와 미래 placeholder를 범위 밖에서 만들지 않습니다. → `docs/DESIGN_DECISIONS.md` §5–6, `docs/WORKFLOW.md` “파일·폴더 구성 원칙”
- 실제 실행한 build/test와 결과만 기록합니다. 실행하지 못한 검증은 이유와 후속 방법을 명시합니다. → `docs/WORKFLOW.md` “Verification과 Definition of Done”

## Targeted review triggers

- 새 repository command, DTO/schema·persistence contract, async completion/state revision 처리, 이후 묶음이 재사용할 API/invariant는 도입 직후 targeted integration review를 합니다.
- 관련 infrastructure가 이미 있으면 command boundary guard, stale revision/race, DTO golden·forbidden key, persistence round-trip·schema compatibility failure를 같은 작업 단위의 guardrail test로 고정합니다.
- 표시 전용 UI·copy와 compiler/test가 직접 보호하는 국소 refactor에는 broad architecture review를 반복하지 않습니다.

Bundle merge나 architecture-contract 변경 때만 이 cache의 관련 규칙과 provenance를 재확인합니다. 단순 UI·copy 변경은 cache invalidation이 아닙니다.
