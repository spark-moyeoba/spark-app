# Moyeoba P0.4 구현 계획 — UI/UX Polish (제안)

> **상태: 세 core member 합의 전 제안 초안입니다.** 기존 문서들이 "UI/UX Polish"라는 이름으로 P0.3과 P1 사이에 배치한 단계([PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11, [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §2)를 **P0.4로 공식 명명**하는 제안을 포함합니다. milestone 명명은 세 core member 합의 대상이며, 합의 시 A 착수 PR에서 README roadmap·DESIGN_DECISIONS §2·CONTRIBUTING·PRODUCT_DIRECTION §11의 해당 명칭에 P0.4를 병기해 문서 정합을 맞춥니다.

P0.4는 새 기능을 추가하지 않고 **P0.3이 정렬한 product model 위에서 화면을 제품 방향에 맞게 재구성**하는 단계입니다. 핵심 원칙(PRODUCT_DIRECTION §11): 화면 수를 줄이고, 사용자가 domain 개념을 학습할 필요가 없게 하며, 주 행동을 화면당 하나로 두고, 설명보다 행동 중심의 UI를 지향합니다.

- 제품 방향: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11
- 공통 작업 규칙: [WORKFLOW.md](WORKFLOW.md)
- P0.3 baseline과 잔여 sign-off: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md), [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md)
- 후속 P1 계획(P0.4 결과가 입력): [P1_IMPLEMENTATION_PLAN.md](P1_IMPLEMENTATION_PLAN.md)
- CI 사용량 소진 기간 임시 운영: [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md) (복구 시 폐기)

> 개정 이력: 2026-08-21 초안 작성 — P1 계획 초안의 "시작 전 선행 단계" 절에서 분리하고 P0.4 명명을 제안.

## 시작 전제

- P0.3은 **잠정 계속(provisional continuation)** 상태에서 P0.4를 시작할 수 있습니다: 원격 full gate의 UI 실패 2건은 test 준비 상태 판정 결함으로 확정되어 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 수정하며, 원격 재검증과 VoiceOver 수동 확인은 보류 항목으로 이월되어 있습니다(기록은 release gate 문서와 ledger 소유). P0.3 완료 선언은 원격 full 재실행 후에 합니다.
- Actions 사용량 소진 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 merge-less queue와 local 대체 검증 규율을 따릅니다. **Queue 순서상 P0.4 작업은 PR #16 뒤에 위치합니다** (#16이 UI test 파일을 선점).

## 범위와 묶음

### A — 구조 분리 refactor (`refactor/split-event-browsing-tabs`)

동작 무변경 분리로 B·C의 diff 충돌 면적을 줄입니다.

- `EventBrowsingTabs.swift`(약 103KB)에서 scheduling 생성 flow view 군(파일의 약 70%)을 별도 파일로, 홈/모임 tab root를 각각의 파일로, 공용 지원 타입(route·presentation·ordering·요약 row)을 작은 지원 파일로 분리
- 이미 분리되어 있는 `EventCreation.swift`(model)과의 짝을 유지
- Acceptance: **동작 무변경** — 기존 UI 테스트 green, V2 golden byte 불변, `swift-format lint` 통과

### B — 홈 3-섹션 재편

- 홈을 **내 그룹 / 예정된 활동 / 일정 조율 중** 3-섹션으로 재편 (`GroupDetailRoot`의 3-섹션 List 패턴이 동작하는 템플릿)
- 현재 흩어져 있는 소재의 이동: 내 그룹(모임 탭 GroupEntryStrip), 예정된 활동(모임 탭 목록), 일정 조율 중(그룹 상세 내부 섹션)
- 탭 구조 축소 결정 포함: 홈과 모임 탭의 중복을 해소하고 화면 수를 줄이는 최종 탭 구성은 이 묶음의 설계 결정으로 확정(세 명 공유 대상 — navigation 구조 변경)

### C — 화면 흐름 정리

- 활동 상세: 주 행동을 `참여하기/참여 취소` 하나로 유지·강화, 부가 행동 정리
- 일정 만들기 → 추천 → 확정 flow의 화면 수 축소, 죽은 진입점·중복 진입 경로 제거
- When2meet-style grid가 보조 availability editor 위치를 유지하는지 확인(신규 개발 없음)
- domain 용어 노출 제거: 사용자 문구를 행동 중심으로

### D — UI 테스트 재정렬

- 20개 UI 테스트의 accessibility identifier·navigation 가정 재작성 (B·C의 재편 반영)
- 접근성 audit 대상 화면 목록 갱신, Dynamic Type·light/dark 확인
- **P0.2 release gate의 미체크 UX·접근성 항목 승계** 실행·기록

### E — 사용자 검증

- Polish 빌드로 **실제 사용자 검증**을 실행하고 기록합니다: 두 핵심 flow(활동 참여하기, 일정 조율)의 과업 수행 관찰, 이해 장애 지점, 화면 이동 횟수
- 기록 양식: 참가자 수·과업·관찰 결과·결정 필요 사항. 이 결과가 **P1 계획의 A~F 범위를 재확정하는 공식 입력**입니다([P1_IMPLEMENTATION_PLAN.md](P1_IMPLEMENTATION_PLAN.md) 선행 단계)

## 명시적 제외

- durable schema 변경 일절 — V2 유지, V2 golden byte 불변이 각 PR의 merge 조건
- 새 기능·새 domain 개념 (P1 소유: 인증, backend, multi-user availability 등)
- P1 항목의 선행 구현(placeholder 금지) — 진입점 자리만 설계에 반영하고 코드로 만들지 않음
- SchedulingEngine·persistence·repository 변경

## 완료 판정

1. 두 제품 flow(활동 직접 생성·참여, 일정 조율·확정)가 재구성된 화면에서 회귀 없이 완주
2. 홈 3-섹션과 축소된 화면 구조가 PRODUCT_DIRECTION §11의 원칙(행동 중심, 화면당 주 행동 1개)을 충족
3. 전체 회귀(engine·unit·UI)와 접근성·appearance 확인 — Actions 가용 시 Xcode Gate, 소진 기간에는 ledger의 local 대체 검증 기록
4. 사용자 검증 기록이 존재하고 P1 범위 재확정 입력으로 전달됨
5. 문서 정합: P0.4 명명 병기(README·DESIGN_DECISIONS·CONTRIBUTING·PRODUCT_DIRECTION), 화면 구조 변경의 DESIGN_DECISIONS 기록

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). UI 변경이 중심이므로 각 묶음에서 직접 실행·주요 화면 확인을 병행하고, 실행하지 않은 검증을 성공으로 기록하지 않습니다. Actions 소진 기간의 대체 검증과 provenance 기록은 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)를 따릅니다.
