# Moyeoba

모여바는 그룹 활동에 참여하고, 구성원의 시간을 비교해 모임 일정을 정하는 iOS 앱입니다. 기본 실행은 **자체 아이디·비밀번호 또는 Apple 로그인 + Supabase 서버**를 사용합니다. 홈·그룹·시간표·설정 네 탭을 유지합니다.

## 현재 동작

- 자체 아이디·비밀번호 회원가입/로그인, 기존 Apple 로그인, 이름 보완, 보호된 세션 복원과 로그아웃
- 그룹 생성, 7일 초대 코드 공유·가입·재발급·폐기, 멤버 역할 변경과 나가기
- 시간 확정 활동 생성·수정·취소, 참여·참여 취소와 명단 갱신
- 계정별 개인 시간표의 기기 저장, 기간·요일별 정기 입력, 회차 수정·삭제
- 개인 시간표의 busy만 서버에 게시, 동기화 대기·재시도·작성 기기 변경
- 전원 / 운영진 전원 / 최대 참석 기준 추천, 날짜별 시간 범위와 내 가능 시간 지정
- 저장한 조율 재개·취소, 최신 일정으로 확정·재조율, 선택적인 Apple Calendar 반영
- 첫 실행 안내 3장·설정에서 다시 보기, 개인정보처리방침·문의, 앱 내 계정 삭제와 Apple 연결 해제

공유 상태는 서버가 관리하고, 개인 일정의 제목과 원문은 기기에만 보관합니다. 다른 기기에서는 그룹·활동을 사용할 수 있지만 개인 시간표 작성 기기는 계정당 한 대입니다. 실기기 Apple 로그인은 확인했습니다. 두 실제 계정의 참여·조율 관찰은 아직 하지 못했습니다.

[한눈에 보는 실행 계획](docs/P1_IMPLEMENTATION_PLAN.md) · [구현 결과·검증·남은 항목](docs/P1_IMPLEMENTATION_REPORT.md)

[종합 결과보고서 — 2026-11-26: 개발 성과·한계·피드백 병목·후속 발전 방향](docs/PROJECT_RESULTS_REPORT_2026-11-26.md)

[TestFlight 베타 상태](docs/TESTFLIGHT_BETA_PLAN.md) · [개인정보처리방침](https://moyeoba-beta-privacy.flourishingtulip.chatgpt.site)

1.0(4)은 본인 내부 그룹에 배포했고 심사용 계정과 함께 외부 베타 심사에 제출했습니다. 현재 Apple 심사 대기 중이며 [외부 베타 초대 링크](https://testflight.apple.com/join/aw8EY7WW)는 승인 후 설치에 사용할 수 있습니다. 자체 아이디 가입은 이메일을 받지 않으며, 이번 베타에는 비밀번호 찾기가 없습니다. 기존 Apple 계정과 자체 계정은 별도입니다.

## 실행

Xcode 26.6 / Swift 6.3.3, iOS 18 이상을 사용합니다.

1. `Config/Local.xcconfig.example`을 `Config/Local.xcconfig`로 복사합니다.
2. Supabase URL과 **publishable key**를 입력합니다. service-role key는 앱에 넣지 않습니다.
3. `Moyeoba.xcodeproj`의 `Moyeoba` scheme을 실행합니다. 실제 Apple 로그인에는 해당 Bundle ID의 Sign in with Apple capability와 서명이 필요합니다.

`Config/Local.xcconfig`는 Git에서 제외합니다. `supabase-swift`는 2.54.1로 고정합니다. Supabase의 Apple provider에는 앱 Bundle ID를 등록합니다. 서버 설정과 배포 방법은 [backend 안내](supabase/README.md)를 따릅니다.

## 구조

| 경계 | 구현 |
|---|---|
| 인증·계정 생명주기 | `AccountSession.swift`: SDK 세션, Keychain 저장, 복원·로그아웃과 늦은 응답 차단 |
| API | `LiveAPI.swift`: API 전용 DTO·mapping, 요청 계정 고정 |
| 공유 화면 상태 | `LiveWorkspace.swift`: 그룹·활동·조율 조회와 mutation 후 refresh |
| 기기 시간표 | `DeviceAccountStore.swift`: account-keyed V3, atomic 저장, busy 게시·복구 |
| 실제 앱 화면 | `LiveAppViews.swift`, `LiveSchedulingView.swift`, 기존 시간표 화면 |
| 계산 | `Packages/SchedulingEngine`: feasibility와 ranking, Seoul adapter는 앱에 위치 |
| 서버 | `supabase/migrations`: private tables + 권한 검사·원자적 변경을 수행하는 api RPC |

미배포 demo V2는 실제 계정으로 가져오지 않습니다. V3의 폐기 기록을 먼저 저장하고 해당 V2 파일만 정리합니다. 알 수 없는 버전과 버전을 식별할 수 없는 파일은 보존합니다. 기존 V2 codec·demo repository·화면은 DEBUG UI fixture와 회귀 검증을 위해 남겼습니다. production 실행은 demo root를 만들지 않습니다.

## 필요한 검증만 실행

```sh
# Docker와 Supabase CLI가 필요합니다. 테스트는 localhost만 허용합니다.
supabase/run-tests.sh

# 계정·기기 저장 경계를 바꿨을 때
xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -only-testing:MoyeobaTests/LiveAccountTests test

# 앱 domain/기존 저장 경계가 함께 바뀌었을 때
xcodebuild -project Moyeoba.xcodeproj -scheme Moyeoba -testPlan Moyeoba \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro,OS=26.5' \
  -only-testing:MoyeobaTests test
```

Engine 자체를 수정할 때는 `Packages/SchedulingEngine`에서 `swift test`를 실행합니다. 전체 UI·build·unit을 모든 단계마다 반복하지 않습니다. [단독 개발 workflow](docs/WORKFLOW.md)를 따르며 Issue·PR·외부 review는 선택입니다.

## 현재 제한

- 시간표 편집은 온라인·한 작성 기기 기준입니다. 다른 기기로 변경해도 원본 시간표가 전송되거나 병합되지는 않습니다.
- 조율의 Apple Calendar는 기기에서만 검사합니다. 서버가 Calendar 충돌까지 검증하지 않습니다.
- 서버 활동은 정원 없는 참여 방식입니다. 대기 명단·구독·Pro·push·OCR·공개 App Store 배포는 이번 범위가 아닙니다.
- 두 실제 Apple 계정·기기로 가입·참여·조율을 관찰하는 확인이 남아 있습니다. 로컬 다계정 HTTP 검증을 그 결과로 대신 표시하지 않습니다.


베타 사용성 후속 구현은 [피드백 계획](docs/BETA_FEEDBACK_PLAN.md)에 기록합니다. 반복 시간표 묶음 삭제, 정기 활동, 그룹 가입 승인, 홈 기간/다가오는 일정, 그룹 변경 표시, 이름 수정·로그아웃 확인을 포함합니다. 선택형 Apple 캘린더 자동 반영은 계정별 전용 캘린더의 개인 일정만 양방향으로 처리하며 앱 실행·복귀 시 지난 1년~앞으로 2년을 동기화합니다. 기존 시간표는 V3→V4로 보존 이전합니다.
