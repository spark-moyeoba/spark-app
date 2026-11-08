# P1 구현 결과 — 2026-11-08

개정 계획의 **P1-0~P1-5를 구현하고 기존 Moyeoba-backend에 배포했다.** 실제 iPhone에서 Apple 로그인 후 홈·그룹·시간표·설정 진입을 사용자가 확인했다. 두 실제 계정의 참여·조율 관찰은 두 번째 계정·기기가 없어 실행하지 않았다.

## 한눈에 보는 결과

| 범위 | 반영한 결과 | 확인 상태 |
|---|---|---|
| P1-0 안전성 | 32 MiB 저장 상한, 참석 활동 busy, 확정 직전 재검증, 겹침 묶음별 시간표 폭 | 앱 회귀 통과 |
| P1-1 계정 | Apple 로그인, 이름 보완, Keychain·SDK 복원, 계정 분리·로그아웃 | 서버 배포·실기기 로그인 확인 |
| P1-2 그룹 | 생성·코드 가입, 재발급·폐기·입력 제한, 역할·마지막 운영자 보호, 나가기 | local 실제 HTTP 검증·서버 배포 |
| P1-3 활동 | 생성·수정·취소·참여·참여 취소, 중복 생성·동시 참여 수렴 | local 다계정 HTTP 검증·서버 배포 |
| P1-4 시간표 | 계정별 V3, 정기 입력 재사용, busy 게시·pending 복구, 작성 기기 변경 | atomic 실패·계정 격리·재실행 복구 및 HTTP 검증 |
| P1-5 조율 | 세 참석 기준, 범위·내 가능 시간, 저장·재개·취소·재조율·확정 | freshness·필수 busy·override·원자성·중복 확정 HTTP 검증 |

새 설계는 공유 상태를 서버에 두고 개인 시간표의 원문만 기기에 남긴다. 실제 계정을 demo catalog에 넣지 않는다. 서버에는 개인 일정 제목이나 Calendar 원문을 보내지 않는다. 추천 엔진과 기존 시간표 UI를 재사용했다.

## 실제 실행한 검증

| 검사 | 결과 | 주요 확인 |
|---|---|---|
| 앱 전체 unit 회귀 | **210개 통과, 실패 0** | 기존 domain·V2·화면 model, P1-0와 새 계정·기기 저장 경계 |
| 마지막 변경 집중 검사 | **10개 통과, 실패 0** | 실제 Keychain missing/read/write/delete, logout 뒤 늦은 응답, API 계정 고정·만료, V3 격리·미지원 버전 보존, atomic 실패, pending 재실행 복구, busy 정밀도 |
| local DB/HTTP | **66개 assertion 통과** | 실제 Auth JWT로 계정·권한·초대·역할·활동·동시 참여·busy·조율·취소 |
| 빈 local DB 재생성 | 통과 | 수정된 001~006 migration을 reset부터 재현; 이후 007 별도 적용 |
| DB 함수 lint | 오류 0 | api·private 함수 실행 타입 검사 |
| 시뮬레이터·iPhone 서명 build | 통과 | Swift 6 strict concurrency 유지, SDK exact 2.54.1 |
| 원격 배포 확인 | **7개 migration 적용** | 노출 schema `api`, private table RLS 전부 적용, authenticated의 private 접근 없음, anon 실행 가능 RPC 0 |
| 실제 iPhone 로그인 | 사용자 확인 | Apple 로그인 및 네 탭 진입 |
| diff 점검 | 통과 | whitespace 오류 없음 |

전체 210개와 집중 10개는 중복을 포함하므로 합산한 별도 테스트 수로 표시하지 않는다. Engine 본체를 변경하지 않아 이미 통과한 package suite를 다시 실행하지 않았다. 전체 UI suite도 반복하지 않았다. 원격 CI 실행·두 기기 관찰 결과는 주장하지 않는다.

로컬 실행 증거: `/tmp/moyeoba-p1-unit-fixed.xcresult`, `/tmp/moyeoba-p1-final-targeted.xcresult`, `/tmp/moyeoba-p1-backend-final.log`, `/tmp/moyeoba-p1-deployment-verification.json`. 재현 명령은 [README](../README.md)와 [backend 안내](../supabase/README.md)에 있다.

## 검증에서 발견해 수정한 문제

- Supabase SDK의 Keychain 구현이 최초 실행의 `item not found`도 예외로 반환했다. 보호 저장소 adapter에서 정상적인 부재·반복 삭제와 실제 장애를 구분했다. 실제 Keychain 회귀를 추가하고 수정 앱에서 로그인 성공을 확인했다.
- 조율 availability SQL의 변수·컬럼 이름이 충돌해 조회가 실패했다. 변수 이름을 분리한 뒤 실제 HTTP 흐름과 빈 DB 재생성으로 확인했다.
- 기존 Event 테스트 대역은 활동 조회를 지원하지 않아 새 Event-busy 조회에서 실패하고 대기 테스트가 정체됐다. 두 테스트 대역의 조회를 보완했으며 production 검사를 약하게 만들지 않았다.
- 생성된 Info.plist에 사용자 정의 서버 설정이 포함되지 않는 문제를 찾아 명시적 Info.plist로 연결했다. 빌드 산출물의 설정 존재를 확인했다.
- 로컬 날짜와 Postgres 정밀도 차이로 게시 완료 비교가 실패할 수 있어 busy를 보수적인 초 단위로 전송한다. 원본 날짜는 기기 Schedule에 남긴다.

## 규약과 파일 정리

- 필수 Issue·PR·다른 사람 승인·선행 merge 대기와 묶음별 반복 gate를 제거했다. 현재 단독 개발 규칙을 AGENTS·WORKFLOW·CONTRIBUTING·PR 안내에 반영했다.
- 미사용 entitlement/scalar 명세 JSON 3개와 독립 Python 검사기, 팀용 task issue template을 삭제했다. 실제 API와 실행하는 테스트가 계약을 검증한다.
- 이전 정리에서 재생성 가능한 `.build` 약 210 MiB와 OS metadata, 병합된 worktree 및 stale worktree 등록 14건을 정리했다. 미추적 수학 관련 파일은 프로젝트 밖에 보관했다.
- 검증용 local Supabase 컨테이너·DB 볼륨·임시 계정과 일회성 credential 파일을 정리했고 작업용 VM도 종료했다. 원격 서버는 유지한다.
- build·test 산출물은 프로젝트 밖 `/tmp`에 두었다. 로컬 서버 설정·Supabase 연결 cache는 Git에서 제외했다. 비밀번호·관리 키는 source와 앱에 넣지 않았다.
- 회귀에 쓰는 V2 codec·demo fixture·S1~S4 기술 증거는 남겼다. 원격 사용자 데이터는 삭제하지 않았다.

## 남은 확인과 범위

1. 두 번째 실제 Apple 계정·기기가 준비되면 **그룹 가입 → 활동 참여·취소 → 양쪽 명단 일치**를 앱에서 확인한다.
2. 같은 두 계정으로 서로 다른 시간표를 게시하고 **추천 변화 → stale 후보 거부 → 재계산·확정 → 양쪽 활동 일치**를 확인한다.
3. 이 과정에서 사용자가 도움 없이 가입·참여·조율을 찾는지 관찰한다.

최종 수정본은 같은 iPhone에 설치했다. 마지막 자동 실행은 기기가 잠겨 있어 거부되었으므로 잠금 해제 후 사용자가 앱을 열면 된다.

현재 실기기 확인은 로그인·네 탭 진입까지다. 한 계정의 모든 기능을 기기에서 관찰했다거나 만료 세션의 실제 provider 갱신을 재현했다고 표시하지 않는다. 서버 권한·다계정 상태 전이는 local HTTP에서 검증했다.

온라인·계정당 한 작성 기기, raw 시간표 전송/병합 없음, Calendar의 기기 측 검증이라는 제한을 유지한다. Pro·결제·대기 명단 서버 이관·공개 App Store 배포는 후속 범위다. 계정 삭제와 TestFlight 배포는 아래 추가 요청에서 구현했다.

## 후속 TestFlight 구현

2026-11-08 추가 요청으로 튜토리얼·개인정보 안내·계정 삭제와 TestFlight 업로드를 진행했다. 2026-11-09 자체 아이디·비밀번호 가입/로그인을 추가한 1.0(4)을 본인 그룹에 배포하고 심사 전용 계정과 함께 외부 심사에 제출했다. 현재 Apple 심사 대기 중이다. Google 추가·SMTP·자동 비밀번호 복구는 사용자가 제외했다. 최신 범위·증거·남은 실기기 확인은 [TestFlight 베타 계획](TESTFLIGHT_BETA_PLAN.md)이 소유한다. 모델 개선용 데이터 보관·선택 동의·A/B 테스트는 이번 코드에 포함하지 않았다.
