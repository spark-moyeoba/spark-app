# Moyeoba P1 A1 구현 준비 계약

> **상태: A1 `feat/account-foundation` 작업 기준.** [P1 Gate 0 결정](P1_GATE_0_DRAFT.md)과 P0.4 자동 gate를 확인하고 `main` `e74658f`에서 branch를 생성했습니다. 이 문서는 A1 계약을 DTO, 상태, migration, test와 task 단위로 내립니다. 상위 문서와 충돌하면 상위 계약을 먼저 고치고 이 문서를 함께 갱신합니다.

## 1. 범위와 안전한 종료 상태

A1 `feat/account-foundation`은 다음을 한 executable branch/PR에서 완결합니다.

- pinned `supabase-swift`의 protected session persistence와 provider auth event 관찰
- native Sign in with Apple token exchange, current-session sign-in/sign-out
- authenticated account find-or-provision과 launch-promotion reconcile
- display-name completion
- private account profile와 membership-visible member summary 계약
- account-level production shell과 offline/network-required 상태
- 첫 production backend migration, local backend contract harness와 Backend Gate

A1의 종료 상태는 demo root나 후속 bundle용 placeholder가 아닙니다. Signed-out에서는 실제 로그인 화면을 제공하고, account reconcile 완료 뒤에는 display name, optional private email, effective entitlement와 logout을 제공하는 account shell을 엽니다. Shared group/Event/Schedule runtime은 열지 않고 기존 `DemoCatalog`, `AppEnvironment`나 `AppShell`에 가짜 account/profile을 주입하지 않습니다.

다음은 A1 범위가 아닙니다.

| 후속 bundle | 기다릴 책임 |
|---|---|
| A2 | `DeviceAccountStoreV3`, account-scoped Schedule, V2 quarantine/default discard, frozen V2 compatibility, legacy runtime `isVerified` 제거 |
| A3 | complete shared projection, shared projection + device Schedule composition, committed runtime source/revision, shared `AppShell` 활성화, full account-switch cleanup |
| B | membership-scoped member/group read endpoint와 role projection |
| M | StoreKit verification/write endpoint, transaction provenance와 purchase/restore UI |

현행 `UserProfile`은 required email과 `isVerified`를 포함하고 frozen V2 codec이 이를 사용합니다. A1은 이를 수정하거나 A1 profile로 재사용하지 않습니다. 새 account/member 타입과 account shell을 별도로 도입하고 legacy model 정리는 A2가 소유합니다.

## 2. DTO와 domain 계약

공통 fixture는 [Account API V1](../Contracts/AccountV1/README.md)이 소유합니다. A1-2 backend와 A1-5 client는 같은 wire/error case ID와 RPC semantic case를 소비합니다. Fixture 검사는 실제 app/backend 구현 검증과 구분합니다.

### Domain shape

Domain type은 `Codable`로 만들지 않고 API wire DTO와 strict mapper만 `Encodable`/`Decodable`을 사용합니다. API DTO를 V2/V3 persistence DTO와 재사용하지 않습니다.

```swift
typealias AccountID = UUID

struct MemberSummary {
  let id: AccountID
  let displayName: String
}

struct PrivateAccountProfile {
  let member: MemberSummary
  let emailAddress: String?
  let effectiveEntitlement: EffectiveEntitlement
}

enum EffectivePlan {
  case free
  case pro
}

struct EffectiveEntitlement {
  let plan: EffectivePlan
  let activeLaunchPromotion: ActiveLaunchPromotion?
}

struct ActiveLaunchPromotion {
  let expiresAt: Date
}
```

Invariant는 다음과 같습니다.

- `AccountID` backing value는 authenticated `auth.users.id` UUID와 같지만 domain/API 이름에는 provider vendor 이름을 쓰지 않습니다.
- `MemberSummary.displayName`은 nonblank입니다. Display name이 없는 provisioned account를 임시 summary로 만들지 않습니다.
- `PrivateAccountProfile.emailAddress`는 `nil` 또는 nonblank이며 자기 account shell에서만 소비합니다.
- `EffectiveEntitlement.plan`과 promotion marker는 server clock으로 계산한 결과입니다. Client clock으로 grant를 다시 판정하지 않습니다.
- `activeLaunchPromotion`은 UI가 `출시 기념 Pro 혜택 적용 중`을 표시하는 데 필요한 최소 marker이며 campaign ID나 raw grant를 포함하지 않습니다.
- `activeLaunchPromotion != nil`이면 plan은 반드시 `pro`입니다. `free + active promotion`은 contract failure이고 `pro + nil`은 subscription Pro를 위해 허용합니다.

### Logical RPC 두 개

SQL function 이름은 migration review에서 schema-qualified 이름으로 확정하되 client/backend가 공유할 논리 계약은 다음 둘로 고정합니다.

1. `reconcileAuthenticatedAccount(initialDisplayName: String?, initialEmailAddress: String?)`
   - actor/account ID를 request로 받지 않습니다.
   - actor는 `auth.uid()`에서만 유도합니다.
   - `initialDisplayName`과 `initialEmailAddress`는 Apple 최초 authorization의 optional seed일 뿐 identity/authz/email-verification 증거가 아닙니다.
   - Server-managed provider user record에 nonblank email이 있으면 이를 우선하고, 없을 때만 client의 optional initial email을 private profile seed로 사용합니다.
   - Non-`nil` seed는 기존 field가 `NULL`일 때만 채우고 nil 재시도는 기존 값을 덮지 않습니다. Display name/email 문자열은 원문을 보존하되 whitespace-only 값은 DML 전에 거부합니다.
   - account provisioning과 active launch-promotion grant reconcile을 한 transaction에서 수행합니다.
2. `completeDisplayName(displayName: String)`
   - blank는 DML 전에 typed rejection하고 전체 mutation을 0회로 유지합니다.
   - 아직 name이 없으면 원자적으로 저장하고 ready profile을 반환합니다.
   - 같은 값의 response-loss retry는 같은 ready profile로 성공합니다.
   - 이미 다른 nonblank 값이 있으면 덮어쓰지 않고 typed conflict를 반환합니다. 일반 profile edit 기능은 A1 범위가 아닙니다.

Client initial email은 private profile 초기화 외에는 사용하지 않습니다. Login, AccountID, membership, role, verification, entitlement나 다른 authorization 결과는 이 값에 의존하지 않습니다.

### Wire V1

Request에는 정의된 두 key를 항상 보내며 optional 값은 생략하지 않고 JSON `null` 또는 nonblank string으로 표현합니다. `acting_user_id`, account ID, Apple subject/token, campaign, entitlement나 time parameter는 없어야 합니다.

```json
{
  "initial_display_name": "모여바",
  "initial_email_address": null
}
```

Display-name completion request는 다음 하나의 field만 가집니다.

```json
{
  "display_name": "모여바"
}
```

Reconcile 결과는 discriminator가 있는 두 shape 중 하나입니다.

```json
{
  "contract_version": 1,
  "state": "requires_display_name",
  "account_id": "00000000-0000-0000-0000-000000000001"
}
```

```json
{
  "contract_version": 1,
  "state": "ready",
  "profile": {
    "member": {
      "account_id": "00000000-0000-0000-0000-000000000001",
      "display_name": "모여바"
    },
    "email_address": null,
    "effective_entitlement": {
      "plan": "pro",
      "active_launch_promotion": {
        "expires_at": "2026-12-31T15:00:00.000000Z"
      }
    }
  }
}
```

Completion 성공은 `ready` shape를 반환합니다. `email_address`와 `active_launch_promotion` key는 optional value일 때도 생략하지 않고 항상 `null` 또는 object/string으로 둡니다. Mapping은 다음을 강제합니다.

- Object별 key set은 V1 shape와 정확히 일치해야 하며 `contract_version`은 정수 토큰 `1`이어야 합니다. 알 수 없는 key/`state`/`plan`, missing/wrong-type/duplicate semantic field는 contract failure입니다. Escape 해제 뒤 같은 key도 중복입니다. `requires_display_name`은 `contract_version/state/account_id`, `ready`는 `contract_version/state/profile`만 가집니다.
- UUID는 lowercase 8-4-4-4-12 hyphen form입니다.
- Timestamp는 UTC RFC 3339 `yyyy-MM-dd'T'HH:mm:ss.SSSSSS'Z'`로 고정합니다. PostgreSQL은 내부에서 `timestamptz`를 사용하고 response builder가 UTC 6자리 fraction text로 canonicalize하며 client는 timezone suffix 누락, `Z` 이외 offset, 다른 fraction 자리수와 leap-second form을 거부합니다.
- `requires_display_name.account_id`와 `ready.profile.member.account_id`는 현재 provider session AccountID와 정확히 같아야 합니다.
- `ready`의 display name은 nonblank, email은 `nil` 또는 nonblank, promotion expiry는 유효한 timestamp여야 합니다.
- Ready/private 응답에 raw grant, campaign ID, StoreKit product/original transaction ID, Apple subject, `isVerified`가 있으면 forbidden-key test가 실패합니다.
- Incomplete profile은 정상 result state이며 transport/domain error로 만들지 않습니다.

Nonblank 판정은 [Account API V1의 Unicode White_Space 집합](../Contracts/AccountV1/README.md#고정한-경계)을 Swift와 SQL에서 동일하게 사용합니다. 유효한 문자열은 trim/normalize하지 않습니다.

### Error taxonomy

Provider/PostgREST/PostgreSQL의 원문 error를 UI나 domain에 퍼뜨리지 않고 다음 의미로 mapping합니다.

| 의미 | Client 처리 | Mutation |
|---|---|---|
| authorization cancelled | signed-out 유지 | 0회 |
| unauthenticated / account RPC 401 | local credential 제거 후 signed-out | server transaction 0회 또는 rollback |
| `invalidDisplayName` / `MV001` | completion 입력 오류 표시 | 0회 |
| `invalidInitialEmail` / `MV002` | initial email을 identity로 사용하지 않고 입력 오류 처리 | 0회 |
| `displayNameAlreadyCompleted` / `MV003` | 기존 값 overwrite 금지, fresh reconcile | 0회 |
| transport unavailable / timeout / retryable 5xx | private DTO 폐기 후 `connectionRequired` shell | 실패 transaction은 rollback |
| contract version/mapping mismatch | account recovery/update-required 상태, runtime 미공개 | client commit 0회 |
| backend configuration / invariant `MV004` / `MV005` | account recovery, typed diagnostic만 기록 | transaction rollback |

`MV001`–`MV005`는 PostgreSQL custom SQLSTATE로 PostgREST error JSON의 stable `code`에 전달하며 client는 `message/details/hint` 원문으로 분기하지 않습니다. Unauthenticated는 provider/HTTP status와 standard authorization code로 분리합니다. Raw token, provider claim, private email과 backend response body는 error log에 넣지 않습니다.

`MV004`는 configuration, `MV005`는 invariant failure입니다. HTTP 401을 먼저 처리하고, 그 외에는 알려진 custom code를 retryable HTTP fallback보다 우선합니다. Code가 없는 HTTP 500/502/503/504 및 transport failure는 연결 재시도로, 알 수 없는 non-retryable 응답은 contract failure로 처리합니다. Timeout·response loss는 서버 commit 여부를 단정하지 않으며 fresh reconcile로 확인합니다.

## 3. Auth/account bootstrap state

### A1 state shape

```text
restoringSession
├─ no session ───────────────────────────────────────────→ signedOut
├─ expired stored session ───────────────────────────────→ awaitingSessionRefresh
│  ├─ nonexpired refresh ────────────────────────────────→ reconcilingAccount
│  ├─ transport / timeout ───────────────────────────────→ accountShell.connectionRequired(sessionRefresh)
│  └─ revoked / 401 / provider signed-out ───────────────→ signedOut
├─ protected-storage read failure ───────────────────────→ accountRecovery
└─ valid stored session ─────────────────────────────────→ reconcilingAccount

signedOut → signingIn → reconcilingAccount
reconcilingAccount
├─ requires_display_name ────────────────────────────────→ requiresDisplayName
├─ ready ────────────────────────────────────────────────→ accountShell.ready
├─ network failure ──────────────────────────────────────→ accountShell.connectionRequired(accountReconcile)
├─ 401 / invalid session ────────────────────────────────→ signedOut
└─ contract/invariant failure ───────────────────────────→ accountRecovery

requiresDisplayName → completingDisplayName
├─ ready ────────────────────────────────────────────────→ accountShell.ready
├─ blank/conflict ───────────────────────────────────────→ requiresDisplayName
└─ network failure ──────────────────────────────────────→ accountShell.connectionRequired(authoritativeReconcileAfterCompletion)
```

`accountShell.ready`와 `accountShell.connectionRequired`는 같은 장기 production shell의 content state입니다. Ready는 private profile과 entitlement를 표시합니다. Connection-required는 stale private profile, demo/shared data와 product mutation을 노출하지 않고 연결 안내와 logout만 제공합니다. 이 상태는 retry intent를 memory에 보존합니다: `sessionRefresh`는 refresh부터, `accountReconcile`은 reconcile부터 재개합니다. Completion transport failure는 response-loss commit 여부를 모르므로 `authoritativeReconcileAfterCompletion`으로 먼저 fresh reconcile하고, 여전히 incomplete일 때만 completion 입력 상태로 돌아갑니다. Bootstrap retry control은 product mutation이 아닙니다.

### Session event 규칙

- `initialSession(nil)`과 provider signed-out event는 `signedOut`입니다.
- `emitLocalSessionAsInitialSession`이 만료된 local session도 emit할 수 있으므로 `isExpired == true`인 initial session은 account RPC나 ready shell을 열지 않습니다. Nonexpired refresh는 reconcile로 가고, revoked/401은 local sign-out으로 갑니다. Transport/timeout은 credential을 지우지 않고 connection-required state에서 refresh retry를 제공합니다.
- Valid initial session과 새 SIWA session은 새 bootstrap generation을 만들고 account reconcile을 한 번 수행합니다.
- Normal token refresh는 ready account에 대해 promotion RPC를 매번 반복하는 trigger가 아닙니다. Expired initial session을 복구하거나 새 account/session으로 바뀐 경우에만 reconcile trigger가 됩니다.
- Offline 여부를 별도 global monitor로 추측하지 않습니다. Reconcile/refresh/retry의 실제 transport 결과로 connection-required 상태를 결정합니다.
- A1 account RPC 자체의 invalid-session rejection은 A1이 처리합니다. A3는 이후 shared projection bootstrap에서 발생한 expired/revoked 처리와 full account-switch cleanup을 추가합니다.
- Protected storage read failure는 session 없음으로 가장하지 않고 account recovery로 갑니다. Sign-in 뒤 session persist failure는 shell/account RPC를 열지 않고 local cleanup을 시도하며, logout remove failure는 현재 process의 signed-out을 되돌리지 않되 typed warning을 남깁니다. Pinned SDK가 storage error를 내부에서 log한 뒤 삼키므로 A1은 `KeychainLocalStorage`에 그대로 delegate하면서 read/write/remove failure signal만 관찰 가능하게 만드는 최소 `AuthLocalStorage` adapter를 사용합니다. Adapter는 SDK bytes, key, encoding을 바꾸거나 token을 해석하지 않으며 credential rotation·generation fence·durable cleanup journal을 소유하지 않습니다.
- Invalid signature/issuer/audience/expiry/nonce와 provider token rejection은 account RPC를 호출하지 않고 shell/mutation 0회로 끝납니다. Local claim preflight는 configuration 진단일 뿐 signature authority가 아니며 최종 rejection은 managed provider가 소유합니다.

### Logout과 async fencing

A1 logout은 다른 기기의 유효 session을 revoke하지 않는 **current-session local logout**입니다. Pinned SDK 호출에서 scope를 생략하지 않고 `.local`을 명시합니다.

1. 현재 generation을 증가시키고 in-flight reconcile/completion을 취소 또는 무효화합니다.
2. In-memory private profile과 entitlement를 즉시 폐기합니다.
3. SDK network 완료 전에 UI를 signed-out으로 전이합니다.
4. Provider SDK의 current-session local credential 제거/logout을 best effort로 실행합니다.
5. Logout generation 이후 도착한 provider session/refresh event도 공개하지 않고 local cleanup을 다시 요청합니다.
6. UI는 즉시 signed-out으로 보이지만 새 SIWA 진입은 current-session cleanup의 provider signed-out settlement가 관찰될 때까지 disable합니다.
7. Remote/storage failure가 signed-out을 되돌리거나 durable retry journal을 만들지 않습니다.

모든 account RPC result와 provider auth event는 `(generation, AccountID)`가 현재 context와 모두 같을 때만 반영합니다. Logout, 새 sign-in 또는 다른 account event 뒤 늦게 도착한 성공/refresh는 shell을 다시 열지 못합니다. Pinned SDK의 in-flight refresh가 `.local` logout 뒤 Keychain에 session을 다시 쓸 수 있으므로 A1 gateway는 late refresh를 무시하는 데 그치지 않고 current-session cleanup을 재실행합니다. Controlled storage integration test와 실기기 relaunch로 최종 durable state가 비었음을 확인하되 custom token storage format이나 crash journal은 만들지 않습니다.

Private account profile은 process memory에만 두고 `AppDomainSnapshot`, `DeviceAccountStoreV3`, `AppEnvironment`, shared catalog나 별도 cache에 저장하지 않습니다. 새 authenticated bootstrap을 시작할 때 이전 private profile을 먼저 폐기하며 실패 뒤 재공개하지 않습니다.

## 4. Private/member profile 경계

여기서 member/public은 인터넷 공개를 뜻하지 않습니다. `anon` application-data read는 계속 0이며 member summary는 B 이후 authenticated membership scope 안에서만 다른 account에게 보입니다.

| Shape | Field | Visibility / owner |
|---|---|---|
| `MemberSummary` | `accountID`, nonblank `displayName` | A1 ready private profile의 실제 구성요소; B부터 membership-scoped projection에서 재사용 |
| `PrivateAccountProfile` | `MemberSummary`, optional email, effective entitlement | 현재 authenticated account 본인, memory-only |
| `GroupMembership` | `accountID`, group별 role | B server relation/response. Role은 profile field가 아님 |

Member/group response에는 다음 field를 금지합니다.

- email 또는 학교 email/verification 상태
- Apple subject와 provider identity/credential
- effective plan, raw entitlement grant와 campaign 정보
- StoreKit product, transaction, original transaction identifier
- `isVerified`

A1에서는 membership authorization이 아직 없으므로 다른 member를 조회하는 `api` endpoint/view를 선적재하지 않습니다. `MemberSummary`는 own ready profile에 포함되어 실제 production consumer를 가지며 B가 같은 shape를 membership-scoped read에 연결합니다.

## 5. Backend migration 방향

Spike의 disposable schema/RPC를 production으로 복사하지 않습니다. A1은 repository root `supabase/`를 production source로 새로 만들고 S3/S4에서 증명한 configuration과 harness pattern만 이식합니다.

### Migration sequence

한 A1 PR 안에 Supabase CLI 순차 migration을 다음 책임 단위로 둡니다. Exact filename은 branch에서 CLI가 생성하며 이 문서가 고정하지 않습니다.

1. **Surface와 account foundation**
   - `private`, `api` schema를 desired state로 생성합니다. Hosted에 수동 생성된 빈 `api`가 있어도 `create ... if not exists`로 migration history와 결속합니다.
   - Local/hosted Data API exposed schema는 `api` 하나이며 `public`에는 P1 application object를 두지 않습니다.
   - `private.accounts`: `auth.users.id`와 같은 UUID PK/FK, lifecycle timestamp. `ON DELETE RESTRICT`로 P1 scope 밖 account deletion이 우회되지 않게 합니다.
   - `private.member_profiles`: `account_id`를 PK이자 account FK로 사용해 account당 정확히 최대 한 row를 두고 nullable display name을 저장합니다. Stored value는 `NULL` 또는 nonblank이고 ready summary는 non-`NULL`만 허용합니다.
   - `private.account_private_profiles`: `account_id`를 PK이자 account FK로 사용해 account당 정확히 최대 한 row를 두고 optional provider/client-initial email을 저장합니다. Stored value는 `NULL` 또는 nonblank입니다.
2. **Entitlement foundation**
   - `private.entitlement_campaigns`: server-side enabled flag, `[activeFrom, activeUntil)`, grant expiry.
   - `private.entitlement_grants`: account, source kind, `startsAt`, optional `expiresAt`, `revokedAt`과 source-specific reference.
   - `launchPromotion(campaignID)`와 `appStoreSubscription(productID, originalTransactionID)`의 conditional check를 두고 promotion은 unique `(accountID, campaignID)`로 수렴시킵니다. Non-null subscription `originalTransactionID`에는 source-filtered global unique를 두어 같은 transaction lineage가 두 account에 귀속되지 않게 합니다.
   - 저장된 `free`/`pro` boolean/column은 만들지 않습니다. Effective plan은 server time에 active하고 revoked되지 않은 grant 집합에서 계산합니다.
   - A1은 StoreKit write/verification endpoint나 signed transaction provenance를 만들지 않습니다. M이 provider-specific validation을 추가해도 grant source/기간/revoke/effective-plan 의미는 다시 정의하지 않습니다.
3. **Authenticated RPC와 deterministic core**
   - Client wrapper는 `SECURITY DEFINER`, `search_path = ''`, schema-qualified reference와 `auth.uid()` actor derivation을 사용합니다.
   - Wrapper signature에는 actor와 logical time이 없습니다.
   - Typed domain rejection은 stable SQLSTATE `MV001`–`MV005`를 사용하며 message text를 client contract로 삼지 않습니다.
   - Time-dependent transaction body는 app role에 execute가 없는 private core가 `(derived actor, logical time, validated input)`을 받아 수행하고 wrapper가 `transaction_timestamp()`를 전달합니다.
   - pgTAP은 같은 private core에 fixed logical time을 전달해 경계를 검증합니다. Production에 mutable test-clock table이나 test-clock RPC를 배포하지 않습니다.
4. **P1 Ad Hoc campaign configuration**
   - Schema/function과 별도 순차 migration에서 `p1-adhoc-2026`을 server configuration으로 넣습니다.
   - `activeFrom` literal은 Gate 0에서 정한 `2026-09-24T00:00:00+09:00`을 사용합니다. 실제 grant 발급은 A1 backend 배포와 campaign 활성화 뒤 시작합니다.
   - `activeUntil`과 grant expiry는 `2027-01-01T00:00:00+09:00`, promotion lifetime grant는 금지합니다.
   - Disable은 이후 새 grant만 막고 기존 grant를 update/delete하지 않습니다.

### Authorization and grants

- 모든 private base table은 RLS를 enable하고 `anon`/`authenticated`의 direct DML을 제거합니다.
- A1에는 별도 invoker read endpoint가 필요하지 않습니다. Account reconcile/complete RPC가 explicit authz transaction 결과로 own private profile을 반환합니다.
- `PUBLIC`/`anon` function execute를 revoke하고 `authenticated`에 두 client wrapper만 최소 grant합니다.
- Private core, clock input과 base table에는 application role execute/write를 주지 않습니다.
- Account ID는 body가 아니라 `auth.uid()`에서만 유도하고 provider-managed user와 일치하는 application account를 find-or-provision합니다.
- Account/profile fill, promotion grant insert와 effective entitlement 계산은 한 transaction입니다. Grant insert/constraint가 실패하면 앞선 account/profile write도 rollback합니다.
- A1 bootstrap은 operation key 대상이 아닙니다. Unique constraint와 semantic replay로 duplicate/concurrent/response-loss 호출을 수렴시킵니다.

## 6. Test matrix

### (a) Client contract — deterministic fake, network 없음

DTO/mapper:

- 두 result variant와 ready/free, ready/promotion Pro golden decode
- canonical UUID/date, missing/wrong type, unknown version/state/plan rejection
- ready blank display name, blank email, session/result AccountID mismatch rejection
- `free + active_launch_promotion` rejection과 `pro + null` subscription-compatible acceptance
- request의 두 optional seed key가 `null` 또는 nonblank string으로 항상 존재하고 actor/account/token/time/campaign field가 없음을 encode golden으로 고정
- `MemberSummary`/group-member fixture에서 email/provider/entitlement/campaign/StoreKit/`isVerified` 누출 검출
- Private ready fixture에서는 optional email/effective entitlement를 허용하되 raw grant, Apple subject, campaign ID, StoreKit identifier와 `isVerified`를 거부
- server `plan`/promotion marker를 소비하고 client clock으로 active grant를 재계산하지 않음

State/session:

- initial nil → signed-out
- valid initial/new session → reconcile → completion 또는 ready shell
- expired initial session은 refresh 전 RPC/shell을 열지 않음
- Expired refresh의 nonexpired success, transport credential 보존/retry, revoked/401 local sign-out을 각각 분리
- Connection-required retry intent별로 refresh/reconcile/authoritative post-completion reconcile부터 정확히 재개
- Apple initial name/email, nil retry, blank seed/completion, same-value retry와 different-value conflict
- Protected storage read/write/remove failure가 session 없음/성공으로 가장되지 않고 shell을 열지 않음
- Malformed token과 invalid signature/issuer/audience/expiry/nonce/provider rejection이 account RPC/mutation 0회
- network failure → stale private profile 없는 connection-required shell
- account RPC 401 → local sign-out
- logout은 SDK 완료 전 signed-out이며 late success를 무시
- Logout request와 provider signed-out settlement 사이에는 새 SIWA가 시작되지 않음
- Logout 중 in-flight refresh가 늦게 Keychain write/event를 발생시켜도 provider event fence가 shell 재개를 막고 cleanup 뒤 durable storage가 비어 있음
- Duplicate auth event, response loss/retry, generation/account mismatch와 reversed completion order
- local logout 한 기기가 다른 유효 session을 revoke하지 않는 gateway contract

UI/composition:

- signed-out, SIWA 진행, display-name completion, ready Free/Promotion shell, connection-required, logout
- A1 shell이 기존 `DemoCatalog`/`AppShell`을 열거나 fake email/`isVerified`를 만들지 않음
- A1 deterministic fake는 `#if DEBUG`와 explicit launch argument에서만 구성되고 Release production composition에서 무효
- 기존 P0.3 bootstrap/persistence golden test는 A1이 수정하지 않고 회귀 실행

### (b) Backend contract — local Supabase/PostgreSQL

Schema/security:

- exposed schema `api` only, `public` application object 없음, private tables/RLS/check/FK/unique 존재
- wrapper `SECURITY DEFINER`, empty search path, qualified reference
- `PUBLIC`/`anon` execute 거부, application role base DML와 private core/time control 거부
- anon bootstrap 거부, authenticated JWT의 `auth.uid()` 사용, forged actor/time parameter가 signature에 없음
- 다른 account private profile 비노출과 member-summary forbidden-key contract

Transaction/profile:

- 신규 account, existing account, provider-managed/client-initial email precedence와 nil non-overwrite
- blank name typed rejection과 mutation 0회
- completion same-value replay, different-value conflict
- duplicate/parallel reconcile에서 account/member-profile/private-profile/promotion-grant row가 각각 하나
- response loss 재호출 수렴과 injected grant failure의 전체 transaction rollback

Entitlement/time:

- campaign active 신규/기존 account grant, inactive 무발급, inactive 생성 account의 이후 active bootstrap 발급
- `[startsAt, expiresAt)` 양 경계, revoked, expiring/lifetime grant의 effective plan
- P1 promotion에 lifetime grant가 만들어지지 않음
- campaign disable 비소급과 duplicate grant 없음
- 같은 subscription original transaction lineage의 cross-account insert가 global unique로 거부되고 기존 귀속은 무변경
- Fixed logical time으로 실행한 private core와 production wrapper의 transaction 의미가 같고 app role에는 time control이 없음

Canonical runner는 pinned Supabase CLI `2.116.0`으로 production root에서 다음 순서를 자동화합니다.

```text
start → reset/migrate/seed → pgTAP → authenticated JWT HTTP caller matrix
→ reset → pgTAP → isolated stack cleanup
```

A1 PR에서 actual runner path와 exact command를 production root에 고정하고, 같은 command의 local 결과와 원격 Backend Gate run URL/commit SHA를 A1 CI provenance에 기록합니다. 이는 Gate 0 종료 근거가 아니라 A1 merge condition이며, 예상 명령을 실행 결과로 기록하지 않습니다.

### (c) Hosted deployment smoke

- Hosted project applied migration/version과 `api`-only schema parity
- 실제 authenticated caller 성공, anon denial과 private route denial
- 동일 실제 account의 parallel reconcile이 account/grant 하나로 수렴
- S1 실기기 native SIWA → account reconcile → relaunch protected restore → account shell → current-session local logout → relaunch signed-out → sign-in
- 두 기기/세션에서 한 기기의 local logout이 다른 기기의 account reconcile을 revoke하지 않음
- S1 continuation과 A1 hosted smoke를 합쳐 실제 Supabase Auth가 corrupted signature, mismatched nonce, expired token과 authorized-client audience mismatch를 거부하고 session을 발급하지 않음을 확인. Audience negative는 disposable P1 provider 설정의 authorized client ID를 통제된 순서로 불일치시킨 뒤 즉시 원복·재확인하며 Services ID를 추가하지 않음
- 위 provider negative 전후 service-only count로 account/profile/grant mutation 0회를 확인. Test token/claim은 memory 밖에 저장하거나 log하지 않고 안전하게 재현하지 못한 negative가 있으면 S1/A1 acceptance를 미실행으로 남김
- Secret, token, Apple subject, email과 response body 없이 migration/deployment identifier와 boolean outcome만 기록

A1에 Event confirm이 없으므로 stale-confirm hosted smoke는 N/A입니다. Service-only hosted fixture lifecycle은 P1 제품 account-deletion UI/command와 분리합니다. Dedicated test account만 생성·cleanup하고 실제 Apple/Ad Hoc 사용자 account에는 적용하지 않으며, secret이나 개인 정보 없이 fixture identifier class, 실행 시각과 cleanup outcome을 provenance에 남깁니다.

### Backend Gate

A1 PR이 `.github/workflows/backend-gate.yml`의 `backend-contract` job을 첫 production migration과 함께 도입합니다.

- Trigger: `main` 대상 모든 pull request + `workflow_dispatch`, workflow-level path filter 없음
- Environment: Ubuntu + Docker-compatible runtime + Supabase CLI `2.116.0`
- Local substitute: Actions 장애 시 같은 command와 version을 실행하고 해당 PR 또는 임시 recovery 기록에 `local-preverified` provenance를 남긴 뒤 복구 후 원격 gate 재실행
- A1 merge condition: actual production runner path/exact command와 workflow를 첫 migration과 함께 review하고, 같은 command의 local green 및 A1 commit 대상 원격 `backend-contract` green run URL을 기록
- Required/provenance: main remote green 뒤 required check로 승격하며, 그 전에도 backend-coupled PR에는 성공 run URL이 필요. `local-preverified`만으로 A1을 merge하지 않음

## 7. Branch와 task 분해

최신 `main`에서 생성한 `feat/account-foundation` 하나에서 A1을 구현하며 stacked PR이나 선행 backend-only merge는 사용하지 않습니다.

| Task | 결과 | Dependency / review |
|---|---|---|
| A1-0 entry 확인 | Gate 0·P0.4 자동 gate, 최신-main·link/authority 정합, exact campaign `activeFrom` 확인 | `e74658f`에서 branch 생성 시 확인 |
| A1-1 contract freeze | [Account API V1](../Contracts/AccountV1/README.md)의 golden·DTO/error/privacy fixture·RPC semantic case 고정, 2026-09-25 로컬 검사 통과 | Backend/iOS 공통 출발점; 정보라 consumer review는 별도 기록 |
| A1-2 backend foundation | root `supabase/`, ordered migration, pgTAP/JWT harness, campaign config | A1-1 뒤; 김나현 primary·이도향 backup |
| A1-3 Backend Gate | canonical runner와 `backend-contract` workflow | A1-2와 함께 도입, remote/local provenance |
| A1-4 provider/session | SDK exact pin, runtime config, native SIWA, protected-storage negative, expired restore guard, provider-event/storage race fence와 `.local` logout | S1 proof를 production boundary로 이식; A1-1과 병렬 가능 |
| A1-5 account client | strict wire DTO/mapper, transport, typed error와 fake | A1-1 뒤; backend fixture와 양방향 contract 확인 |
| A1-6 state machine | generation/AccountID fencing, reconcile/completion/offline/logout 전이 | A1-4·A1-5 뒤 targeted async review |
| A1-7 account shell | signed-out/completion/ready/network-required production UI | A1-6 뒤; 기존 shared app shell 미사용 |
| A1-8 integration | (a)(b)(c) applicable matrix, existing regression, two-device proof, targeted schema/RPC/DTO review | 모든 task 뒤 PR acceptance |

A1-1이 동결되면 A1-2/3 backend와 A1-4 client session 작업은 같은 branch/PR 안에서 병렬 진행할 수 있습니다. A1-5 이후 integration은 실제 backend fixture를 기준으로 합칩니다. A1 merge 뒤에만 최신 `main`에서 A2 branch를 만들고, A2 merge 뒤 A3 branch를 만듭니다.

Targeted review는 최소 세 번 수행합니다.

1. Schema/RLS/RPC/transaction과 fixed-time core 도입 직후
2. DTO strict mapper/error/privacy fixture 도입 직후
3. Auth state async generation/logout/current-session scope integration 직후

## 8. Production 시작 상태

2026-09-24에 S1 실기기 proof, S3/S4 backup 환경 재현, A1–A3 계획 범위·review/handoff 기준과 설계 supersede를 Gate 0 기록에 추가했습니다. P0.4 자동 gate와 PR #33·#35 반영 뒤 `main` `e74658f`의 계약·링크를 확인하고 `feat/account-foundation`을 생성했습니다. A1-1 contract freeze부터 production 구현을 진행할 수 있습니다.

Production Backend Gate runner path/exact command와 원격 green provenance는 Gate 0 blocker가 아니라 위 Backend Gate 절의 **A1 merge blocker**입니다. Gate 0 proof의 S3/S4 runner를 production root로 복사했다고 가정하지 말고, A1 migration과 test surface가 확정된 뒤 필요한 부분만 이식·review합니다.

## A1-1 산출물·검증 — 2026-09-25

- `Contracts/AccountV1`에 wire fixture 90개(정상 16개·거부 74개), error fixture 19개, RPC semantic specification 27개를 고정했습니다. Normal golden은 mapping 기대값을 포함하고 모든 JSON은 합성 데이터입니다.
- `python3 Contracts/AccountV1/verify.py`: wire 판정·mapping 기대값, error taxonomy, RPC reference/형식 검사 3개 통과. RPC 27개는 명세 참조만 검사했으며 DB·HTTP 동작을 실행하지 않았습니다.
- 임시 사본에 null field 누락, mapping 기대값 변조, error 기대값 변조, 없는 RPC fixture 참조를 각각 주입했을 때 검사기가 4건 모두 실패로 검출했습니다. 문서 로컬 링크와 `git diff --check`도 통과했습니다.
- Targeted integration self-review에서 API DTO와 persistence DTO의 분리, Unicode blank 판정, integer version/duplicate key, timestamp·session UUID, error 분기 우선순위와 timeout의 불확정 commit 의미를 확인했습니다. Persistence-only로 적힌 `AGENTS.md`의 wire 경계를 기존 P1 API 계획과 맞췄습니다.
- Production app/SDK/DB 구현 변경이 없어 Xcode·engine·hosted 검증은 실행하지 않았습니다. A1-2는 RPC case를 실제 pgTAP/JWT/transaction test에, A1-5는 wire/error case를 실제 Swift mapper·transport test에 연결합니다. 정보라의 별도 consumer review는 이번 실행에 포함되지 않았습니다.
