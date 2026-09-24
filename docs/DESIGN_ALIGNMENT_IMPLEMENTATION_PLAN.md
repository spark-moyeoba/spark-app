# 디자인 의도 반영 — 2026-09-24

사용자가 제공한 두 화면 스케치와 후속 답변을 기준으로 P0.4 prototype의 화면 구조를 정렬한다. 사용자는 문서뿐 아니라 앱 구현도 이번 브랜치에 포함하도록 요청했다. 세부 시각 디자인은 프론트엔드 핸드오프에서 결정한다. 확정된 제품 결정은 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md#디자인-의도-정정--2026-09-24)가 소유한다.

## 구현 범위

1. 하단 탭은 `홈 / 그룹 / 시간표 / 설정` 순서다.
2. 홈은 오늘부터 7일만 표시하는 캘린더와 다가오는 활동을 우선 표시한다. 날짜를 고르면 그 날짜부터의 예정 활동을 표시하며, 진행 중 조율의 기존 직접 재개는 접힌 보조 영역으로 유지한다.
3. 그룹 탭 상단에서 현재 그룹을 선택하고 해당 그룹의 활동·조율·구성원을 확인한다. 그룹 카드의 참여 표시는 행동 버튼이 아니라 상태다. 상세에서 참여·취소하고 하단에 고정된 행동 영역을 제공한다.
4. 시간표는 월간 달력과 날짜가 있는 주간 시간표를 전환한다. 월간은 정기 등록한 회차와 별도 개인 일정을 함께 표시한다. 주간은 기본 08–18시를 표시하고 범위 밖 일정에 맞춰 확장한다. 겹치는 일정도 나란히 표시하고 아래 목록에서 전체 제목·시간과 수정 진입을 제공한다.
5. 우측 상단 `+` 메뉴에서 일정 추가·정기 시간표 등록·Apple 캘린더에 추가·일정 공유하기에 진입한다. 내보내기와 공유는 등록된 회차를 고른 뒤 시스템 편집기·공유 시트에서 확인한다. 정기 일정은 적용 시작일·종료일과 요일을 지정한다. 폼 입력과 주간 grid 드래그 입력을 제공하며, 드래그 후 폼에서 이름·반복 기간·요일을 확인하고 저장한다. 접근성 입력은 같은 폼을 사용한다.
6. 사용자가 확정한 범위는 **기간 지정 반복 등록과 회차별 수정·삭제**다. 무기한 반복, recurrence rule 저장, 전체 회차 일괄 수정은 이번 범위에 포함하지 않는다. 한 번에 최대 366일을 입력하고 종료일을 포함한다.
7. 다른 일정과 겹치는 별도 일정을 허용한다. 기존의 겹침 허용을 유지하며 반복 등록에도 충돌 거부를 추가하지 않는다.

## 저장·책임 경계

- 정기 입력을 Seoul 기준 실제 날짜별 `ScheduleBlockInput`으로 전개한다. 기존 `ScheduleBlock`과 frozen V2 DTO/golden shape를 유지한다.
- 새 `ScheduleRepository.createBatch`는 회차들을 한 번의 원자적 명령으로 저장한다. 잘못된 입력, ID 충돌·고갈, 디스크 실패 때 일부 회차·revision·UUID 생성기 상태가 남지 않는다.
- Persistent facade는 기존 `LocalAppStore.transaction`을 사용한다. 개인 Schedule 원문·busy 의미, account/backend 전환 계약과 P1 production entry gate는 바꾸지 않는다.
- `CalendarViews.swift`는 홈·시간표가 실제 공유하는 월간 달력과 시간표의 주간 배치를 소유한다. 시간표 날짜 경계 계산은 Seoul·월요일 기준이며 홈 7일은 오늘부터 시작한다. 현재 날짜는 주입 clock에서 받는다.
- 색상, 사진, 테두리, 아이콘 등은 확정된 디자인 규격이 아니다. 상태는 색상만으로 구분하지 않고 텍스트·접근성 의미를 유지한다.

## 검증 범위

- 월요일 시작, 윤년·월 경계, Seoul 자정과 겹치는 일정의 표시.
- 지정 요일·종료일 포함 반복 전개, 빈 요일·잘못된 기간·자정 넘는 반복 입력 거부.
- Batch 성공의 단일 root commit, 중간 오류·디스크 실패의 무변경과 deterministic UUID 재시도, V2 round-trip.
- 4탭, 그룹 전환, 홈 캘린더, 월/주 전환, 정기 입력·개별 수정·겹침 표시와 저장 후 복원 UI.
- 기존 참여·취소, 조율 재개와 생성 흐름, 접근성·Light/Dark 회귀.

실제 실행 결과는 작업 handoff에 기록한다. 기존 P0.4 release gate는 당시 baseline의 실행 기록으로 보존하고 새 UI의 검증 근거로 재사용하지 않는다.

## 구현·검증 기록 — 2026-09-24

- Branch: `codex/align-design-intent`, base: `af9605d`.
- 위 구현 범위를 앱과 설계 문서에 반영했다. 새 `CalendarViews.swift`는 홈과 시간표가 공유하는 날짜 배치 및 달력 UI를 담으며, 새 architecture layer나 persisted DTO는 추가하지 않았다.
- Batch command의 candidate copy, 단일 root transaction, UUID 재시도·권한 검사·disk failure rollback을 코드와 integration test로 확인했다. V2 golden/round-trip과 기존 repository 회귀 검사도 통과했다.
- iOS 26.5의 iPhone 17 Pro / Pro Max 시뮬레이터에서 실행했다. `xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -configuration Debug -destination 'platform=iOS Simulator,id=60B89805-86E4-40AD-99F3-06BD63E6C0DC' -derivedDataPath /private/tmp/moyeoba-design-build build` 성공.
- 같은 project/scheme/destination에서 `xcodebuild ... test` 실행: 앱 단위 검사 **199개 통과**. 최초 전체 UI 검사 **26개 중 24개 통과**, 대기 승인 스크롤과 최대 글자 크기 검사 2개 실패. 하단 행동 영역의 일반/접근성 크기 레이아웃과 테스트의 완전 노출 스크롤을 수정한 뒤 해당 2개는 선택 재실행에서 통과했다.
- 후속 검사에서 발견한 하단 참여 버튼의 접근성 식별자 덮어쓰기는 식별자를 본문에만 적용하도록 수정했다. 활동 생성·참여 취소·재참여 선택 재실행 통과. 월/주 전환·반복 저장 후 복원·그룹 선택 유지·드래그 입력도 통과했다. 전체 UI 검사 한 번의 무실패 결과를 의미하지 않으며, 실패 항목 수정 후 재실행 결과를 함께 기록한다.
- 최종 하단 영역에서 대기 신청·제안 수락·제안 거절 3개 선택 검사 통과. Pro에서 대기자 거절 버튼을 일부 가려진 상태로 누르던 검사도 본문을 충분히 스크롤하도록 보완하고 재실행 통과했다(`organizer`, 1개). UI 26개는 최초 통과와 수정 후 재실행을 합쳐 모두 통과 근거가 있다.
- `swift test --package-path Packages/SchedulingEngine --scratch-path /private/tmp/moyeoba-design-engine`: **32개 통과**. `git diff --check`와 변경 달력/시간표/상세 파일의 `swift-format lint --strict` 통과.
- 화면 확인: [홈](images/design-alignment-home.png), [월간](images/design-alignment-month.png), [주간](images/design-alignment-week.png). 자동 UI 검사 캡처의 고정 clock·demo fixture이며 실제 사용자 데이터가 아니다.
- 세부 시각 디자인과 사용성 sign-off, 실 iPhone 검증, 원격 PR Xcode Gate는 이번 로컬 실행으로 대체하지 않는다. 기존 P1 production entry gate는 유지한다. 이 검증 기록 작성 시점에는 커밋·PR·merge 전이었다.

로컬 실행 로그는 `/private/tmp/moyeoba-design-{build,full,final,layout,actions,waitlist,organizer,engine}.log`에 있다. `full`은 최초 전체 회귀, `layout`은 대기 승인·최대 글자 크기 재검사, `actions`/`waitlist`/`organizer`는 최종 하단 행동 영역 재검사다.

### 후속 화면 조정 검증

홈을 오늘부터 7일로 축소하고 시간표 `+` 메뉴, 정기 등록 직접 진입, 회차 선택 내보내기·공유, 기본 08–18시 시간축을 반영했다. 기존 `CalendarEventEditorSheet`를 재사용하며 실제 외부 저장·공유는 사용자가 시스템 화면에서 확정한다.

- 동일 project/scheme의 `xcodebuild test -only-testing:MoyeobaTests` 및 관련 UI 선택 실행: 단위 200개, UI 5개 모두 통과. 메뉴에서 정기 등록 후 월간·주간·재실행 복원, 일정 CRUD, 홈 7일 개수, 시간표 드래그, Apple 캘린더 편집기 제목 채움·공유 선택 화면을 검증했다.
- 로그: `/private/tmp/moyeoba-week-menu.log`, `/private/tmp/moyeoba-menu-export.log`. 위 화면 캡처도 이번 실행으로 갱신했다.
- `git diff --check`, 수정 production Swift 파일의 `swift-format lint --strict` 통과. 이번 후속 조정에서는 전체 UI suite와 실제 Apple 캘린더 저장·공유 전송은 실행하지 않았다.

### 전체 기능 확인 중 review 보완

- 홈을 전경에 둔 채 Seoul 자정을 지날 때 7일 범위와 선택 날짜를 갱신한다. 탭 복귀·앱 활성화 때도 주입 clock의 오늘을 다시 확인한다.
- 7일 범위 제목에 시작·끝의 연월일을 표시해 월·연도 경계를 명확히 한다.
- 회차 공유 문구에 시작·종료의 전체 날짜, 시각, KST를 포함한다.
- 이 수정의 날짜 경계·선택 유지·공유 문자열은 단위 검사에 추가했다.

### 최종 통합 검증 — 2026-09-24

- iPhone 17 Pro Max iOS 26.5 시뮬레이터에서 `xcodebuild clean test` 전체 test plan을 실행했다. 앱 단위 검사 **200개**, UI 검사 **27개** 모두 실패 없이 통과했다. SchedulingEngine `swift test` **32개**도 통과했다. 결과: `/private/tmp/moyeoba-design-verified.log`, `/private/tmp/moyeoba-design-verified.xcresult`.
- 첫 전체 실행에서는 UI 검사 2개가 후보를 누를 수 있다고 판정했지만 실제 탭 좌표가 하단 홈 인디케이터 영역에 걸려 실패했다. 후보를 고정 확정 버튼 위로 스크롤한 뒤 탭하도록 검사 경로를 보완했다. 해당 2개 선택 재실행과 최종 전체 실행 모두 통과했다.
- 수정 Swift 파일의 `swift-format lint --strict`와 `git diff --check`가 통과했다. 최종 UI 검사에서 받은 홈 캡처로 [화면 자료](images/design-alignment-home.png)를 갱신했다.
- Apple 캘린더 편집기 진입과 공유 선택은 UI 검사로 확인했다. 실제 캘린더 저장·공유 전송, 실 iPhone 검증과 P1 production entry는 이번 검증 범위에 포함되지 않는다.
