# P0.2 Release Gate

이 문서는 2026-08-12에 `fix/p0-2-review-triage` 브랜치(코드리뷰 트리아지 반영 후)에서 실제로 실행한 G 자동 검증과 아직 남은 수동 판정을 분리해 기록합니다. 실행하지 않은 항목은 통과로 간주하지 않습니다. 직전 기록(2026-08-11, `6d98aaa` 이전)은 이 실행 결과로 대체합니다.

## 검증 환경

- macOS 26.5
- Xcode 26.6 (`17F113`)
- iPhone 17 Pro Simulator, iOS 26.5 (`23F77`)

## 자동 gate

| Gate | 결과 |
|---|---|
| `SchedulingEngine` package test | 32/32 통과 |
| `git diff --check` | 통과 |
| Debug clean build | 통과 |
| App unit test | 167/167 통과 |
| 기존 InMemory UI regression | 15개 중 13 통과, **2 실패** (아래 참고) |
| 신규 persistence/recovery UI targeted test | 3/3 통과 |
| 최종 통합 UI suite | 18개 중 16 통과, **2 실패** |

### UI 실패 2건 — 기존 결함 (이번 fix branch의 회귀 아님)

`testAppleCalendarFetchFailureOffersExplicitManualFallback`과 `testSchedulingFormHorizonAndAvailabilityTimelineInteraction`이 공용 `tap` 헬퍼에서 `Unable to perform work on main run loop, process main thread busy for 30.0s`로 실패합니다. 두 테스트는 직전 gate 기록(16/16) **이후**의 `6d98aaa`에서 추가되었고, `6d98aaa` 자체에서 단독 실행해도 동일하게 실패함을 확인했습니다(2026-08-12 재현 2회 + base 재현 1회). 즉 문서의 16개와 정적 집계 18개의 차이가 이 두 테스트이며, 이 환경에서 통과 이력이 없습니다. 원인 진단과 수정은 별도 후속 작업으로 다룹니다.

## 코드리뷰 트리아지 반영으로 추가된 자동 검증

[P0_2_CODE_REVIEW_TRIAGE.md](P0_2_CODE_REVIEW_TRIAGE.md) §11 체크리스트 중 이번에 자동화한 경계입니다.

- `.readFailure` recovery는 destructive reset을 노출하지 않고 retry만 제공하며, `.corrupt`는 명시적 확인 뒤 reset 가능함 (A1+F1)
- 종료된 Event에서 `respond`/`joinWaitlist`/`leaveWaitlist`/`reviewWaitlist`/`respondToWaitlistOffer`가 `eventEnded`로 거부되고(`event.end > now` 정책, 진행 중에는 허용) 실패 mutation이 기존 state를 보존함 (B1)
- draft revision 변경 후 도착한 stale `authorizationChanged` 결과가 UI source state를 덮어쓰지 않음 (C2)
- `FeasibleCandidate`/`CandidateEvaluation` 생성이 engine module 내부로 제한되어 invalid construction으로 recommendation fact를 위조할 수 없음 — 컴파일 타임 강제 (D1)
- 32MB를 넘는 snapshot은 read 전에 `corrupt(.oversizedSnapshot)`으로 분류되어 crash 없이 recovery에 도달함 (A5)
- boot-time sweep이 `.moyeoba-snapshot-*.tmp` orphan만 제거하고 authoritative snapshot과 패턴 밖 파일은 보존함 (A4)
- 앱을 켜둔 채 서울 자정을 넘겨도 Home의 "오늘"이 갱신되고, 사용자가 다른 날짜를 보던 중이면 선택을 보존함 (E5)
- `.earlier/.later`가 하루 중 시각을 우선하는 기존 ranking 테스트는 무수정 유지 (D2 won't-fix 확인)

## 남은 수동 gate

다음 항목은 Simulator fake로 성공 처리할 수 없으므로 release sign-off 전에 실제 환경에서 별도로 확인해야 합니다.

- [ ] Calendar 권한 허용, 거부와 Settings 변경 뒤 source 상태 및 재계산
- [ ] 실제 Calendar 변경 notification 뒤 stale 추천 무효화와 필요한 범위 재조회
- [ ] System Calendar editor 저장·취소와 export 복사본의 one-way 동작
- [ ] Export, share, reset, cancel과 reschedule 전후 local Event 및 외부 Calendar 경계
- [ ] snapshot file protection(`completeUntilFirstUserAuthentication`) 적용 후 잠금 상태 read 동작과 재부팅 직후 첫 실행 확인 — Simulator는 Data Protection을 강제하지 않음 (A2)
- [ ] snapshot의 iCloud/iTunes backup 포함 여부 확인과 known limitations 문서화 (A2)
- [ ] VoiceOver 순서·label·hint와 color-independent 상태 전달 — reschedule reset 고지 문구(B7) 포함
- [ ] Accessibility Dynamic Type 최대 크기에서 핵심 CTA 접근성과 정보량
- [ ] 주요 생성, reschedule, waitlist와 recovery 화면의 light/dark 시각 점검

### Product UX gate

다음 항목은 자동화가 element 존재와 상태 mutation을 보조 검증하더라도 사람의 이해 가능성과 실제 visual hierarchy 판정을 대신할 수 없습니다.

- [ ] 모임 생성 첫 화면에서 기본 정보 → 참가자 → 만남 기한 → 가능한 시간 찾기의 primary flow를 별도 설명 없이 이해할 수 있음
- [ ] 날짜별 availability timeline에서 automatic/직접 가능/직접 불가능 상태를 color에만 의존하지 않고 빠르게 구분·수정할 수 있음
- [ ] 추천 시간 → 다른 시간 보기 → 전체 가능 시간에서 candidate 선택 → 확정 흐름을 자연스럽게 완주할 수 있음
- [ ] Home, Events와 Event Detail에서 핵심 정보 및 현재 primary action이 관리·Calendar·share 같은 secondary action보다 먼저 인지됨
- [ ] 생성, availability 수정, 추천, 전체 가능 시간, Home, Events와 Event Detail 주요 화면을 실제 device 또는 Simulator에서 visual check함

자동 gate와 문서 일치는 G branch에서 관리하지만, 위 UI 실패 2건의 해결과 수동 항목을 실제 실행해 기록하기 전에는 P0.2 전체 release-ready로 판정하지 않습니다.
