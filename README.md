# Moyeoba

Moyeoba는 그룹 활동의 참여자를 관리하고, 필요할 때 구성원의 시간표를 비교해 최적의 모임 시간을 찾아주는 앱입니다. 현재 실행 앱은 실제 로그인을 마친 사용자를 가정한 **P0.4 local-first prototype**입니다. P1 Gate 0에서 실제 Apple 로그인과 Supabase 전환 방향을 확정했지만 production 앱에는 아직 연결하지 않았습니다.

## 현재 구현된 흐름

- 홈의 오늘부터 7일 캘린더에서 날짜를 선택하고 그 날짜부터 다가오는 활동 확인; `[일정 조율 중]` 보조 영역을 펼쳐 직접 재개
- 독립 그룹 탭 상단에서 현재 그룹을 전환하고 활동·일정·구성원 확인
- 시간표 탭의 월간 달력·주간 시간표에서 정기 회차와 별도 개인 일정을 함께 확인; 겹치는 일정 허용
- 시간표 `+` 메뉴: 일정 추가, 정기 시간표 등록, Apple 캘린더 내보내기, 회차별 공유
- 빈 주간 시간표는 08–18시 표시, 범위 밖 일정이 있으면 자동 확장
- 기간·요일 지정 정기 일정 등록(최대 366일), 폼 또는 주간 grid 드래그 입력과 회차별 수정·삭제
- 그룹 상세의 만들기 메뉴에서 시간 확정 `활동 만들기`와 추천 기반 `일정 만들기`
- 그룹 상세에서 해당 그룹의 확정 활동, 재개·취소 가능한 `[일정 조율 중]`, 구성원과 역할 확인
- 참가자, 날짜별 검색 범위, 검색 종료 상한, 소요 시간과 선호 조건을 이용한 전체 가능 시간 계산
- 당일의 미래 slot을 포함한 Top 3 추천, 전체 timeline, availability 예외와 reschedule
- 활동 정보·장소 수정과 취소, 그룹 구성원의 참여하기·참여 취소, 참여자 이름 명단 확인
- 운영자 승인, 순차 제안, 응답 만료와 자동 승급을 포함한 대기 명단 lifecycle
- Schedule, Event·waitlist와 SchedulingSession을 함께 저장하는 단일 V2 JSON snapshot, 재실행 복원과 명시적 recovery/reset
- 선택적인 Apple Calendar busy 반영, 확정 모임의 one-way Calendar export와 최소 정보 공유
- 프로필 요약과 앱 설정을 표시하는 설정 탭

2026-09-24 사용자 스케치에 따라 화면 구조를 정렬했습니다. [현재 디자인 결정](docs/DESIGN_DECISIONS.md#디자인-의도-정정--2026-09-24)과 [이번 구현 범위](docs/DESIGN_ALIGNMENT_IMPLEMENTATION_PLAN.md)를 참고하세요. 기존 [P0.4 홈 캡처](docs/images/p0-4-home.png)는 변경 전 기록입니다. 세부 시각 디자인은 프론트엔드 핸드오프에서 결정합니다.

시뮬레이터에서 검증한 화면: [홈](docs/images/design-alignment-home.png) · [월간 달력](docs/images/design-alignment-month.png) · [주간 시간표](docs/images/design-alignment-week.png). 테스트용 고정 날짜와 데모 데이터입니다.

## Architecture

| 영역 | 책임 |
|---|---|
| SwiftUI feature | 홈·그룹·시간표·설정 네 개의 tab, feature-local navigation, 필요한 흐름에만 사용하는 `@Observable` model |
| App domain | 사용자, 역할 있는 그룹, 개인 일정, 활동 participation·대기 명단과 일정 조율 세션의 값 및 invariant |
| Repository | `async throws` protocol, InMemory fixture와 같은 local store를 공유하는 persistent Schedule/Event/SchedulingSession facade |
| Persistence | explicit V2 DTO, 전체 domain invariant 검증과 atomic single-snapshot replace |
| SchedulingEngine | 앱 model과 timezone에 의존하지 않는 가능 시간 계산 및 설명 가능한 추천 |
| Calendar 경계 | EventKit 원문을 busy interval로 즉시 축소하는 optional input과 사용자 주도 one-way export |
| AppEnvironment | catalog, 세 repository, Calendar provider와 clock의 단일 composition root |

화면은 같은 `AppEnvironment`가 소유한 repository snapshot을 읽고, mutation 뒤 다시 불러옵니다. Production에서는 세 repository가 하나의 `LocalAppStore`와 V2 파일을 공유해 Schedule/Event/waitlist/SchedulingSession 변경을 전체 snapshot 단위로 commit합니다. 일정 조율 adapter만 Seoul calendar와 앱 domain을 [SchedulingEngine](Packages/SchedulingEngine)에 맞는 입력으로 변환합니다. 자세한 범위와 invariant는 [설계 결정](docs/DESIGN_DECISIONS.md)을 따릅니다.

## 실행

필요한 환경은 macOS, Swift 6.3을 지원하는 Xcode와 iOS 18.0 이상 Simulator입니다. 현재 CI 기준은 Xcode 26.6과 iPhone 17 Pro / iOS 26.5입니다.

1. `Moyeoba.xcodeproj`를 Xcode에서 엽니다.
2. `Moyeoba` scheme과 설치된 iPhone Simulator를 선택합니다.
3. Run을 실행합니다.

기본 실행은 저장 파일이 없을 때만 현재 날짜에 맞춘 가상 사용자, 일정과 모임 seed를 atomic하게 기록합니다. 이후 실행은 저장된 snapshot을 authoritative state로 사용하며, 손상되거나 지원하지 않는 version은 자동 seed fallback 없이 recovery 화면에서 원본을 보존합니다. 설정 탭의 `앱 데이터 초기화`는 사용자 확인 뒤 local snapshot만 seed로 교체합니다.

## 검증

아래 destination은 현재 CI 기준입니다. 로컬에 같은 runtime이 없다면 설치된 Simulator 이름과 OS로 바꿉니다.

```bash
cd Packages/SchedulingEngine
swift test
cd ../..

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 clean build

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 -only-testing:MoyeobaTests test

xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -destination-timeout 120 -only-testing:MoyeobaUITests test
```

Pull Request CI는 SchedulingEngine test, clean app build와 unit test를 실행합니다. 전체 UI quality gate는 수동 workflow 실행 시 추가로 수행합니다. 실행하지 않은 검증은 성공으로 기록하지 않습니다. 현재 P0.3 E의 실행 결과와 남은 sign-off는 [P0.3 release gate](docs/P0_3_RELEASE_GATE.md)에 기록합니다.

## Roadmap

- **P0.1:** InMemory 기반 일정 CRUD, 모임 생성·추천, 조회, RSVP·대기와 리마인드 UX 검증
- **P0.2:** 당일 포함 추천 우선 scheduling과 검색 종료 상한, Event 수정·취소, single versioned JSON persistence와 recovery, 확장 waitlist, Apple Calendar busy 반영·one-way export와 품질 보강
- **P0.3:** 그룹 역할·추천 policy, 활동 직접 생성과 열린 participation, 재개 가능한 일정 조율로 제품 모델 정렬
- **P0.4:** 화면 책임 분리, 홈 3-섹션 재편, 활동·일정 흐름 정리와 internal 관찰 반영. External participant validation은 합의에 따라 실행하지 않음
- **P1 Core:** native Sign in with Apple·Supabase 계정, 그룹 생성·가입, 사용자별 시간표/busy와 server-authoritative 활동·일정 조율의 두 실계정 흐름 검증. Calendar 고도화, 반복 모임, 알림·OCR은 P1.x 후보
- **P2:** 낯선 사용자 공강 matching, 고급 추천·개인화와 운영 분석

현재 P1 결정과 A1 착수 조건은 [Gate 0 결정 기록](docs/P1_GATE_0_DRAFT.md)과 [P1 구현 계획](docs/P1_IMPLEMENTATION_PLAN.md)을 참고합니다. P0.3의 실제 VoiceOver 확인은 별도 선행조건으로 남아 있습니다.

## Known limitations

- 개인 정기 시간표는 지정 기간의 날짜별 일정을 한 번에 저장합니다. 무기한 반복·전체 회차 일괄 수정과 반복 그룹 활동(`MeetingSeries`)은 지원하지 않습니다. 기존 V2 저장 형식은 유지합니다.

- 실제 RSVP·초대 응답과 local/push notification은 구현되어 있지 않으며 participation status와 분리된 개념으로 검토합니다.
- 데이터는 한 기기의 local V2 snapshot에만 저장되며 실제 인증, backend와 기기 간 network 동기화는 구현되어 있지 않습니다.
- 일정 조율은 `전원 / 운영진 전원 / 최대 참석` 추천 기준 중 하나를 사용하며 사람별 필수 지정이나 별도 최소 인원을 두지 않습니다.
- Apple Calendar 연동은 현재 사용자의 busy-only 입력과 사용자 주도 one-way copy입니다. Export한 복사본을 모임 수정·취소 시 자동 갱신·삭제하지 않으며 managed link, background sync와 durable busy cache가 없습니다.
- Export한 Calendar 복사본은 reschedule 후보에서 self-conflict가 될 수 있어 현재 시간 baseline은 별도로 유지합니다.
- V3, 실제 알림·초대/deep link, OCR 입력, 반복 모임은 구현되어 있지 않습니다. P1에서 미배포 demo V2는 실제 계정으로 import하지 않고 default discard하기로 결정했으며, 현재 앱의 frozen V2 wire는 변경하지 않습니다.

## Contributing

작은 commit으로 구현 과정을 남기되, 사용자에게 확인 가능한 수직 흐름 단위로 통합 PR을 만듭니다. 자세한 규칙은 [CONTRIBUTING.md](CONTRIBUTING.md), [작업 workflow](docs/WORKFLOW.md), [P0.1](docs/P0_1_IMPLEMENTATION_PLAN.md)·[P0.2](docs/P0_2_IMPLEMENTATION_PLAN.md)·[P0.3](docs/P0_3_IMPLEMENTATION_PLAN.md)·[P0.4](docs/P0_4_IMPLEMENTATION_PLAN.md)의 기록과 [P1 구현 계획](docs/P1_IMPLEMENTATION_PLAN.md)을 따릅니다.
