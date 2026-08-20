# CI Outage Ledger — GitHub Actions 사용량 소진 기간 운영

> **이 문서는 임시 운영 ledger입니다. GitHub Actions 사용량이 복구되어 정상 CI 운영이 재개되면 아래 "복구 절차"를 수행한 뒤 이 문서를 삭제합니다.** 정상 CI 규율은 [WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"가 소유하며, 이 ledger는 그 규율을 대체하는 것이 아니라 실행 불가 기간의 대체 절차와 검증 provenance를 기록합니다.

## 상태

- 2026-08-20 macOS Xcode Gate `full` 실행(run #32375764319 등)으로 Actions 사용량이 소진되었습니다. 이후 run은 runner 배정 전에 거부됩니다(2026-08-20 run #32380688330 Xcode Gate 4초 실패, run #32380677813 PR Quick Gate 4초 실패 — step 0개 실행).
- Required check인 PR Quick Gate도 실행되지 않으므로 이 기간에는 **어떤 PR도 정상 절차로 merge할 수 없습니다.**
- **P0.3 상태 — 잠정 계속(provisional continuation)**: 동일 사양 local full clean gate 기록은 계속 진행의 근거일 뿐 **sign-off 완료가 아닙니다.** 원격 Xcode Gate `full` 재실행 전까지 P0.3 완료를 선언하지 않습니다. 실제 VoiceOver 수동 확인은 Actions 소진과 **무관하게** 실행 가능한 별도 보류 항목입니다.

## 운영 규율 (소진 기간)

1. **`main` merge 중단.** 이 기간에는 어떤 PR도 merge하지 않습니다.
2. **Local integration queue**: local 전용 branch `integration/pre-verified`(`origin/main` `637f3e1`에서 시작)에 review가 끝난 branch를 아래 순서대로 local squash로 쌓고, 의존 작업은 그 tip에서 시작합니다. stacked PR 기본 금지에 대한 명시적 임시 예외입니다.
   - Queue 순서: [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)(UI gate sheet 전환 대기) → P0.4-A 구조 분리 refactor → P0.4 B~E → 이후 작업. #16이 UI test 파일을 선점하므로 순서를 바꾸지 않습니다.
   - **Queue 기록(복구 재구성 정보)**: 항목을 integration에 쌓을 때마다 아래 "Queue 기록" 표에 source branch의 base SHA와 tip SHA, integration에 만들어진 squash SHA, 검증을 수행한 SHA, 그리고 복구 시 사용할 `git rebase --onto <새 main> <선행 squash SHA>` 경계(또는 cherry-pick할 commit 범위)를 기록합니다. 이 기록이 없으면 복구 rebase가 이미 merge된 선행 변경을 다시 replay할 수 있습니다.
3. **Push·공유 규칙**: origin에는 **`origin/main`에서 직접 분기한 독립 branch만** 일반 branch로 push합니다. `integration/pre-verified` tip에서 분기한 의존 branch를 일반 branch로 push하면 선행 local squash commit이 ancestor로 원격에 노출되므로 금지합니다. 팀원 간 공유가 필요한 의존 작업은 **원격 `draft/` namespace**(예: `draft/<slug>`)로 push할 수 있습니다 — `draft/*`는 PR·merge 대상이 아니며, 복구 시 queue 기록의 경계로 `rebase --onto`해 clean branch를 재절단한 뒤 일반 branch로 다시 push합니다. `integration/pre-verified` 자체는 push하지 않습니다.
4. **Local 대체 검증** (각 branch/PR마다 실행하고 아래 provenance 표에 기록):
   - Quick Gate 대체: `git diff --check $(git merge-base origin/main HEAD)...HEAD` (명시적 범위 — 인자 없는 `git diff --check`는 clean tree에서 아무것도 검사하지 않음) + `Packages/SchedulingEngine`에서 `swift test`
   - unit 대체: `xcodebuild ... -only-testing:MoyeobaTests test` (README 검증 절의 명령)
   - UI 변경 시: 관련 UI test 대상 실행
   - Push 가능한 독립 branch의 PR은 평소대로 올려 review를 진행하되 check 실패 상태로 두고, 본문에 "CI 소진으로 dispatch 보류"를 명시합니다.

## 복구 절차 (사용량 복구 확인 후, 순서 고정)

1. **최우선 — PR #16 단독 원격 검증**: #16을 최신 `main`에 rebase한 뒤 `pr_number=16`으로 Xcode Gate **`full`** 실행. 다른 queue 항목과 합치기 전에 단독으로 실행해야 수정 효과를 분리해 판정할 수 있습니다. 통과 후 **head/base가 실행 시점과 불변임을 확인하고** merge합니다.
2. **P0.3 완료 경로**: PR full은 synthetic merge에 대한 검증이므로 release gate 기준("최신 `main`에서 실행")의 원칙적 이행은 **merge 직후 `main`에서 Xcode Gate `full`을 1회 더 실행**하는 것입니다. 다만 squash merge의 결과 tree는 검증된 synthetic merge tree와 동일할 수 있으므로(`git diff <synthetic merge SHA> main`이 비어 있으면 byte-동일), 팀이 release gate 문서의 기준 문구를 "tree 동일성 확인 시 PR full 기록 승계 가능"으로 개정하면 이 재실행(약 280 과금분)을 생략할 수 있습니다 — 개정 없이는 생략하지 않습니다.
3. **VoiceOver 수동 확인을 실행·기록**합니다(그룹 상세·활동 만들기·일정 만들기의 focus 순서·label·hint·primary action). 2와 3이 모두 기록된 뒤에야 **P0.3 완료를 선언**합니다.
4. **Queue의 각 후속 PR을 순서대로**: queue 기록의 경계로 최신 `main`에 `rebase --onto` → push → PR Quick Gate(자동) → **code PR은 `pr_number` 지정 Xcode Gate `unit` 통과 확인** (WORKFLOW의 merge discipline 그대로 — 마지막 PR에서만 unit을 돌리는 축약은 WORKFLOW와 충돌하므로 하지 않음) → merge → 다음 PR. 문서만 변경한 PR은 Xcode Gate 생략 가능.
5. **당시 진행 중이던 milestone의 gate가 요구하는 시점에 `main`에서 Xcode Gate `full`**(milestone 판정 기록).
6. **이 문서를 삭제하는 commit을 만들고 merge합니다.** 같은 commit에서 **P1·P0.4 계획 등 이 문서로의 inbound link를 모두 제거**해 깨진 링크를 남기지 않습니다. `integration/pre-verified`와 `draft/*`도 함께 삭제합니다.

## Queue 기록

| 항목 | source base SHA | source tip SHA | integration squash SHA | 검증 SHA | 복구 경계 (`rebase --onto` 기준) |
|---|---|---|---|---|---|
| (integration에 쌓을 때 기록) | | | | | |

## 검증 provenance

실행한 검증만 기록합니다. 실행하지 않은 검증을 성공으로 기록하지 않습니다.

| 일시 | 대상 (branch/SHA) | 검증 | 결과 | 비고 |
|---|---|---|---|---|
| 2026-08-20 | `fix/ui-gate-sheet-transition-waits` `275ac4f` (PR #16) | 수정한 UI test 2건 local 실행, `swift-format lint --strict`, `git diff --check` | 2/2 통과(56.2초/167.5초), lint 통과, 통과 | 환경: macOS 26.5, Xcode 26.6, iPhone 17 Pro/iOS 26.5. local 통과는 수정의 증거가 아님(원격 전용 결함) — PR #16 본문 기록. **이 ledger 규율의 나머지 대체 검증(engine `swift test`, `-only-testing:MoyeobaTests`, merge-base 명시 범위 diff)은 아직 실행·기록되지 않음 — integration 편입 전 보완 필요** |
| 2026-08-21 | `637f3e1` (수정 전) | 부하(CPU 7/8) 하 실패 test 10회 반복 | 10/10 통과 — 재현 실패, 실험 불확정 | P0_3_RELEASE_GATE.md "Local stress A/B" 기록 |

이후 항목은 위 형식으로 추가합니다.
