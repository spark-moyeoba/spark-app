# P0.2 Release Gate

이 문서는 2026-08-11에 실제로 실행한 G 자동 검증과 아직 남은 수동 판정을 분리해 기록합니다. 실행하지 않은 항목은 통과로 간주하지 않습니다.

## 검증 환경

- macOS 26.5
- Xcode 26.6 (`17F113`)
- iPhone 17 Pro Max Simulator, iOS 26.5 (`23F77`)

## 자동 gate

| Gate | 결과 |
|---|---|
| `SchedulingEngine` package test | 32/32 통과 |
| G 변경 Swift strict format, project lint와 `git diff --check` | 통과 |
| Debug clean build | 통과 |
| App unit test | 154/154 통과 |
| 기존 InMemory UI regression | 13/13 통과 |
| 신규 persistence/recovery UI targeted test | 3/3 통과 |
| 최종 통합 UI suite | 16/16 통과 |

G에서 추가한 자동 검증은 다음 경계를 고정합니다.

- 실제 V1 파일에서 Schedule, Event, waitlist와 lifecycle 변경을 함께 재실행하고 다른 seed가 merge되지 않음
- 만료된 waitlist offer가 ready 공개 전에 disk에 반영되고 다음 재실행은 byte-stable no-op임
- Corrupt/unsupported store는 자동 fallback하지 않고 사용자 확인 reset 뒤에만 교체되며 다시 실행해도 ready 상태임
- UI test store는 UUID별 Application Support 하위 경로를 사용하고 production store와 Calendar permission dialog를 열지 않음
- Calendar busy 계산과 권한/source 상태가 snapshot에 저장되지 않고 reset, cancel과 reschedule이 Calendar를 암묵 호출하지 않음
- V1 JSON key, share와 Calendar projection에 개인 일정 원문 및 scheduling/recommendation transient metadata가 없음

## 남은 수동 gate

다음 항목은 Simulator fake로 성공 처리할 수 없으므로 release sign-off 전에 실제 환경에서 별도로 확인해야 합니다.

- [ ] Calendar 권한 허용, 거부와 Settings 변경 뒤 source 상태 및 재계산
- [ ] 실제 Calendar 변경 notification 뒤 stale 추천 무효화와 필요한 범위 재조회
- [ ] System Calendar editor 저장·취소와 export 복사본의 one-way 동작
- [ ] Export, share, reset, cancel과 reschedule 전후 local Event 및 외부 Calendar 경계
- [ ] VoiceOver 순서·label·hint와 color-independent 상태 전달
- [ ] Accessibility Dynamic Type 최대 크기에서 핵심 CTA 접근성과 정보량
- [ ] 주요 생성, reschedule, waitlist와 recovery 화면의 light/dark 시각 점검

### Product UX gate

다음 항목은 자동화가 element 존재와 상태 mutation을 보조 검증하더라도 사람의 이해 가능성과 실제 visual hierarchy 판정을 대신할 수 없습니다.

- [ ] 모임 생성 첫 화면에서 기본 정보 → 참가자 → 만남 기한 → 가능한 시간 찾기의 primary flow를 별도 설명 없이 이해할 수 있음
- [ ] 날짜별 availability timeline에서 automatic/직접 가능/직접 불가능 상태를 color에만 의존하지 않고 빠르게 구분·수정할 수 있음
- [ ] 추천 시간 → 다른 시간 보기 → 전체 가능 시간에서 candidate 선택 → 확정 흐름을 자연스럽게 완주할 수 있음
- [ ] Home, Events와 Event Detail에서 핵심 정보 및 현재 primary action이 관리·Calendar·share 같은 secondary action보다 먼저 인지됨
- [ ] 생성, availability 수정, 추천, 전체 가능 시간, Home, Events와 Event Detail 주요 화면을 실제 device 또는 Simulator에서 visual check함

자동 gate와 문서 일치는 G branch에서 관리하지만, 위 수동 항목을 실제 실행해 기록하기 전에는 P0.2 전체 release-ready로 판정하지 않습니다.
