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
3. **Push 규칙**: origin에는 **`origin/main`에서 직접 분기한 독립 branch만** push합니다. `integration/pre-verified` tip에서 분기한 의존 branch는 push하면 선행 local squash commit이 ancestor로 원격에 노출되므로 **push하지 않고 local에서 리뷰**합니다. integration branch 자체도 push하지 않습니다.
4. **Local 대체 검증** (각 branch/PR마다 실행하고 아래 provenance 표에 기록):
   - Quick Gate 대체: `git diff --check $(git merge-base origin/main HEAD)...HEAD` (명시적 범위 — 인자 없는 `git diff --check`는 clean tree에서 아무것도 검사하지 않음) + `Packages/SchedulingEngine`에서 `swift test`
   - unit 대체: `xcodebuild ... -only-testing:MoyeobaTests test` (README 검증 절의 명령)
   - UI 변경 시: 관련 UI test 대상 실행
   - Push 가능한 독립 branch의 PR은 평소대로 올려 review를 진행하되 check 실패 상태로 두고, 본문에 "CI 소진으로 dispatch 보류"를 명시합니다.

## 복구 절차 (사용량 복구 확인 후, 순서 고정)

1. **최우선 — PR #16 단독 원격 검증**: #16을 최신 `main`에 rebase한 뒤 `pr_number=16`으로 Xcode Gate **`full`** 실행. 다른 queue 항목과 합치기 전에 단독으로 실행해야 수정 효과를 분리해 판정할 수 있습니다. 통과 시 merge — 이것이 P0.3 잔여 sign-off의 원격 full 통과 기록이 됩니다.
2. **Queue의 각 후속 PR을 순서대로**: 최신 `main`에 rebase → push → PR Quick Gate(자동) → **code PR은 `pr_number` 지정 Xcode Gate `unit` 통과 확인** (WORKFLOW의 merge discipline 그대로 — 마지막 PR에서만 unit을 돌리는 축약은 WORKFLOW와 충돌하므로 하지 않음) → merge → 다음 PR. 문서만 변경한 PR은 Xcode Gate 생략 가능.
3. **최종 `main`에서 Xcode Gate `full` 1회**: milestone 판정 기록(P0.3 완료 선언 근거 재확인 + 당시 진행 중이던 milestone의 gate).
4. VoiceOver 수동 확인 등 남은 보류 항목의 상태를 release gate 문서에서 재확인.
5. **이 문서를 삭제하는 commit을 만들고 merge합니다.** `integration/pre-verified`도 함께 삭제합니다.

## 검증 provenance

실행한 검증만 기록합니다. 실행하지 않은 검증을 성공으로 기록하지 않습니다.

| 일시 | 대상 (branch/SHA) | 검증 | 결과 | 비고 |
|---|---|---|---|---|
| 2026-08-20 | `fix/ui-gate-sheet-transition-waits` (PR #16) | 수정한 UI test 2건 local 실행, `swift-format lint --strict`, `git diff --check` | 2/2 통과(56.2초/167.5초), lint 통과, 통과 | 환경: macOS 26.5, Xcode 26.6, iPhone 17 Pro/iOS 26.5. local 통과는 수정의 증거가 아님(원격 전용 결함) — PR #16 본문 기록 |
| 2026-08-21 | `637f3e1` (수정 전) | 부하(CPU 7/8) 하 실패 test 10회 반복 | 10/10 통과 — 재현 실패, 실험 불확정 | P0_3_RELEASE_GATE.md "Local stress A/B" 기록 |

이후 항목은 위 형식으로 추가합니다.
