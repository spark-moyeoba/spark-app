# P1-1 실행 상세 — 최소 계정 기반

> **2026-11-08 구현·서버 배포, 실제 Apple 로그인 확인.** 기존 A1 파일명을 유지하되 [P1 실행 계획](P1_IMPLEMENTATION_PLAN.md)의 P1-1만 다룬다. 예전 entitlement·A1–A3 직렬 merge·별도 consumer approval 조건은 적용하지 않는다.

## 결과와 범위

실제 Apple 로그인 → 필요하면 이름 입력 → 본인 계정 표시 → 재실행 복원 → current-session 로그아웃. 다른 계정의 프로필이나 demo 사용자는 노출하지 않는다.

포함: pinned `supabase-swift` 2.54.1, native SIWA, protected session storage, account find-or-provision, 이름 보완, private/member profile 분리, account 상태·오류·logout, 첫 production migration과 local backend 검증.

제외: Free/Pro·campaign·grant·StoreKit, V3 개인 시간표, 전체 shared projection 합성. 그룹은 P1-2, 활동은 P1-3에서 실제 API와 함께 연다. 기존 `DemoCatalog`에 실제 account를 끼워 넣지 않는다.

## 구현 순서

| 작업 | 실제 산출물 | 확인할 경계 |
|---|---|---|
| 1. Account backend | root `supabase/` migration, profile RPC와 local runner | actor·private 접근·rollback·duplicate provision |
| 2. Session 연결 | S1의 SDK·SIWA·Keychain 경계 이식 | restore/expired refresh·sign-in/out·storage 오류 |
| 3. Client 연결 | 실제 응답의 DTO·mapper·transport와 사용되는 fixture | 계정 일치·타입/state·privacy·연결 실패 |
| 4. Account 화면 | signed-out·completion·ready·connection-required/recovery | 늦은 응답·계정 전환·logout 후 재노출 |
| 5. 통합 확인 | 실제 로그인·재실행·logout, backend 권한·재시도 검사 | fake와 실제 provider 결과 구분 |

1과 2는 서로의 merge를 기다리지 않는다. Python 명세 검사기를 먼저 완성하지 않고 실제 Swift/DB 테스트가 소비하는 fixture를 만든다. 권한·schema·async 경계만 집중 검토하며 리뷰 횟수·다른 담당자 승인을 완료 조건으로 두지 않는다.

## Account API와 persistence의 분리

[Account API V1](../Contracts/AccountV1/README.md)이 현재 wire 기준이다. API V1은 서버에 배포되었다. 이후 의미가 깨지는 변경은 명시적 compatibility 결정을 따른다.

- `MemberSummary`: 내부 account UUID와 nonblank display name.
- `PrivateAccountProfile`: member summary와 optional private email. email은 identity/authz 증거가 아니다.
- domain은 wire DTO와 분리하고 `Codable`을 붙이지 않는다. API와 V2/V3 persistence DTO도 재사용하지 않는다.
- profile은 memory에만 두며 logout/account switch에서 즉시 폐기한다.
- member 응답에 email·Apple subject·token·entitlement·StoreKit identifier·`isVerified`를 넣지 않는다. 서버 response test로 검증한다.

## Backend 최소 계약

- Data API exposed schema는 `api`만 유지한다. base table은 `private`에 두고 application role의 direct write·anonymous read를 막는다.
- account는 managed auth UUID에 연결한다. private profile과 member-visible projection을 분리한다. 미래 table·필드는 미리 만들지 않는다.
- RPC actor는 `auth.uid()`에서 유도한다. `SECURITY DEFINER` wrapper는 빈 search path와 qualified reference를 쓰고 PUBLIC/anon 실행을 revoke한다.
- `reconcileAuthenticatedAccount(initialDisplayName?, initialEmailAddress?)`: find-or-provision과 profile 초기화를 한 transaction으로 처리한다. provider-managed email 우선, 기존 non-null 값은 nil retry로 지우지 않는다. 이름이 없으면 정상 `requires_display_name`을 반환한다.
- `completeDisplayName(displayName)`: blank 거부, 최초 저장, 같은 값 retry 성공, 다른 값 overwrite는 conflict 후 reconcile. 일반 프로필 편집은 별도다.
- duplicate/parallel 호출은 unique constraint·transaction과 semantic replay로 수렴한다. 범용 operation journal은 만들지 않는다.
- provisioning 실패는 account/profile 모두 rollback한다. promotion/grant transaction은 존재하지 않는다.

## Session·화면 상태

| 입력/결과 | 다음 상태 |
|---|---|
| stored session 없음 | signed-out |
| 유효한 session / SIWA 성공 | account reconcile |
| 만료 stored session | refresh 후 reconcile; refresh 전 ready/RPC 금지 |
| 이름 없음 | completion 입력 |
| ready | 본인 이름·optional email·logout |
| transport/timeout | connection-required·retry; 예전 profile 재노출 금지 |
| 401/revoked/provider signed-out | local sign-out |
| storage 실패·mapping/account mismatch | recovery; 로그인 성공이나 session 없음으로 가장하지 않음 |

completion 응답 유실은 commit 실패라고 단정하지 않는다. retry는 fresh reconcile부터 시작해 이미 완료됐는지 확인한다. session refresh/account reconcile 실패는 필요한 단계부터 재시도한다.

Logout은 SDK `.local` scope를 명시한다. UI generation을 먼저 바꾸고 private profile을 폐기해 즉시 signed-out으로 전이한다. 늦은 RPC/auth event는 현재 generation·AccountID가 같을 때만 반영한다. in-flight refresh가 credential을 다시 저장하면 SDK cleanup을 재요청한다. settlement 전 새 SIWA 시작을 막되 실패 시 재시도 안내를 제공한다. 다른 기기의 session을 임의 revoke하지 않는다.

Provider token signature/claim 검증과 session lifecycle을 재구현하지 않는다. SDK storage 실패를 숨기지 않을 최소 adapter만 두고 자체 token 형식·durable cleanup journal은 만들지 않는다. S1 local claim preflight는 진단이지 인증 authority가 아니다.

## 검증과 종료 조건

| 계층 | 필요한 검증 |
|---|---|
| 실제 Swift DTO/model | 두 정상 결과, wrong type/state/version, AccountID mismatch, blank, safe additive response, auth event·logout late completion, storage 실패 |
| 실제 local DB/HTTP | unauthenticated/cross-account 거부, forged actor, private route/direct DML 차단, duplicate provision, completion retry/conflict, rollback |
| 실제 provider/기기 | native sign-in → 계정 표시 → relaunch restore → logout → relaunch signed-out; 다른 기기 session 유효 |

실제 SDK/configuration을 처음 연결하거나 바꿀 때 provider rejection·nonce/audience 설정을 점검한다. fake는 provider 검증의 대체가 아니다. 반대로 모든 암호 검증 조합의 hosted 설정 변경 재현을 작은 client 변경의 선행 조건으로 삼지 않는다.

Supabase CLI는 기존 검증 기준 2.116.0을 사용한다. production migration 도입 시 실제 runner 경로·명령을 함께 기록하고 reset/migrate → DB/HTTP 검사 → reset 재현을 확인한다. CI는 같은 runner를 호출한다. Actions 일시 장애가 개발 진행을 막지는 않지만 hosted smoke 미실행이면 account 완료로 표시하지 않는다.

P0 앱에 영향을 주는 변경은 관련 회귀를 실행한다. 문서/API 계획 변경에 전체 legacy UI suite를 요구하지 않는다. Release auth bypass 차단은 production composition 도입 시 검증한다.

## 현재 증거

- S1–S4의 [Gate 0 과거 증거](P1_GATE_0_DRAFT.md)를 재사용하며 새 승인 절차를 만들지 않는다.
- 2026-09-25의 구 AccountV1 corpus는 entitlement·strict scalar를 포함한 미사용 사전 명세다. 당시 commit `9f954b3`에 남아 있으며 현재 acceptance가 아니다.
- Swift DTO·account RPC·local HTTP runner를 구현했고 기존 서버에 배포했다. 실제 iPhone에서 Apple 로그인 후 네 탭 진입을 사용자가 확인했다. 상세 검증은 [구현 보고서](P1_IMPLEMENTATION_REPORT.md)에 기록한다.
