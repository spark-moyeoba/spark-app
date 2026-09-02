# P0.3 Release Gate

이 문서는 2026-08-20 `test/p0-3-release-gate` 브랜치에서 실행한 P0.3 E 검증을 기록합니다. 기준 `main` commit은 P0.3 D merge `454b8b6`이며, 아래 local 결과는 이 commit 위의 E 변경 전체를 포함합니다. 실행하지 않은 항목이나 실패한 원격 gate는 통과로 간주하지 않습니다.

## 현재 판정

**P0.3 자동 gate는 통과했지만 전체 완료 판정은 보류합니다.** PR #16의 최신 synthetic merge에서 Xcode Gate `full`이 통과했고, squash merge된 실제 `main`과 exact tree 동일성 및 first-parent 조건을 확인해 그 기록을 승계했습니다. 실제 VoiceOver를 켠 순차 탐색은 아직 실행하지 않았습니다.

## 검증 환경

- macOS 26.5 (`25F71`)
- Xcode 26.6 (`17F113`), Swift 6.3.3
- iPhone 17 Pro Simulator, iOS 26.5 (`23F77`)
- 기준 `main`: `454b8b6b366595b51005ce6f8618fa868262836d`

## Local 자동 gate

| Gate | 결과 |
|---|---|
| `SchedulingEngine` package test | 32/32 통과 |
| Debug clean build | 통과 |
| App unit test | 193/193 통과 (`P03E-Full-Unit-Review-Final-20260820.xcresult`) |
| 최종 통합 UI suite | 20/20 통과, 0 skipped (`P03E-Full-UI-Review-Final-20260820.xcresult`) |
| P0.3 V2 golden·transient metadata test | 전체 unit suite에서 통과; session fixture 보강 후 forbidden-key 단독 1/1 통과 (`P03E-Forbidden-Session-Escalated-20260820.xcresult`) |
| 실제 조율 session 접근성 targeted UI test | 1/1 통과, 166.0초 (`P03E-Accessibility-Complete-20260820.xcresult`) |
| CI 실패 경계 targeted UI test | 1/1 통과, 56.2초 (`P03E-NoCandidates-Semantic-Session-Final-20260820.xcresult`) |
| `swift-format lint --strict` (변경 Swift 파일) | 통과 |
| `git diff --check` / CI YAML parse | 통과 |

`testV2GoldenPayloadIsCanonicalAndDeterministic`는 P0.3의 최종 durable root를 정확한 단일 JSON 문자열로 고정하고, 같은 snapshot을 두 번 encode한 byte가 동일하며 decode 결과가 원본과 같은지 확인합니다. Golden에는 role 있는 그룹, Schedule와 busy interval, location·capacity·`attending/waitlisted`·waitlist lifecycle을 가진 Event, `rescheduleOf`와 재개 입력 전체를 가진 SchedulingSession이 포함됩니다.

`testV2PayloadRecursivelyExcludesTransientCalendarAndRecommendationMetadata`는 재개 입력이 채워진 실제 SchedulingSession을 포함한 snapshot을 encode합니다. Session의 durable child key가 존재하는지 먼저 확인한 뒤 Calendar 원문, materialized candidate, 추천 결과와 선택 candidate 같은 파생 metadata가 V2에 들어가지 않음을 재검증하므로 빈 `sessions` 배열로 자동 통과하지 않습니다. 이 gate 이후 durable shape 변경은 기존 V2를 수정하지 않고 V3 DTO와 명시적 migration 또는 typed unsupported 경로로 처리합니다.

## 제품 흐름 회귀

| 완료 기준 | 자동 검증 근거 |
|---|---|
| 활동 직접 생성, 참여하기·참여 취소, 이름 명단 | `testDirectActivityCreationAndParticipationRoundTrip`, `ActivityCreationTests`, `EventRepositoryTests` |
| 정원 활동의 직접 참여 제한과 waitlist lifecycle | `testCapacityFullJoinThenWaitlistRoundTrip`, offer 승인·거절·만료 UI tests, `EventRepositoryTests` |
| 정원 없는 활동은 waitlist 없이 참여로 완결 | `testEventAllowsCreatorAbsenceAndUnlimitedCapacity`, V2 nil capacity canonical test |
| 세 policy 추천과 운영진 전원 hard constraint | `EventCreationTests`의 policy compile·변경·all-organizers 경계, SchedulingEngine 32 tests |
| 일정 만들기 → 추천 → 확정 → 홈·모임·상세 반영 | `testSchedulingCreationHappyPathAppearsAcrossEventsHomeAndDetail` |
| 후보 없음에서 draft 보존, durable 세션 재개·취소 | `testEventCreationNoCandidatesPreservesDraftAndCancels`, `SchedulingSessionTests` |
| 기존 활동 재조율과 취소 | `testCreatorEditsKeepsThenReschedulesCandidateAndCancelsEvent`, atomic reschedule session tests |
| 시간표·Calendar busy·availability override | scheduling form·Calendar fallback UI tests, `AppleCalendarIntegrationTests` |
| V1/unsupported/corrupt recovery와 V2 재실행 복원 | legacy·unsupported·corrupt·persisted schedule UI tests, `AppPersistenceTests` |
| 사람 단위 필수 참석 개념 제거 | production UI/source 문구 scan과 V2 forbidden-key assertions; engine adapter 내부의 policy 파생 required set만 유지 |

## 접근성·appearance

`testP03CoreScreensPassAccessibilityAuditAtLargestDynamicType`는 실제 `UICTContentSizeCategoryAccessibilityXXXL`로 다음 화면을 Light/Dark 각각 실행합니다.

- 그룹 상세의 활동·일정 조율 중·구성원 구간
- 활동 만들기
- 일정 만들기

그룹 상세는 UI-test 전용 scenario로 실제 coordinating session을 seed해 빈 상태가 아니라 session row를 직접 검사합니다. 활동 row에는 다른 진입점과 같은 큐레이션된 value·hint를 적용하고, session row는 장식 image를 숨긴 뒤 상태·기한·재개 가능 여부를 하나의 label/value/hint 계약으로 제공합니다. UI-test fixture는 production의 `standard(relativeTo:)` 첫 실행 seed와 분리되며 unit test가 standard seed의 빈 session 목록을 고정합니다.

렌더된 화면에서 `.sufficientElementDescription`, `.textClipped`, `.trait` 감사를 수행하고, 실제 session row와 app-owned section header가 기본 크기보다 XXXL에서 커졌는지 확인했습니다. 구성원 row는 완전히 화면 안에 scroll한 뒤 label과 frame을 직접 검증하고, 부분 노출된 다음 List cell 때문에 생기는 audit false positive를 피하기 위해 해당 후속 구간의 `.textClipped`만 제외합니다. 두 그룹 Picker는 정확히 label `그룹`, value `캠퍼스 프로젝트`로 노출되는지 고정합니다. 상태는 색상만이 아니라 text·symbol·action label로 전달되며, Light/Dark screenshot은 xcresult attachment에 보존됩니다.

이 검증은 VoiceOver가 사용할 label과 trait의 자동 계약을 확인하지만 실제 VoiceOver를 켠 focus 순서·hint·gesture 탐색을 대신하지는 않습니다. 해당 수동 확인은 최종 sign-off 전 남은 항목입니다.

## GitHub Actions 수동 dispatch

[workflow run #32222725459](https://github.com/spark-moyeoba/spark-app/actions/runs/32222725459)을 당시 최신 `main`인 `454b8b6b366595b51005ce6f8618fa868262836d`에서 실행했습니다.

- SchedulingEngine, clean build와 app unit test는 통과했습니다.
- 전체 UI step은 `testEventCreationNoCandidatesPreservesDraftAndCancels` 한 건에서 실패했습니다.
- 실패 job 재실행도 같은 한 건에서 실패했습니다.
- 같은 환경 사양의 local Simulator에서는 해당 test 단독 1/1과 최종 UI suite 20/20이 통과했습니다.

원격 log에는 실패한 test 이름만 있고 assertion·screenshot·xcresult artifact가 없어 production 결함인지 runner timing인지 판정할 증거가 부족합니다. 따라서 test의 navigation 경계를 공용 scroll-aware `tap`과 10초 state transition 대기로 강화했고, 수동 UI workflow가 실패하면 같은 step에서 xcresult test tree를 출력하도록 CI를 보강했습니다. 진단용 `xcresulttool` 자체가 실패하더라도 warning만 남기고 원래 UI test exit code로 종료하므로 원래 실패 원인이 진단 경로에 덮이지 않습니다.

### E merge 이후 재실행 (2026-08-20)

E 변경을 merge한 `main` `80eb3b5`에서 [workflow run #32346135043](https://github.com/spark-moyeoba/spark-app/actions/runs/32346135043)을 실행했습니다.

- SchedulingEngine, clean build와 app unit test는 통과했습니다.
- 전체 UI step은 19개 통과, 1개 실패로 exit 65였습니다.
- 실패는 다시 `testEventCreationNoCandidatesPreservesDraftAndCancels` 한 건이며, 이번에는 보강한 진단이 동작해 정확한 위치를 확보했습니다.
- E에서 추가한 `testP03CoreScreensPassAccessibilityAuditAtLargestDynamicType`는 CI에서 3분 38초에 통과했습니다. `coordinating-session` scenario도 원격에서 정상 동작합니다.

```text
MoyeobaUITests.swift:976: XCTAssertEqual failed:
("XCTWaiterResult(rawValue: 2)") is not equal to ("XCTWaiterResult(rawValue: 1)")
```

`XCTWaiterResult`는 `Completed = 1`, `TimedOut = 2`이므로 `세션 취소`를 탭한 뒤 조율 세션 row의 `exists == false`가 10초 안에 성립하지 않았다는 뜻입니다. 직전 두 실패에는 assertion 기록이 없어 test 이름만 같을 뿐 동일한 지점이었다고 확정할 수 없습니다.

이 실패에 대해 추가로 실행한 검증은 다음과 같습니다.

| 검증 | 결과 |
|---|---|
| 같은 사양 local Simulator에서 해당 test `-test-iterations 5 -run-tests-until-failure` | 5/5 통과 (54.3–55.1초, 편차 1초 미만) |
| `testGroupDetailShowsOnlyCoordinatingSessionsAndCancellationHidesIt` | 통과 (app unit 193/193에 포함) |

두 번째 test는 `GroupDetailModel.cancel` → `PersistentSchedulingSessionRepository.cancel` → `reload()` 경로가 `coordinatingSessions`를 비우고 durable status를 `cancelled`로 commit하는지 model·repository·store 수준에서 결정적으로 확인합니다. 따라서 취소 자체가 항상 실패하는 종류의 결함은 아닙니다. 다만 이 test는 SwiftUI `Task` 실행, Button action 전달, View 갱신과 XCUI 관찰 경계는 검증하지 않습니다. Local 5/5 통과도 재현 실패의 증거일 뿐 local flake가 없다는 증명은 아닙니다.

현재 확인된 사실은 원격에서 row가 사라지지 않았다는 것뿐입니다. repository 취소 실패, view revision 반영 누락, tap action 전달 실패, XCUI 상태 갱신 지연 중 어느 것인지는 확정하지 못했습니다. Local 재현이 되지 않아 단순 navigation timeout 가능성은 낮아졌지만, production 결함으로 판정하기에는 이릅니다.

### 다음 dispatch를 위한 진단 보강

같은 실패가 반복될 때 원격에서 가설을 좁힐 수 있도록 다음을 추가했습니다.

- `assertDoesNotExist`에 선택적 진단 인자를 두고, 실패 시 `세션을 취소하지 못했어요` alert 유무, `exists`/`isHittable`/`label`, 남은 세션 취소 button 수를 **실패 message 본문**에 넣습니다. 원격 진단 step은 xcresult test tree만 출력해 screenshot·activity가 log에 남지 않으므로, 상태 요약이 message에 들어가야 원격에서 읽힙니다.
- 같은 시점의 screenshot을 attachment로 남기고, UI step 실패 시 result bundle 전체를 `MoyeobaUI-xcresult` artifact로 업로드합니다(보존 14일). 이후 CI 개편으로 이 upload는 Xcode Gate `full`의 `MoyeobaFull-xcresult` artifact(보존 7일)로 이동했습니다.

이 진단으로 alert가 나타나면 `model.cancel`이 false를 반환한 경로로 좁혀집니다. 다만 `cancellationFailure`는 `await` 이후에 설정되므로, alert가 없더라도 repository·reload Task가 아직 끝나지 않았을 가능성이 남아 네 가설이 모두 갈리지는 않습니다.

진단 경로 자체는 실패해야만 실행되므로, 임시 probe test로 실제 동작을 확인한 뒤 probe를 제거했습니다. 확인된 출력은 다음과 같습니다.

```text
XCTAssertEqual failed: ("XCTWaiterResult(rawValue: 2)") is not equal to
("XCTWaiterResult(rawValue: 1)") - probe 대상이(가) 사라지지 않음.
alert 없음, element.exists=true, element.isHittable=true,
element.label=모임, 남은 세션 취소 button=0
```

보강 후 local 재검증: `swift-format lint --strict` 통과, CI YAML parse 통과, 최종 통합 UI suite 20/20 통과(0 skipped, 839.3초).

### 진단 보강 이후 재실행 — 첫 실패 원인 1차 추정 (2026-08-20)

CI를 quick gate와 수동 Xcode Gate로 분리한 뒤(`637f3e1`), `main`에서 Xcode Gate를 `level=full`로 실행했습니다: [workflow run #32375764319](https://github.com/spark-moyeoba/spark-app/actions/runs/32375764319). `full`은 `-testPlan Moyeoba ... clean test`로 unit과 UI를 함께 실행합니다.

결과는 실패이며 UI 2건이 실패했습니다.

| 실패 test | 위치 |
|---|---|
| `testEventCreationNoCandidatesPreservesDraftAndCancels` | `MoyeobaUITests.swift:976` |
| `testP03CoreScreensPassAccessibilityAuditAtLargestDynamicType` | `MoyeobaUITests.swift:319` |

보강한 진단이 동작해 첫 실패의 상태 요약이 원격 log에 남았습니다.

```text
조율 세션 row이(가) 사라지지 않음. alert 없음, element.exists=true,
element.isHittable=false, element.label=[일정 조율 중] 후보 없는 UI 모임,
남은 세션 취소 button=1
```

업로드된 result bundle의 실패 시점 screenshot은 그룹 상세가 아니라 **일정 만들기 sheet**를 보여줍니다. 즉 `세션 취소` 탭이 취소 button이 아니라 그 위의 세션 row에 들어가 form이 다시 열렸고, 세션은 취소되지 않았습니다. `alert 없음`·`isHittable=false`·`남은 취소 button=1`이 모두 이 설명과 일치합니다.

당시 확보한 screenshot과 상태 요약만으로는 첫 실패가 test의 준비 상태 판정 때문이라고 추정했습니다. 같은 test의 첫 form 취소는 sheet가 사라졌는지 확인한 뒤 진행합니다.

```swift
tap(app.buttons["event.creation.cancel"], in: app)
assertDoesNotExist(app.navigationBars["일정 만들기"], timeout: 10)
```

두 번째 form 취소는 이 확인 없이 row의 존재만 봅니다.

```swift
tap(app.buttons["event.creation.cancel"], in: app)
XCTAssertTrue(coordinatingTitle.waitForExistence(timeout: 10))
tap(app.buttons["세션 취소"], in: app)
```

row는 sheet 뒤에서도 `exists == true`이므로 이 대기는 준비 완료 신호가 되지 못합니다. 당시에는 sheet가 아직 닫히는 중에 다음 탭이 진행되고, 좌표가 세션 row로 흘러간다고 해석했습니다. 이 해석은 이후 실제 dismissal 대기를 포함한 PR #16의 2026-09-02 원격 run에서 반증되었습니다. 아래 "CI 복구 후 PR #16 재실행"이 후속 증거와 수정 방향을 소유합니다.

두 번째 실패(`assertLabel("그룹", for: schedulingPicker)`)도 같은 계열입니다. 활동 만들기 sheet를 닫자마자 대기 없이 일정 만들기를 여는 자리이며, 첫 form 취소와 달리 sheet 해제 확인이 없습니다. 다만 이 test에는 상태 진단이 없어 원인을 확정하지는 못했습니다.

수정은 두 자리 모두 sheet 해제를 명시적으로 기다리도록 맞추고, `assertLabel`·`assertValue`가 실패할 때 실제 label·value를 message에 남기도록 했습니다. 후자는 두 번째 실패가 재발할 경우 추정을 확정으로 바꾸기 위한 것입니다. Local에서 두 test 모두 통과했지만, 이 결함은 지금까지 local에서 재현된 적이 없으므로 local 통과는 수정의 증거가 아닙니다. 실제 확인은 원격 gate에서만 가능합니다.

### Local stress A/B — 불확정 (2026-08-21)

GitHub Actions quota 소진으로 원격 gate를 실행할 수 없어, runner 지연을 CPU 부하로 대신해 수정 전후를 비교하려 했습니다. 이 실험은 **수정 전 코드에서 같은 실패가 재현되어야만** 검증력이 생깁니다.

- 수정 전: `637f3e1`을 별도 worktree·derivedData로 준비
- 부하: `yes` 7개(논리 코어 8 − 1), 메모리·디스크 부하 없음
- 실행: `testEventCreationNoCandidatesPreservesDraftAndCancels` 10회, `-run-tests-until-failure`

결과는 **10/10 통과**이며 재현되지 않았습니다. Iteration당 60.5–65.0초로, 부하 없을 때의 약 54초 대비 약 15% 느려지는 데 그쳤습니다.

따라서 수정 후 실행은 하지 않았습니다. 수정 전이 재현되지 않은 조건에서는 수정 후 통과가 새로운 증거가 되지 못하고, 증거처럼 보이는 기록만 남기 때문입니다. 이 실험은 불확정으로 종료합니다.

CPU 부하는 runner 지연의 거친 대리 변수일 뿐입니다. 원격 runner는 CPU 속도 외에 가상화된 simulator, 느린 I/O와 animation 처리에서도 달라, 15% 지연으로는 sheet 해제 경합 구간에 도달하지 못한 것으로 보입니다. 수정의 실제 검증은 여전히 Actions 복구 후 Xcode Gate에서만 가능합니다.

이 결과는 당시 수정 방향을 반증하지 않았지만, 원인 자체를 확정하지도 못했습니다. 이후 실제 dismissal 대기를 포함한 원격 run에서도 같은 화면이 다시 열려, sheet transition만으로는 설명할 수 없다는 것이 확인되었습니다.

### CI 복구 후 PR #16 재실행 — List cell action 경계 보강 (2026-09-02)

Actions 사용량 초기화 후 PR #16을 최신 `main`에 rebase하고 자동 Quick Gate를 통과한 뒤, `pr_number=16`, `level=full`로 [workflow run #33574660003](https://github.com/spark-moyeoba/spark-app/actions/runs/33574660003)을 실행했습니다.

- base SHA: `bda6258d96d731af880bd6967b8df82f7a9bb120`
- head SHA: `d27e2d8bd1c7cee923526592afbd4d9d736d5ef2`
- synthetic merge SHA: `519135c7fd7392c7dad87d4ff1b13a68f62dbc0d`
- SchedulingEngine: 32/32 통과
- 전체 test plan: 213개 중 212개 통과, `testEventCreationNoCandidatesPreservesDraftAndCancels` 1개 실패
- 실패 artifact: `MoyeobaFull-xcresult`(artifact ID `9826714455`)

이 run은 PR #16의 sheet dismissal 대기가 실제로 수행된 뒤에도 동일한 sheet가 다시 열린 것을 activity tree와 합성 이벤트 기록으로 보여 줍니다.

1. 두 번째 `event.creation.cancel` 탭은 `1788308896.711`, `일정 만들기` navigation bar의 `exists == false` 확인은 `1788308899.249`에 완료되었습니다.
2. 고유 identifier의 취소 button `group.detail.session.cancel.33d2eb83-187f-475e-b624-3e2ebe8a2ccc`은 존재하고 hittable한 상태로 확인된 뒤 `1788308902.973`에 탭되었습니다.
3. 합성 이벤트 좌표는 `(56.33, 337.17)`로, 당시 취소 button frame `{{32.0, 329.3}, {48.7, 15.7}}`의 중앙입니다. 재개 row frame `{{32.0, 281.3}, {338.0, 40.0}}`과도 겹치지 않습니다.
4. 그런데 실패 screenshot에는 `일정 만들기` sheet가 다시 나타났고, 취소 실패 alert 없이 원래 session row와 취소 button이 그대로 남았습니다.

따라서 sheet dismissal 대기 부족만을 원인으로 본 1차 추정은 기각합니다. 남은 action 전달 경계는 하나의 SwiftUI `List` cell 안에 있는 두 `Button`의 혼합 style입니다. 재개 button은 `.plain`으로 독립 hit region을 갖지만, destructive 취소 button은 List의 기본 automatic style을 사용하고 있었습니다. 같은 List 안의 승인·거절 독립 action이 이미 사용하는 방식과 맞춰 취소 button에도 `.buttonStyle(.borderless)`를 적용해, cell의 재개 primary action과 취소 action의 hit-testing을 분리합니다. 기존 UI test는 dismissal 확인과 정확한 취소 button 탭 뒤 session row가 사라지는 end-to-end 계약을 계속 담당합니다.

이 변경은 아래 새 head의 synthetic merge Xcode Gate `full` 통과와 actual-main tree-equivalence 확인으로 최종 판정했습니다. 위 실패 run은 원인 교정 근거이며 통과 기록으로 승계하지 않습니다.

### PR #16 full 통과와 actual-main 승계 (2026-09-02)

PR #16의 base `bda6258d96d731af880bd6967b8df82f7a9bb120`, head `9c8b50f18dbaa38d9fb07cdec9ca3e13921f66d9`, synthetic merge `fbd5cb5ec03d6131feddd4e4342098bf42861891`를 고정한 [Xcode Gate full run #33577274570](https://github.com/spark-moyeoba/spark-app/actions/runs/33577274570)이 SchedulingEngine 32/32와 clean 전체 test plan을 통과했습니다.

Merge 직전 세 SHA가 불변임을 확인한 뒤 PR #16을 squash merge했습니다. 실제 `main` `38bb9241635c5939b911f40905a87879a510c654`의 first parent는 검증 base와 같은 `bda6258d96d731af880bd6967b8df82f7a9bb120`이며, 아래 exact-SHA 비교가 빈 결과와 exit 0을 반환했습니다.

```sh
git diff --exit-code fbd5cb5ec03d6131feddd4e4342098bf42861891 38bb9241635c5939b911f40905a87879a510c654 --
```

따라서 아래 승계 계약에 따라 synthetic full을 actual `main` 자동 gate 기록으로 승계했고 중복 full은 실행하지 않았습니다. 상세 provenance는 [CI outage ledger](CI_OUTAGE_LEDGER.md)에 기록합니다.

## PR synthetic full의 actual-main 승계 계약

P0.3에 한해 PR #16의 synthetic merge tree에서 통과한 Xcode Gate `full`은 아래 조건을 **모두** 충족하면 실제 merge 후 `main` tree의 중복 `full`로 승계할 수 있습니다. 이는 동일한 source tree에 같은 자동 gate를 두 번 실행하지 않기 위한 P0.3 전용 예외이며, [WORKFLOW.md](WORKFLOW.md)의 일반 milestone·release candidate `full` 규율을 대체하지 않습니다.

1. 이 승계 계약이 `main`에 포함된 뒤 PR #16을 해당 최신 `main`에 rebase하고, PR Quick Gate를 통과합니다.
2. `pr_number=16`, `level=full`로 Xcode Gate를 실행해 성공하고 run URL·base SHA·head SHA·GitHub synthetic merge SHA를 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)에 기록합니다.
3. Merge 직전에 PR의 base·head·synthetic merge SHA가 검증 시점과 같은지 다시 확인합니다. 하나라도 바뀐 경우 기존 run을 승계하지 않습니다.
4. PR #16을 merge한 즉시 실제 `main` SHA를 고정하고, 그 commit의 first parent가 기록한 base SHA와 같은지 확인합니다. 사이에 다른 `main` commit이 들어갔으면 승계하지 않습니다.
5. `git diff --exit-code <synthetic-merge-sha> <actual-main-sha> --`를 실행해 전체 tree diff가 비었음을 확인하고 exact command·양쪽 SHA·exit 0 결과를 ledger에 기록합니다.

조건 중 하나라도 빠지거나 tree diff가 있으면 승계를 금지하고 actual `main` SHA에서 Xcode Gate `full`을 실행합니다. 승계가 성립해도 실제 VoiceOver 확인과 P0.2에서 이월된 실기기 항목은 자동으로 통과하지 않습니다.

## 남은 최종 gate

- [x] PR #16의 최신 synthetic merge에서 Xcode Gate(`level: full`) 전체 통과 기록을 남기고, merge 후 위 승계 계약의 exact tree 동일성을 기록하거나 actual `main`에서 `full`을 재실행하기 — run #33577274570 통과, actual `main` `38bb924` tree-equivalence 승계 완료
- [ ] 실제 VoiceOver를 켜고 그룹 상세, 활동 만들기, 일정 만들기의 focus 순서·label·hint·primary action 탐색 확인

남은 VoiceOver 항목이 완료되기 전에는 P0.3을 release-ready 또는 완료로 판정하지 않습니다. P0.2의 실기기 Calendar 권한·System Calendar editor·Data Protection 검증은 기존 [P0.2 release gate](P0_2_RELEASE_GATE.md)의 별도 미완료 항목으로 유지합니다.
