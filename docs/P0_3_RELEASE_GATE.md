# P0.3 Release Gate

이 문서는 2026-08-20 `test/p0-3-release-gate` 브랜치에서 실행한 P0.3 E 검증을 기록합니다. 기준 `main` commit은 P0.3 D merge `454b8b6`이며, 아래 local 결과는 이 commit 위의 E 변경 전체를 포함합니다. 실행하지 않은 항목이나 실패한 원격 gate는 통과로 간주하지 않습니다.

## 현재 판정

**Local 자동 gate는 통과했지만 P0.3 전체 완료 판정은 보류합니다.** E 변경을 merge한 최신 `main`에서 수동 `workflow_dispatch` 전체 gate가 통과해야 합니다. 실제 VoiceOver를 켠 순차 탐색도 아직 실행하지 않았습니다.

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

## 남은 최종 gate

- [ ] E 변경을 merge한 최신 `main`에서 `workflow_dispatch`를 실행해 package/build/unit/UI 전체 통과 기록 남기기
- [ ] 실제 VoiceOver를 켜고 그룹 상세, 활동 만들기, 일정 만들기의 focus 순서·label·hint·primary action 탐색 확인

두 항목이 완료되기 전에는 P0.3을 release-ready 또는 완료로 판정하지 않습니다. P0.2의 실기기 Calendar 권한·System Calendar editor·Data Protection 검증은 기존 [P0.2 release gate](P0_2_RELEASE_GATE.md)의 별도 미완료 항목으로 유지합니다.
