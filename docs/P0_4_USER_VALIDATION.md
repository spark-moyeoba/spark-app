# P0.4 E 사용자 검증 기록

이 문서는 P0.4 E의 internal pre-validation과 external participant validation을 섞지 않고 기록합니다. Internal observation은 제품·검증 가설을 정리하는 입력일 뿐 E의 최소 참가자 수나 성공 결과에 포함하지 않습니다.

## 상태

- External participant validation: **2026-08-25 사용자 결정으로 생략**. 참가자 모집·과업 실행·fixture cleanup은 수행하지 않았으며 external 성공 결과는 0건입니다.
- Internal pre-validation: observation 분류와 E 전 UI-only 수정 범위 확정
- Internal observation 실행 build SHA·기기·OS: 제공되지 않아 미기록. 반영 code의 자동 검증 환경은 아래에 별도로 기록합니다.
- 반영 code는 PR #29의 Quick/Xcode unit과 actual main `2e4d818` 매핑을 완료했고, CI timeout 보정 뒤 actual main `fa36a8a`의 Xcode Gate full run #33701558197가 통과했습니다. 이는 자동 회귀 증적이며 external participant 성공 결과에는 포함하지 않습니다.

이 생략은 원래 E acceptance의 최소 3명 검증을 통과했다는 뜻이 아닙니다. P0.4의 외부 사용자 검증 근거 없이 P1 Gate 0로 이동하는 제품 위험 수용이며, internal observation을 external 발화·과업 성공률·참가자 수로 승계하지 않습니다.

## Internal pre-validation observation

| # | observation | 판정 | E 전 처리 |
|---|---|---|---|
| 1 | 홈 `내 그룹` 진입을 버튼으로 인지하기 어려움 | 현재 capsule 전체가 link이지만 시각적 진입 단서가 약한 실제 discoverability 문제 | 그룹명과 chevron을 가진 전체 tappable capsule로 강화하고 accessibility label·hint 유지 |
| 2 | 장소를 지도·길찾기와 연결 | 유효한 enhancement이나 구조화 location과 지도 연동이 필요한 비-blocking 항목 | P1 이후 후보 |
| 3 | Galaxy 사용자가 공유 flow에 참여하기 어려움 | backend/auth가 전제되는 companion web 요구 | P1 범위 재확정 입력 |
| 4 | 활동 시작 전 알림 설정 필요 | notification permission·scheduling architecture가 필요한 새 기능 | P1 이후 후보 |
| 5 | 가능 시간을 한 칸씩 바꾸기 번거로움 | 일정별 automatic/직접 가능/직접 불가능 override는 이미 존재. 기능 부재가 아니라 조작 비용 가설 | 적용 범위를 `이 일정에만 적용`으로 명확히 하고 drag/range 입력 필요성은 external task에서 관찰 |
| 6 | 정기 모임 생성 기능을 찾지 못함 | P0.4의 누락이 아니라 아직 존재하지 않는 recurring Event domain | P1 후보로 유지하고 E에서 필요성 발화를 관찰 |
| 7 | 별도 주최자 영역의 가치가 낮음 | creator identity와 관리 권한은 유지할 가치가 있으나 독립 card는 과도함 | 주최자 정보를 활동 기본 정보 안의 compact metadata로 이동 |
| 8 | 참가자 명단보다 참여 CTA가 강조됨 | 상태별 CTA 우선은 P0.4 C의 확정 결정. 다만 명단에서 나와 role을 찾기 어려운 문제는 유효 | CTA 우선 유지, 중복 참여 문구 제거, 현재 사용자 우선 정렬과 `운영진/구성원`·checkmark 표시 |
| 9 | 그룹 만들기·참여하기 CTA가 없음 | P0.4에서 의도적으로 제외. 실제 group command 없이 동작하지 않는 CTA를 만들지 않기로 확정 | P1의 auth·group creation/join 범위로 유지 |
| 10 | 시간표가 반복 입력과 전체 파악에 불리함 | E에서 재입력 부담을 측정하도록 정한 핵심 가설. 다중 요일·recurrence는 V2 밖의 새 data model | 현재 CRUD로 재입력 시간·오입력·도움 여부를 측정한 뒤 P1 결정 |

현재 participation model은 `attending`/`waitlisted` record만 저장하고 미참여는 record 부재입니다. 따라서 전체 구성원에게 빨강/초록 불참 상태를 표시하거나 `항상 참여/항상 불참`을 추가하지 않습니다. 현재 role도 `organizer/member`뿐이므로 화면에는 `운영진/구성원`만 사용합니다.

## Internal pre-validation 반영 검증

- Code SHA: `616f550c922c8ec2c6415e4cf4b8f400c84009ac` (`fix: address P0.4 pre-validation usability findings`), source `38bca6a`와 patch-equivalent
- 환경: macOS 26.5, Xcode 26.6, iPhone 17 Pro / iOS 26.5 simulator
- 정적 검증: latest main `4479de2` 기준 `git diff --check`, source/recovery `range-diff`, 변경 Swift 4개 `swift-format lint --strict` 통과
- package·build·unit: SchedulingEngine 32/32, app clean build, `MoyeobaTests` 192/192 통과
- 관련 UI·접근성 flow: 홈 그룹 진입, 활동 생성·참여, 일정 가능 시간 편집 3건과 상태별 Light/Dark, 최대 Dynamic Type audit 2건을 한 targeted suite에서 5/5 통과(625.046초)했습니다. 최초 source 검증에서 상위 accessibility identifier가 그룹 link identifier를 덮어쓰는 문제를 발견해 제거했고 recovery code tree에서도 통과했습니다.
- 시각 확인: xcresult에서 추출한 screenshot 22개 중 일반 크기의 홈 그룹 진입 단서·활동 상세 참가자 hierarchy와 최대 Dynamic Type 홈·활동 상세 Light/Dark를 직접 비교했습니다. 그룹 chevron, 큰 글자 세로 배치, 현재 사용자 우선·role 표기, 가로 잘림 없는 스크롤 구조와 appearance 대비를 확인했습니다.
- 결과 bundle: `/tmp/moyeoba-p04e-unit.20260903.xcresult`, `/tmp/moyeoba-p04e-targeted.20260903.xcresult`; 추출 attachment: `/tmp/moyeoba-p04e-targeted-attachments.20260903`
- 실제 VoiceOver 수동 검증은 2026-08-25 사용자 결정으로 생략했습니다. 자동 accessibility audit 결과만 위에 기록하며 수동 확인을 실행한 것으로 간주하지 않습니다.

이 검증은 internal observation 반영분의 회귀 방지 증적입니다. External participant validation의 최소 3명, 과업 성공률, 행동 관찰과 정성 피드백을 대체하지 않습니다.

## P1로 넘기는 미검증 가설

- 참가자가 도움 없이 홈의 그룹 capsule을 눌러 그룹 상세에 진입하는가.
- `내 가능 시간 수정`이 이 일정만의 예외라는 점을 이해하고 automatic/직접 가능/직접 불가능을 구분하는가.
- 한 칸 순환 방식에서 완료 시간, 오조작, drag/range 입력 요구가 반복되는가.
- 활동 상세에서 상태별 primary action과 참가자 명단을 모두 찾고, 명단의 나·role·참여 표시를 이해하는가.
- 가상 주간 시간표 전체 재입력의 완료 시간·오입력/수정 횟수·도움 필요 여부가 어느 정도인가.
- 정기 활동, 지도, 알림 또는 Android/Web 접근 요구가 과업 중 자발적으로 반복되는가.

위 항목은 검증 결과가 아니라 미검증 backlog입니다. 특히 가상 주간 시간표 재입력 부담을 측정하지 않았으므로 P1의 legacy V2 정책은 근거 없는 migration을 추가하지 않고 **전체 기본 폐기**를 유지합니다. 명시적 Schedule-only import는 이번 P1 범위에서 채택하지 않으며, 이후 실제 근거가 생길 때 새 결정으로 재검토합니다.
