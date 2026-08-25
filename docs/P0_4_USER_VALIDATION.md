# P0.4 E 사용자 검증 기록

이 문서는 P0.4 E의 internal pre-validation과 external participant validation을 섞지 않고 기록합니다. Internal observation은 제품·검증 가설을 정리하는 입력일 뿐 E의 최소 참가자 수나 성공 결과에 포함하지 않습니다.

## 상태

- External participant validation: 시작 전
- Internal pre-validation: observation 분류와 E 전 UI-only 수정 범위 확정
- Internal 실행 build SHA·기기·OS: 제공되지 않아 미기록. External validation은 참가자별 exact build SHA·기기·OS를 필수로 남깁니다.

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

## External validation에서 확인할 가설

- 참가자가 도움 없이 홈의 그룹 capsule을 눌러 그룹 상세에 진입하는가.
- `내 가능 시간 수정`이 이 일정만의 예외라는 점을 이해하고 automatic/직접 가능/직접 불가능을 구분하는가.
- 한 칸 순환 방식에서 완료 시간, 오조작, drag/range 입력 요구가 반복되는가.
- 활동 상세에서 상태별 primary action과 참가자 명단을 모두 찾고, 명단의 나·role·참여 표시를 이해하는가.
- 가상 주간 시간표 전체 재입력의 완료 시간·오입력/수정 횟수·도움 필요 여부가 어느 정도인가.
- 정기 활동, 지도, 알림 또는 Android/Web 접근 요구가 과업 중 자발적으로 반복되는가.

External 결과는 참가자별 익명 ID, 동의, no-carryover 사전 고지, exact build SHA, 기기·OS, 과업 결과와 fixture cleanup을 별도 section에 기록합니다. Internal observation을 external 발화나 참가자 수로 승계하지 않습니다.
