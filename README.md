# Moyeoba

Moyeoba는 여러 사람의 일정을 비교해 가능한 모임 시간을 찾고, 참석 상태와 대기 명단을 관리하는 iOS 프로토타입입니다. 현재 구현 범위는 실제 로그인을 마친 사용자를 가정한 **P0.1 InMemory prototype**입니다.

## 현재 구현된 흐름

- 홈에서 날짜별 모임을 확인하고 상세 화면으로 이동
- 일정 탭에서 내 일정 등록·수정·삭제
- 모임 탭에서 예정 모임 조회 및 새 모임 생성
- 참가자, 후보 시간 범위, 소요 시간과 선호 조건을 이용한 전체 가능 시간 계산
- Top 3 추천, 전체 후보 확인, 후보가 없는 경우의 안내와 최종 시간 선택
- 참석·미정·불참 응답, 정원 확인과 대기 명단 신청·취소
- 주최자의 미응답 참가자 선택, 리마인드 미리보기와 mock 전송 성공
- 검증된 가상 사용자 정보를 표시하는 내 정보 탭

## Architecture

| 영역 | 책임 |
|---|---|
| SwiftUI feature | 네 개의 tab, feature-local navigation, 필요한 흐름에만 사용하는 `@Observable` model |
| App domain | 사용자, 그룹, 일정, 모임, 참석 상태와 대기 명단의 값 및 invariant |
| Repository | `async throws` protocol과 `@MainActor` InMemory 구현을 통한 일정·모임 상태 관리 |
| SchedulingEngine | 앱 model과 timezone에 의존하지 않는 가능 시간 계산 및 설명 가능한 추천 |
| AppEnvironment | DemoCatalog, repository와 clock의 단일 composition root |

화면은 같은 `AppEnvironment`가 소유한 repository snapshot을 읽고, mutation 뒤 다시 불러옵니다. 모임 생성 adapter만 Seoul calendar와 앱 domain을 [SchedulingEngine](Packages/SchedulingEngine)에 맞는 입력으로 변환합니다. 자세한 범위와 invariant는 [설계 결정](docs/DESIGN_DECISIONS.md)을 따릅니다.

## 실행

필요한 환경은 macOS, Swift 6.3을 지원하는 Xcode와 iOS 18.0 이상 Simulator입니다. 현재 CI 기준은 Xcode 26.6과 iPhone 17 Pro / iOS 26.5입니다.

1. `Moyeoba.xcodeproj`를 Xcode에서 엽니다.
2. `Moyeoba` scheme과 설치된 iPhone Simulator를 선택합니다.
3. Run을 실행합니다.

기본 실행은 현재 날짜에 맞춘 가상 사용자, 일정과 모임 seed를 사용합니다.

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

Pull Request CI는 SchedulingEngine test, clean app build와 unit test를 실행합니다. 전체 UI quality gate는 수동 workflow 실행 시 추가로 수행합니다. 실행하지 않은 검증은 성공으로 기록하지 않습니다.

## Roadmap

- **P0.1:** InMemory 기반 일정 CRUD, 모임 생성·추천, 조회, 참석·대기와 리마인드 UX 검증
- **P0.2:** local persistence와 seed/reset, schema versioning 준비, 주최자 모임 수정·취소와 정원 관리 확장, waitlist 확장, calendar/share 및 품질 보강
- **P1:** 실제 학교 이메일 인증, backend/network repository, 실제 알림, deep link와 권한 검증, OCR·자연어·AI 보조, 반복 모임과 대타 기능
- **P2:** 낯선 사용자 공강 matching, 고급 추천·개인화와 운영 분석

세부 순서와 완료 판정은 [P0.1 구현 계획](docs/P0_1_IMPLEMENTATION_PLAN.md)을 참고합니다.

## Known limitations

- 데이터는 InMemory repository에만 저장되므로 앱을 다시 실행하면 seed 상태로 초기화됩니다.
- 리마인드 전송은 UX 검증을 위한 일시적인 mock 성공이며 실제 local/push notification을 보내지 않습니다.
- 실제 인증, persistence, backend, network 동기화, OCR, 자연어 입력과 AI 기능은 구현되어 있지 않습니다.
- `minimumParticipants`는 입력 검증과 표시에만 사용하며 정원 미달 감지, 자동 취소 또는 추가 모집을 실행하지 않습니다.
- 모임 수정·취소, 자동 대기 승급, 반복 모임, calendar/share와 대타 기능은 아직 구현되어 있지 않습니다.

## Contributing

작은 commit으로 구현 과정을 남기되, 사용자에게 확인 가능한 수직 흐름 단위로 통합 PR을 만듭니다. 자세한 규칙은 [CONTRIBUTING.md](CONTRIBUTING.md), [작업 workflow](docs/WORKFLOW.md), [P0.1 구현 계획](docs/P0_1_IMPLEMENTATION_PLAN.md)을 따릅니다.
