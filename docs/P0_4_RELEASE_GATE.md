# P0.4 release gate — 최종 자동 검증

이 문서는 P0.4 D가 재구성된 화면의 자동 회귀, Dynamic Type, appearance와 Product UX 확인 및 post-D 보완 뒤 최종 actual-main 검증을 기록하는 authoritative gate입니다. P0.3 결과는 당시 build의 baseline으로만 유지하며 P0.4 build의 결과로 승계하지 않습니다.

## 상태

- P0.4 D recovery 완료: impact audit, accessibility·visual 검증과 전체 회귀를 exact code SHA `6bafe30`에서 고정했고, PR #27의 Quick/Xcode unit gate 및 actual main `8893c54` 매핑을 완료했습니다.
- Post-D internal usability recovery는 exact code SHA `616f550`의 local 검증과 PR #29의 Quick/Xcode unit gate를 통과했고 actual main `2e4d818`에 exact tree로 매핑됐습니다.
- 최초 actual-main full run #33698725410은 test 실패가 아니라 기존 30분 job timeout으로 취소되어 통과로 간주하지 않았습니다. PR #30에서 제한을 45분으로 조정한 actual main `fa36a8a`의 후속 full run #33701558197가 engine 32/32와 clean 전체 test plan을 통과했습니다.
- Actions 사용량 소진 기간의 local 결과는 `local-preverified`이며 원격 Quick/Xcode Gate를 대체하지 않습니다.
- P0.2 release gate의 Calendar 실기기·Data Protection·backup 항목(L51–56)은 P1 F가 소유합니다. P0.4는 최대 Dynamic Type, light/dark와 Product UX 항목(L58–69)을 승계합니다.
- 실제 VoiceOver 수동 검증(L57)은 2026-08-25 사용자 결정으로 생략합니다. 이 결정은 자동 accessibility audit의 label·value·hint·trait assertion을 완화하지 않으며, D 완료를 막지 않습니다.
- External P0.4 E는 2026-08-25 사용자 결정으로 생략했습니다. 최소 3명 검증 acceptance는 충족되지 않았고 external 성공 결과는 없으며, 이 예외를 수용해 P1 Gate 0로 이동합니다.

## P0.3 제품 흐름 의미 매핑

P0.3 release gate의 오래된 route·test 이름을 이 표의 현재 경로에 매핑합니다. 역사 문서의 당시 이름은 수정하지 않으며, P0.4 판정에는 아래 현재 assertion을 사용합니다.

| P0.3 완료 기준 | P0.4 현재 route·의미 assertion | 자동 검증 |
|---|---|---|
| 활동 직접 생성, 참여·취소, 이름 명단 | 그룹 상세 → `활동 만들기` → 홈 활동 → 활동 상세; 참여 record 생성·부재와 명단 수를 모두 확인 | `testDirectActivityCreationAndParticipationRoundTrip`, `ActivityCreationTests`, `EventRepositoryTests` |
| 정원 활동과 waitlist lifecycle | 정원 마감 상세의 첫 행동은 `대기 신청`; requested/approved/offered, 수락·거절·만료와 다음 좌석 제안 유지 | `testCapacityFullShowsWaitlistAsPrimaryAction`, organizer·offer UI 4건, `EventRepositoryTests` |
| 정원 없는 활동의 직접 참여 | waitlist 없이 참여로 완결하고 `capacity == nil` 보존 | `testEventAllowsCreatorAbsenceAndUnlimitedCapacity`, V2 golden |
| 세 policy와 운영진 hard constraint | 기본 form의 policy 선택과 engine required-set 파생 의미 유지 | `EventCreationTests`, SchedulingEngine 32건 |
| 일정 만들기 → 추천 → 확정 → 탐색 표면 반영 | 그룹이 고정된 form → 추천 → inline `다른 시간` → 확정 → 홈·그룹 상세·활동 상세 | `testSchedulingCreationHappyPathAppearsAcrossHomeAndDetail` |
| 후보 없음과 durable session | no-candidate 화면에서 선택 불가 시간을 inline 비교하고 조건 수정 시 draft, 종료 시 durable session 재개·취소 의미 유지 | `testEventCreationNoCandidatesPreservesDraftAndCancels`, `SchedulingSessionTests` |
| 기존 활동 재조율·취소 | 활동 상세 overflow → 같은 form/recommendation; 현재 일정 유지, 참여자 유지·대기 초기화, 취소 transaction 확인 | `testCreatorEditsKeepsThenReschedulesCandidateAndCancelsEvent`, `SchedulingSessionTests` |
| 시간표·Calendar·availability override | 시간표 CRUD, optional Calendar recovery, 3-state availability cell 순환 유지 | scheduling form·Calendar UI, `AppleCalendarIntegrationTests` |
| V1/unsupported/corrupt recovery와 V2 복원 | 홈 3-section shell로 복귀하고 seed merge 없이 저장 상태 복원 | recovery·persisted schedule UI, `AppPersistenceTests` |
| 사람 단위 필수 참석 개념 제거 | 사용자 문구와 V2에는 노출하지 않고 policy가 계산한 engine required set만 유지 | production source scan, V2 forbidden-key assertions |

추가된 B·C navigation 의미는 `testStandardFixtureShowsThreeTabsAndProfile`, `testHomeShowsGuidanceWhenUserHasNoGroups`, `testHomeResumesCoordinatingSessionDirectly`가 각각 3-tab 홈, 0-group 안내, durable session 직접 재개를 고정합니다.

## 최종 impact audit

- 제거된 `모임` tab은 기존 tab 부재 assertion을 유지하며 홈의 그룹·활동·조율 section 존재를 함께 확인합니다.
- 제거된 `EventCreationAllCandidatesView`, `event.*.show-all`, `event.*.all.*` identifier와 별도 `전체 가능 시간` route 참조는 production·UI test에 남아 있지 않습니다. 추천과 no-candidate 화면의 `event.*.other-times.*` assertion이 대체 경로를 고정합니다.
- 활동 생성·일정 생성의 group picker는 제거됐고 `그룹` label과 고정 group value를 accessibility assertion으로 유지합니다.
- UI test는 하나의 suite에서 `launch`, scroll-aware `tap`, 그룹·활동 상세·두 생성 진입 helper를 공유합니다. B·C가 추가한 동등 helper 중복은 없으며 의미가 다른 persistence recovery helper는 합치지 않습니다.
- P0.3 문서의 과거 test 이름과 P0.2의 `Home / Events / Event Detail`, 별도 `전체 가능 시간` 문구는 당시 build 기록이므로 재작성하지 않고 이 문서에서 현재 route로 명시적으로 supersede합니다.

## 자동 검증

| 검증 | build/SHA | 결과 |
|---|---|---|
| merge-base diff hygiene, 변경 Swift format lint | `6bafe30` | 통과 |
| SchedulingEngine | `6bafe30` | 32/32 통과 |
| app clean build | `6bafe30` · iPhone 17 Pro Simulator · iOS 26.5 | 통과 |
| `MoyeobaTests` | `6bafe30` · iPhone 17 Pro Simulator · iOS 26.5 | 192/192 통과 |
| 전체 `MoyeobaUITests` | `6bafe30` · iPhone 17 Pro Simulator · iOS 26.5 | 23/23 통과, 1,211.054초 |
| P0.4 최대 Dynamic Type accessibility targeted UI | `6bafe30` · iPhone 17 Pro Simulator · iOS 26.5 | 전체 UI suite 내 1/1 통과, 232.703초 |
| P0.4 상태별 light/dark accessibility targeted UI | `6bafe30` · iPhone 17 Pro Simulator · iOS 26.5 | 전체 UI suite 내 1/1 통과, 239.069초 |
| Post-D internal usability local 회귀 | `616f550` · iPhone 17 Pro Simulator · iOS 26.5 | engine 32/32, app clean build, unit 192/192, targeted UI 5/5 통과(625.046초) |
| Post-D PR Quick/Xcode unit | PR #29 · synthetic `073d600` | Quick run #33698186547, Xcode unit run #33698310040 통과; actual main `2e4d818`과 exact tree 동일 |
| 최종 actual-main full | `fa36a8a` · Xcode Gate run #33701558197 | engine 32/32, clean 전체 test plan 통과; job 35분 51초 |

`testP04ReconfiguredScreensPassAccessibilityAuditAtLargestDynamicType`는 `UICTContentSizeCategoryAccessibilityXXXL`과 Light/Dark 각각에서 홈, 그룹 상세, 활동 상세, 활동 만들기와 일정 만들기를 검사합니다. `.sufficientElementDescription`, `.textClipped`, `.trait` audit과 핵심 CTA hittable 여부, group context label/value, 실제 Dynamic Type 높이 증가를 확인하고 screenshot을 xcresult에 보존합니다.

`testP04StateScreensRenderInLightAndDarkAppearances`는 Light/Dark 각각에서 availability의 automatic/직접 가능/직접 불가능, 추천과 inline 다른 시간, 재조율 reset 고지, waitlist offer, recovery를 검사합니다. 첫 audit에서 추천 후보 상태 문구와 시스템 recovery 레이아웃의 text clipping을 발견했고, 후보 설명의 세로 확장과 스크롤 가능한 recovery 레이아웃으로 수정한 뒤 전체 상태가 통과했습니다. 10개 screenshot은 xcresult에 보존합니다.

## visual·Product UX matrix

실제 VoiceOver 순차 탐색은 사용자 결정으로 생략했습니다. 아래 결과는 exact code SHA `6bafe30`, iPhone 17 Pro Simulator · iOS 26.5에서 수행한 자동 접근성 의미 assertion과 사람이 직접 확인한 screenshot 기반 visual hierarchy를 구분해 기록합니다.

| 화면·상태 | 확인할 순서와 의미 | 결과 |
|---|---|---|
| 홈 | 내 그룹 → 예정된 활동 → 일정 조율 중; row의 label/value/hint와 직접 재개 | PASS — XXXL Light/Dark audit·screenshot, 직접 재개 semantic UI |
| 그룹 상세 | 활동 → 일정 조율 중 → 구성원; 생성 menu는 secondary이며 각 row 목적이 명확함 | PASS — XXXL Light/Dark audit·screenshot, row label/value assertion |
| 활동 상세, 참여 중/정원 마감 | 제목·시간·장소 → `내 참여` primary action → 현황; overflow의 공유·Calendar·운영 action은 뒤에 위치 | PASS — XXXL 상세와 Light/Dark waitlist screenshot, primary·overflow assertion |
| 활동 만들기 | 활동 정보 → 참가 범위 → 저장; 고정 그룹과 validation을 label/value로 이해 | PASS — XXXL Light/Dark audit·screenshot, 고정 group label/value assertion |
| 일정 만들기·availability | 기본 조건 → 참가자 → 기한 → `가능한 시간 찾기`; automatic/직접 가능/직접 불가능을 text로 구분 | PASS — XXXL form과 Light/Dark 3상태 audit·screenshot |
| 추천·다른 시간 | 추천 fact → inline `다른 시간` → 후보 선택 → 확정; 별도 화면 없이 선택 상태를 인지 | PASS — Light/Dark audit·screenshot, 선택·confirm semantic assertion |
| 재조율 | 현재 일정 유지/새 후보 선택과 참여자 유지·대기 초기화 고지를 먼저 인지 | PASS — Light/Dark audit·screenshot, reset notice·confirm assertion |
| waitlist offer | 응답 기한 → `참석하기` primary → `제안 거절` secondary | PASS — Light/Dark audit·screenshot, 두 action과 deadline assertion |
| recovery | 원인 설명 → 초기화 action → destructive confirmation 순서와 결과 이해 | PASS — Light/Dark audit·screenshot, recovery semantic UI 3건 |

Product UX 판정은 다음 현재 흐름으로 수행합니다.

- 기본 일정 생성에서 활동 이름·참가자·기한·활동 시간과 `가능한 시간 찾기`의 hierarchy를 별도 설명 없이 이해할 수 있는가.
- availability 세 상태를 color에만 의존하지 않고 읽고 수정할 수 있는가.
- 추천 → inline 다른 시간 → 후보 선택 → 확정을 자연스럽게 완주할 수 있는가.
- 홈·그룹 상세·활동 상세에서 현재 primary action이 관리·Calendar·공유보다 먼저 인지되는가.
- 생성, availability, 추천, 홈, 그룹 상세, 활동 상세, waitlist와 recovery를 Light/Dark·최대 Dynamic Type에서 확인했는가.

2026-09-02 exact code SHA `6bafe30`, iPhone 17 Pro Simulator · iOS 26.5의 20개 보존 screenshot을 직접 비교했습니다. Light/Dark 모두에서 정보 대비와 선택 상태가 유지됐고, availability는 색상 외에 symbol·title·detail로 세 상태를 구분했습니다. 추천·재조율은 선택 outline/checkmark와 하단 primary action이 명확하며, waitlist offer는 `참석하기`가 `제안 거절`보다 우선합니다. recovery는 원인과 원본 보존 안내 뒤 retry·destructive reset 순서를 유지하고 작은 화면·큰 글자에서 스크롤할 수 있습니다.

## 남은 gate

- [x] 자동 검증 표를 exact SHA 결과로 고정
- [x] visual·Product UX 결과의 exact SHA를 고정
- [x] Actions 복구 후 P0.4 A–D code PR의 Quick/Xcode unit 통과
- [x] Post-D internal usability code PR의 Quick/Xcode unit 및 actual-main 매핑
- [x] 마지막 P0.4 code merge 뒤 actual `main` Xcode Gate `full` 통과

P0.4의 자동 release gate는 actual main `fa36a8a`의 full 통과로 완료했습니다. External E는 통과가 아니라 명시적 생략으로 종결했고 참가자 성공 결과는 0건입니다. 따라서 이 문서의 완료 판정은 승인된 external-validation waiver 아래의 자동 gate 완료를 뜻하며, 외부 사용성 근거까지 확보한 release-ready 판정은 아닙니다. P1 Gate 0 착수는 그 미검증 제품 위험을 수용한 provisional continuation입니다.
