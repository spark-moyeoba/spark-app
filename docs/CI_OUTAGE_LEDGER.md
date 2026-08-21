# CI Outage Ledger — GitHub Actions 사용량 소진 기간 운영

> **이 문서는 임시 운영 ledger입니다. GitHub Actions 사용량이 복구되어 정상 CI 운영이 재개되면 아래 "복구 절차"를 수행한 뒤 이 문서를 삭제합니다.** 정상 CI 규율은 [WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"가 소유하며, 이 ledger는 그 규율을 대체하는 것이 아니라 실행 불가 기간의 대체 절차와 검증 provenance를 기록합니다. 소진 기간에도 code를 변경하지 않는 **docs-only PR은 team 합의로 merge**합니다(아래 규율 1의 예외). 이 문서 자체가 그 예외로 먼저 merge되어 이후 절차와 inbound link의 기준을 `main`에 고정합니다. Code PR merge는 사용량 복구 전까지 중단합니다.

## 상태

- 2026-08-20 macOS Xcode Gate `full` 실행(run #32375764319 등)으로 Actions 사용량이 소진되었습니다. 이후 run은 runner 배정 전에 거부됩니다(2026-08-20 run #32380688330 Xcode Gate 4초 실패, run #32380677813 PR Quick Gate 4초 실패 — step 0개 실행).
- Required check인 PR Quick Gate도 실행되지 않으므로 이 기간에는 **code PR을 정상 절차로 merge할 수 없습니다.** 문서 전용 PR은 Quick Gate가 검사할 대상이 없어 규율 1의 예외로 처리합니다.
- **P0.3 상태 — 잠정 계속(provisional continuation)**: 동일 사양 local full clean gate 기록은 계속 진행의 근거일 뿐 **sign-off 완료가 아닙니다.** 원격 Xcode Gate `full` 재실행 전까지 P0.3 완료를 선언하지 않습니다. 실제 VoiceOver 수동 확인은 Actions 소진과 **무관하게** 실행 가능한 별도 보류 항목입니다.

## 운영 규율 (소진 기간)

1. **Code PR merge 중단.** 이 기간에는 code를 변경하는 어떤 PR도 merge하지 않습니다. **예외 — docs-only PR**(2026-08-21 합의): 변경 파일이 문서뿐이면 Quick Gate(`git diff --check` + SchedulingEngine `swift test`)가 검사할 대상이 없으므로 merge할 수 있습니다. Merge 전에 `git diff --name-only origin/main...HEAD`로 Swift·workflow·project 파일이 없음을 확인하고, local `git diff --check` 결과와 함께 아래 provenance 표에 기록합니다.
2. **Local integration queue**: local 전용 branch `integration/pre-verified`(`origin/main` `637f3e1`에서 시작)에 review가 끝난 branch를 아래 순서대로 local squash로 쌓고, 의존 작업은 그 tip에서 시작합니다. stacked PR 기본 금지에 대한 명시적 임시 예외입니다.
   - Queue 순서: [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)(UI gate sheet 전환 대기) → P0.4-A 구조 분리 refactor → P0.4 B~E → 이후 작업. #16이 UI test 파일을 선점하므로 순서를 바꾸지 않습니다. 문서 전용 PR(ledger, P0.4 계획, 사용자 검증 결과로 재확정한 P1 계획)은 규율 1의 docs-only 예외로 이 queue를 거치지 않고 `ledger → P0.4 → P1` 순서로 직접 merge합니다.
   - **Queue 기록(복구 재구성 정보)**: 항목을 integration에 쌓기 전에 아래 "Queue 기록" 표에 source branch의 base/tip SHA, integration parent SHA, 검증 SHA, 공유한 draft ref/exact tip과 review 상태를 먼저 기록합니다. Squash 생성 직후 생성된 integration squash SHA와 복구 경계를 같은 행에 보완하며, 이 기록이 끝나기 전에는 다음 queue 항목을 시작하지 않습니다. 이미 merge된 선행 변경을 다시 replay하지 않도록 final main SHA 매핑까지 유지합니다.
3. **Push·공유 규칙**: origin에는 **`origin/main`에서 직접 분기한 독립 branch만** 일반 branch로 push합니다. `integration/pre-verified` tip에서 분기한 의존 branch를 일반 branch로 push하면 선행 local squash commit이 ancestor로 원격에 노출되므로 금지합니다. 팀원 간 공유가 필요한 의존 작업은 **원격 `draft/` namespace**(예: `draft/<slug>`)로 push할 수 있습니다 — `draft/*`는 PR·merge 대상이 아니며, exact ref와 tip을 queue 표에 기록해 review 대상을 고정합니다. 복구 시 기록된 경계로 `rebase --onto`해 clean branch를 재절단한 뒤 일반 branch로 다시 push합니다. `integration/pre-verified` 자체는 push하지 않습니다.
4. **Local 대체 검증** (각 branch/PR마다 실행하고 아래 provenance 표에 기록):
   - Quick Gate 대체: `git diff --check $(git merge-base origin/main HEAD)...HEAD` (명시적 범위 — 인자 없는 `git diff --check`는 clean tree에서 아무것도 검사하지 않음) + `Packages/SchedulingEngine`에서 `swift test`
   - unit 대체: `xcodebuild ... -only-testing:MoyeobaTests test` (README 검증 절의 명령)
   - UI 변경 시: 관련 UI test 대상 실행
   - Push 가능한 독립 branch의 PR은 평소대로 올려 review를 진행하되 check 실패 상태로 두고, 본문에 "CI 소진으로 dispatch 보류"를 명시합니다.
   - 이 local 기록은 `local-preverified` 상태만 부여합니다. macOS의 package test는 Ubuntu Swift 6.3.3 Quick Gate와 실행 환경이 다르므로 복구 후 원격 Quick Gate를 생략하지 않으며, local 결과만으로 milestone 완료를 선언하지 않습니다.

## 복구 절차 (사용량 복구 확인 후, 순서 고정)

0. **Ledger 고정 — 완료**: 이 문서는 규율 1의 docs-only 예외로 2026-08-21에 `main`에 merge되어, 이후 절차의 provenance 기준과 `ledger → P0.4 → P1` 문서 순서가 이미 고정되어 있습니다. 복구 시점에 이 단계를 다시 수행하지 않고 1로 진행합니다.
1. **최우선 — PR #16 단독 원격 검증**: #16을 최신 `main`에 rebase → 자동 PR Quick Gate 통과 확인 → `pr_number=16`으로 Xcode Gate **`full`** 실행. 다른 queue 항목과 합치기 전에 단독으로 실행해야 수정 효과를 분리해 판정할 수 있습니다. Run URL과 실행 당시 base SHA·head SHA·synthetic merge SHA를 provenance에 기록하고, merge 직전에 세 값이 현재 PR과 불변임을 확인한 뒤 merge합니다.
2. **P0.3 완료 경로**: PR full은 synthetic merge에 대한 검증이므로 release gate 기준("최신 `main`에서 실행")의 원칙적 이행은 **merge 직후 실제 main SHA를 기록하고 그 SHA에서 Xcode Gate `full`을 1회 더 실행**하는 것입니다. 비용 절감을 위해 tree 동일성 승계를 사용하려면 **PR #16 full 전에** 팀이 release gate 문구를 "검증된 synthetic merge와 실제 squash-merge tree가 동일하면 PR full 기록 승계 가능"으로 개정하고 PR을 그 새 base에 rebase해야 합니다. 이후 실제 squash-merge main SHA를 고정해 `git diff --exit-code <synthetic-merge-sha> <actual-main-sha> --`가 빈 결과임을 기록한 경우에만 main full 재실행을 생략할 수 있습니다. 기준 개정이나 exact-SHA 비교 기록이 없으면 생략하지 않습니다.
3. **VoiceOver 수동 확인을 실행·기록**합니다(그룹 상세·활동 만들기·일정 만들기의 focus 순서·label·hint·primary action). 2와 3이 모두 기록된 뒤에야 **P0.3 완료를 선언**합니다.
4. **Queue의 각 후속 PR을 순서대로**: queue 표의 integration parent를 경계로 `git rebase --onto <latest-main> <integration-parent-sha> <source-tip-or-draft-ref>` → clean branch 재절단·push → PR Quick Gate(자동) → **code PR은 `pr_number` 지정 Xcode Gate `unit` 통과 확인** (WORKFLOW의 merge discipline 그대로 — 마지막 PR에서만 unit을 돌리는 축약은 하지 않음) → merge → 실제 main SHA를 queue 표에 매핑 → 다음 PR. 문서만 변경한 PR은 Xcode Gate를 생략할 수 있습니다.
5. **당시 진행 중이던 milestone의 gate가 요구하는 시점에 실제 `main` SHA에서 Xcode Gate `full`**을 실행합니다. Outage 중 local full은 이 milestone 판정을 대체하지 않습니다.
6. **Ledger cleanup**: 삭제 전에 `main`, 모든 open PR과 queue/draft tip에서 `CI_OUTAGE_LEDGER.md` inbound link를 검색합니다. 이 문서를 삭제하는 commit에서 `main`의 inbound link를 함께 제거하고, 미merge branch는 link 제거 후 rebase하지 않으면 merge하지 않습니다. Queue의 source/integration/final-main SHA 매핑을 완료한 뒤 **표에 기록된 outage용 draft ref만** 별도 branch-delete 동작으로 제거하고, local `integration/pre-verified`도 제거합니다. Git commit과 local/remote ref 삭제는 별도 동작이며 실행 결과를 기록합니다.

## Queue 기록

| 항목 | source base/tip SHA | integration parent/squash SHA | 검증 SHA | shared draft ref/tip | review 상태 | 복구 경계·final main SHA |
|---|---|---|---|---|---|---|
| (편입 전 선행 정보 기록 → squash 직후 나머지 보완) | | | | | | |

## 검증 provenance

실행한 검증만 기록합니다. 실행하지 않은 검증을 성공으로 기록하지 않습니다.

원격 run은 run URL과 `base SHA / head SHA / synthetic merge SHA`를 필수로 기록합니다. Merge 후에는 actual main SHA와, tree-equivalence 예외를 사용했다면 exact-SHA diff 결과도 같은 provenance에 남깁니다.

| 일시 | 대상 (branch/SHA) | 검증 | 결과 | 비고 |
|---|---|---|---|---|
| 2026-08-20 | code-under-test `70093af` / 현재 PR tip `275ac4f` (PR #16, docs-only delta) | 수정한 UI test 2건 local 실행, `swift-format lint --strict`, 인자 없는 `git diff --check` | 2/2 통과(56.2초/167.5초), lint 통과, bare diff 통과 | `70093af..275ac4f`는 `docs/P0_3_RELEASE_GATE.md`만 변경. 환경: macOS 26.5, Xcode 26.6, iPhone 17 Pro/iOS 26.5. local 통과는 원격 전용 결함 수정의 증거가 아님. **engine `swift test`, `-only-testing:MoyeobaTests`, merge-base 명시 범위 diff는 아직 실행·기록되지 않았으며 integration 편입 전에 exact tip에서 보완해야 함** |
| 2026-08-21 | `637f3e1` (수정 전) | 부하(CPU 7/8) 하 실패 test 10회 반복 | 10/10 통과 — 재현 실패, 실험 불확정 | P0_3_RELEASE_GATE.md "Local stress A/B" 기록 |
| 2026-08-21 | `docs/ci-outage-ledger` (PR #17), `docs/p0-4-implementation-plan` `64c6936` (PR #18) | `git diff --name-only origin/main...HEAD`로 docs-only 확인, `git diff --check $(git merge-base origin/main HEAD)...HEAD` | 두 branch 모두 변경 파일이 `docs/*.md`뿐, diff --check 통과 | 규율 1의 docs-only 예외로 merge. Quick Gate는 Actions 소진으로 미실행이며 검사 대상(Swift·workflow·project 파일)이 없음 |

이후 항목은 위 형식으로 추가합니다.
