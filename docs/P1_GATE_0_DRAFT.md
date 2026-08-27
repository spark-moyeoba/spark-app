# Moyeoba P1 Gate 0 결정 초안

> **상태: 세 core member 합의와 technical spike 완료 전 초안입니다.** 2026-08-26 이도향의 제품·운영 결정을 반영했습니다. 이 문서는 아직 A production code 착수를 승인하지 않으며, 확정 시 합의 링크와 실제 검증 근거를 채우고 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)의 supersede 기록으로 승격합니다.

이 문서는 [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md)의 Gate 0 item 1–11에 실제 선택값과 종료 조건을 배정합니다. 결과 계약은 provider 선택과 분리하고, Supabase 고유 구현은 아래 capability spike가 모두 통과할 때만 확정합니다.

- 작성 기준 P1 plan commit: `501a84b`
- 제품·운영 입력: 2026-08-26 이도향 결정
- Gate 0 미완료: 김나현·정보라 합의 기록, Apple/Supabase 실제 설정, S1–S4 실행 증거, Backend Gate exact command·CLI version
- A1 entry 미완료: P0.3 actual sign-off, P0.4 remote-gate 복구 계획과 handoff 합의, 최신-main rebase·local link 정합, `DESIGN_DECISIONS.md` supersede 뒤 `AGENTS.md` P1 authority/cache 갱신
- Merge 순서: 이 파일을 기준 P1 plan보다 먼저 단독 merge하지 않고 같은 P1 문서 변경에 포함

## 결정 요약

| Gate 0 항목 | 초안 결정 | 상태 |
|---|---|---|
| 1. Managed backend | **Supabase를 default candidate로 조건부 채택**. 4개 spike가 모두 통과하면 추가 broad 비교 없이 확정 | spike 대기 |
| 2. Identity/auth | native Sign in with Apple only, 기존 Bundle ID 유지, provider session 사용 | Portal·spike 확인 대기 |
| 3. Authority | shared state는 server authoritative, `DeviceAccountStoreV3`만 device durable, shared cache 없음 | 사용자 결정 |
| 4. API/profile | private/public profile 분리, Data API exposed schema는 `api` 하나, read는 RLS-backed invoker surface, mutation은 explicit transactional RPC authorization boundary | spike 확인 대기 |
| 5. Legacy V2 | 실제 account import 없이 irrecoverable default discard | 사용자 결정 |
| 6. Verification | runtime/domain의 `isVerified` 제거, frozen V2 codec에만 보존 | 사용자 결정 |
| 7. Test | client fixture + local backend + hosted race smoke의 3층 | 명령·환경 증거 대기 |
| 8. Backend 운영 | 같은 repository의 `supabase/`, 김나현 primary·이도향 backup, 이도향 Supabase owner | 환경 생성·추정치 대기 |
| 9. Distribution | P1 Core는 local development와 Ad Hoc only, TestFlight/App Store 금지 | 사용자 결정 |
| 10. Entitlement | `p1-adhoc-2026` 임시 campaign, 2026-12-31까지 유효, lifetime grant 금지 | 사용자 결정 |
| 11. A 분해 | A1 identity/account → A2 device V3 → A3 authenticated bootstrap | 사용자 결정 |

표의 `사용자 결정`은 이도향의 입력이 확정됐다는 뜻이며, 세 core member의 Gate 0 합의가 끝났다는 뜻은 아닙니다.

## 1. Supabase 조건부 채택과 capability spike

### Default candidate

Spike 통과 시 P1 stack은 다음으로 확정합니다.

- hosted Supabase project 1개: Free plan, Seoul `ap-northeast-2`, disposable P1 Ad Hoc environment
- Supabase Auth와 native Sign in with Apple
- Supabase PostgreSQL, RLS, Database Functions/RPC
- iOS는 spike 시점의 최신 stable `supabase-swift`를 exact version으로 고정하고 beta major를 사용하지 않음
- backend source는 별도 repository가 아니라 이 repository의 `supabase/`가 소유
- A1–A3에는 Edge Functions를 도입하지 않음. 외부 secret/webhook 필요성이 실제로 생기는 M 또는 후속 bundle이 처음 소유

Free project는 production availability나 recovery를 보장하는 환경으로 간주하지 않습니다. 지속적인 외부 사용자, inactivity pause 비허용 또는 정기 복구 요구가 생기면 Pro 전환을 별도로 결정합니다. 중요한 데이터가 생기기 전까지 P1 환경은 reset 가능한 disposable state이며, 필요 시 별도 export를 수행합니다.

### Provider와 Moyeoba 책임 경계

| 책임 | 소유 |
|---|---|
| Native authorization UI와 Apple ID token 발급 | Apple `AuthenticationServices` |
| Apple token claim 검증과 provider session lifecycle | Supabase Auth |
| Authenticated database actor primitive (`auth.uid()`) | Supabase Auth + PostgreSQL |
| RLS·transaction·unique/FK/check 실행 primitive | PostgreSQL |
| Membership·role·resource visibility policy와 RPC authz | Moyeoba backend contract |
| Domain invariant, typed result·idempotency semantics | Moyeoba application/domain |
| Protected session storage·logout UI와 runtime composition | Moyeoba iOS + provider SDK |

Provider primitive의 존재가 Moyeoba의 membership/role/privacy/domain transaction 책임을 대신하지 않고, Moyeoba가 provider token/session protocol을 다시 구현하지도 않습니다.

### Spike 네 항목

| # | 증명할 결과 | Pass 기준 |
|---|---|---|
| S1 | native SIWA round-trip | Supabase Apple provider의 authorized client ID에 현재 Bundle ID를 등록하고, `AuthenticationServices`가 받은 Apple ID token의 `aud`와 nonce로 Supabase session을 만든 뒤 재실행 protected session restore와 명시적 logout을 확인 |
| S2 | SDK 호환성 | 현재 Xcode·Swift 설정에서 pinned stable SDK가 compile되고, Release app에 server secret 없이 protected credential storage를 구성 가능 |
| S3 | local backend workflow | 새 checkout에서 migration → seed → backend test → reset을 문서화된 명령으로 재현하고 schema version, local `config.toml`과 hosted project의 Data API exposed-schema 목록이 정확히 `api` 하나로 일치함을 확인 |
| S4 | authorization·transaction 표현력 | 실제 `anon`/`authenticated` caller로 아래 `private` base table + exposed `api` surface의 grant·RLS matrix와 concurrent RPC unique/atomic 결과를 검증하고, time-dependent RPC를 fixed logical time으로 재현하되 app role이 test clock을 제어하지 못함을 확인 |

S4 caller matrix는 다음 결과를 각각 증명합니다.

- `authenticated`: 자기 authorization 범위의 complete projection read 성공
- `anon`: 모든 application-data read 거부
- 다른 authenticated account/group scope의 row: read 거부 또는 존재를 노출하지 않는 결과
- Data API의 `private` schema route와 base-table direct DML: 거부
- Request body의 forged actor와 권한 밖 mutation: 무변경 거부

Fixed logical time의 구체적 mechanism은 spike에서 선택합니다. Private clock function이나 test-only helper 중 무엇을 쓰더라도 production RPC와 같은 transaction 의미를 재현하고, `anon`/`authenticated`에는 clock control object의 접근·실행 권한을 주지 않습니다.

네 항목이 모두 통과하면 Supabase를 확정하고 AWS/Firebase broad architecture 비교를 다시 열지 않습니다. 하나라도 blocker이면 실패한 capability와 재현 절차를 기록하고, 그 blocker를 해결하는 최소 provider composition만 비교합니다. Preference나 일시적인 구현 미숙을 provider blocker로 기록하지 않습니다.

Spike는 production endpoint를 선구현하는 bundle이 아닙니다. 재현 가능한 최소 proof와 실제 명령·결과만 Gate 0 근거로 남기고, 버릴 실험용 schema나 credential을 production source에 merge하지 않습니다.

## 2. Apple identity와 account 계약

### Apple 운영 결정

- Apple Developer Account Holder: **이도향**
- Sign in with Apple capability administrator: **이도향**
- primary App ID / Bundle ID: **`io.github.spark-moyeoba.moyeoba` 유지**
- A 착수 전 Apple Developer Portal에서 해당 Bundle ID 등록 가능 여부와 primary App ID의 SIWA capability 활성화를 실제 확인

P1은 iOS Ad Hoc만 대상으로 하므로 인증 flow를 다음 native 경로로 고정합니다.

```text
AuthenticationServices
→ Apple ID token + nonce
→ Supabase signInWithIdToken
→ Supabase managed session
```

P1 Core에는 web OAuth, Services ID, redirect callback, `.p8` client-secret rotation을 도입하지 않습니다. 여러 기기의 유효한 provider session은 허용하고, 새 로그인 때문에 기존 기기를 account-wide revoke하는 custom fencing은 만들지 않습니다.

`supabase-swift`의 protected session persistence를 사용합니다. **A1**은 저장된 initial session 관찰, 기본 sign-in/sign-out, provider SDK session 제거와 signed-out↔authenticated account shell 전이를 소유합니다. **A3**는 A1이 관찰한 restored/current session을 이용한 online shared-runtime bootstrap, expired/revoked 처리, in-memory shared projection 폐기, account switch와 fresh projection + device state composition 뒤 runtime activation을 완결합니다. A1 logout은 즉시 signed-out까지 독립적으로 끝나며 A3 이후 shared runtime cleanup이 같은 전이에 결합됩니다.

### Account identity

- `AccountID`는 domain UUID입니다.
- Supabase Auth가 Apple provider identity를 auth user로 mapping하고, P1 Supabase realization에서는 그 `auth.users.id` UUID value를 `AccountID` backing value로 사용합니다. 별도 account UUID mapping table은 만들지 않습니다.
- Swift/domain/API 이름에 `SupabaseUserID`, `supabaseUID` 같은 vendor 이름을 퍼뜨리지 않습니다.
- Apple `sub`는 provider identity이며 domain/API identity가 아닙니다. Group/member wire와 domain에 노출하지 않습니다.
- Domain의 Account 의미와 lifecycle을 `auth.users` record 자체로 정의하지 않습니다. Moyeoba private account/profile·entitlement와 향후 account-deletion transaction은 별도 application 계약이며 UUID value만 공유합니다.
- Actor는 모든 authenticated request에서 provider session의 `auth.uid()`로 서버가 유도하고 request body의 actor ID를 신뢰하지 않습니다.

Apple name/email은 최초 authorization에서만 올 수 있는 optional profile 초기화 입력입니다. Identity·authorization 증거로 사용하지 않고, response loss나 nil 재시도에서 기존 값을 덮어쓰지 않습니다. 저장된 display name이 없을 때만 onboarding 보완을 요청합니다.

## 3. API와 보안 경계

P1은 managed session·TLS·database primitive를 사용하며 Moyeoba가 access/renewal credential protocol, token rotation/reuse detection 또는 범용 security framework를 만들지 않습니다.

### Read path

- `anon`에는 application data read를 허용하지 않습니다.
- P1 application Data API의 exposed schema 목록은 **`api` 하나로 고정**하며 local `config.toml`과 hosted Supabase project가 정확히 같은 값을 사용합니다. Application base table은 exposed 목록에 없는 `private` schema에 두고 RLS를 활성화합니다. `public`도 P1 application Data API exposed 목록에 넣지 않고 application table/view/function을 두지 않으며, client-facing read/mutation surface는 `api` schema만 사용합니다. Provider default가 어떤 schema를 노출하는지에 계약을 의존하지 않습니다.
- Complete projection read function은 `api` schema에서 **`SECURITY INVOKER`를 명시**하고, base table RLS가 account ownership, membership, group scope와 private/public profile 경계를 강제하게 합니다.
- Read view가 실제 endpoint에 필요하면 **`WITH (security_invoker = true)`를 명시**합니다. 기본 view가 creator 권한으로 underlying RLS를 우회하지 않는다고 가정하지 않습니다.
- `authenticated`에는 chosen invoker read surface 실행과 그 underlying read에 필요한 최소 privilege만 부여하며 base-table write grant는 주지 않습니다. `private` schema는 Data API exposed schema 목록에 넣지 않습니다.
- Provider 제약 때문에 privileged read function이 꼭 필요하면 RLS가 적용된다고 가정하지 않고 mutation RPC와 같은 explicit actor/authz·`search_path`·grant 규칙을 적용하며 예외 이유를 기록합니다.
- Group/member 응답에 email, Apple subject, entitlement grant, campaign과 StoreKit identifier를 금지합니다.

### Mutation path

- `anon`과 `authenticated`의 base-table `INSERT`/`UPDATE`/`DELETE` grant를 제거합니다.
- Client에는 endpoint별 transactional RPC의 최소 `EXECUTE`만 허용하고 `PUBLIC`의 기본 function execute 권한을 제거합니다.
- RPC는 `auth.uid()`로 actor를 유도하고 membership·role·resource visibility를 함수 안에서 명시적으로 검증합니다.
- Unique/FK/check constraint와 transaction isolation이 application invariant를 보강합니다.
- `private` base table을 쓰는 mutation RPC는 `SECURITY DEFINER`, `search_path = ''`와 schema-qualified object를 사용하고 함수별 최소 grant만 부여합니다.
- `service_role`과 server secret은 iOS binary, source, fixture와 log에 넣지 않습니다.

따라서 기본 read surface에서는 **RLS가 read authorization boundary이고, transactional RPC의 explicit authz가 command authorization boundary**입니다. RLS는 실행 주체에 실제 적용되는 경우에만 defense-in-depth이며, privileged read/mutation RPC의 actor·role 검증을 대신한다고 가정하지 않습니다.

### Mutation·freshness 결과 계약

- Wire에는 `actingUserID`를 두지 않습니다.
- Operation-key successful idempotency 대상은 `createGroup`, direct `createEvent`, new/reschedule `createSchedulingSession`, `confirm`입니다. Same key/same payload는 같은 resource를 반환하고 same key/different payload는 typed conflict입니다.
- `joinByCode`, Event `join`/`leave`는 unique constraint와 semantic replay로 수렴시키고 별도 operation journal을 만들지 않으며, busy publish는 ordered replace/CAS 또는 동등 primitive를 사용합니다.
- Complete projection은 opaque monotonic `projectionRevision` **또는 동등한 freshness proof**를 반환합니다.
- 모든 shared mutation을 하나의 전역 total-order counter에 묶는 구현은 Gate 0에서 강제하지 않습니다.
- Busy·participation 등 stale 판정이 필요한 entity revision과 client request generation은 별도로 유지합니다.
- Older response가 newer memory state를 덮지 못하고, complete projection mapping·device composition·전체 invariant 검증 성공 뒤에만 runtime root를 한 번 publish합니다.

## 4. Authority, persistence와 distribution

다음 [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md)의 계약을 변경 없이 확정 대상으로 둡니다.

- Shared users/groups/membership/events/participation/sessions/타인 busy/private entitlement는 server authoritative입니다.
- Device에는 provider credential, UI/Calendar state와 account-keyed Schedule을 가진 `DeviceAccountStoreV3`만 durable합니다.
- Raw Schedule은 device-only이고 서버에는 파생 busy projection만 보냅니다.
- Shared projection은 memory-only이며 disk cache, offline shared-state read와 offline mutation queue를 만들지 않습니다.
- Apple Calendar busy는 device-side hard feasibility와 ranking에 사용하고 server confirm은 published Schedule busy만 강제합니다.
- Runtime/domain의 `isVerified`와 학교 이메일 badge를 제거하고 frozen V2 decoder/golden만 legacy key를 보존합니다.

Legacy V2는 미배포 demo identity의 prototype root입니다. 최초 authenticated bootstrap에서 실제 account로 Schedule이나 shared graph를 import하지 않고, 빈 authenticated Schedule과 `discarded(sourceV2Digest)`를 원자 commit한 뒤 irrecoverable default discard합니다. Cleanup 실패가 V2 재노출로 이어져서는 안 됩니다.

P1에는 account deletion이 없으므로 distribution은 **local development + Ad Hoc only**입니다. TestFlight/App Store는 계정·SIWA token·device Schedule·shared history의 삭제/보존 계약을 별도 blocking scope로 설계·구현하기 전 시작하지 않습니다.

이는 internal TestFlight까지 기술적으로 불가능하다는 뜻이 아니라, 계정 삭제가 없는 P1에서 배포 surface를 넓히지 않기로 한 **의도적으로 더 엄격한 project policy**입니다. Internal TestFlight 허용은 P1 Gate 0의 암묵적 예외로 두지 않고 별도 distribution 결정으로만 다시 엽니다.

## 5. Entitlement와 P1 promotion

P1 Ad Hoc entitlement 검증은 실제 public launch promotion과 분리합니다.

Participation/Scheduling correctness 자체는 Pro를 요구하지 않지만, P1에서 account provisioning과 grant bootstrap의 결합을 검증한다는 2026-08-26 제품 결정을 유지합니다. M은 StoreKit purchase/restore와 server reconciliation을 소유하며 entitlement foundation과 Ad Hoc promotion을 A1에서 다시 가져가지 않습니다.

| 설정 | 결정 |
|---|---|
| campaign ID | `p1-adhoc-2026` |
| active window | Gate 0 확정 시점부터 `2027-01-01T00:00:00+09:00` 직전까지 |
| 대상 | P1 Ad Hoc environment의 active 기간 중 authenticated bootstrap한 모든 account |
| grant | Pro promotion grant |
| grant expiry | `2027-01-01T00:00:00+09:00` |
| lifetime grant | 금지 (`expiresAt=nil` 사용 안 함) |

Unique `(accountID, campaignID)`로 idempotent upsert하고, campaign 비활성화는 새 grant만 중단하며 이미 발급한 grant의 expiry를 소급 변경하지 않습니다. Promotion grant를 StoreKit transaction으로 표현하지 않습니다. 실제 공개 출시 때는 새 campaign ID, 대상, 기간과 lifetime 여부를 다시 결정합니다.

Campaign active window와 on/off는 server-side configuration입니다. Client constant나 app release가 활성 여부를 결정하지 않습니다. A1은 **매 authenticated account bootstrap에서 account를 find-or-provision하고 active campaign grant 존재 여부를 같은 idempotent server transaction에서 reconcile**합니다. Campaign inactive 때 생성된 기존 account도 이후 active 기간에 로그인했을 때 grant가 없으면 발급받으며, RPC 이름이나 내부 분해는 Gate 0에서 고정하지 않습니다. 이 경로에는 Edge Function을 사용하지 않습니다.

## 6. Backend 운영과 검증 provenance

### 소유

- Supabase organization owner / billing administrator: **이도향**
- Backend primary: **김나현** — schema, RLS, RPC, migration, local/hosted backend test와 deploy
- Backend backup: **이도향** — primary 부재 시 migration → local reset → test → hosted deploy/recovery 절차 재현
- iOS/API consumer review: **정보라** — DTO/error/privacy 경계와 앱 소비 관점 review

Backup의 완료 기준은 primary와 동일한 구현량이 아니라, 문서만 보고 local reset·test와 hosted deployment를 재현하고 현재 migration/deployment identifier를 설명할 수 있는 상태입니다. Actual credential, invite code, email과 signed transaction은 source·fixture·log에 남기지 않습니다.

### Repository와 환경

- Backend source: 이 repository의 `supabase/`
- Migration: Supabase CLI가 생성한 순차 migration을 source control에 포함
- Local seed/reset/backend test: spike에서 실제 재현한 명령을 Gate 0 확정 기록에 고정
- Hosted environment: Seoul Free P1 project 하나, project/deployment identifier와 applied migration version을 secret 없이 기록
- Rollback 책임: 김나현 primary, 이도향 backup. Disposable P1 data에 한해 reset 가능하며, 보존 데이터가 생긴 뒤 destructive reset을 production rollback으로 사용하지 않음
- Determinism: backend transaction test는 고정 server clock과 deterministic identifier를 사용할 수 있어야 하며 app role이 test control에 접근할 수 없어야 함

각 bundle의 업무일 추정과 backend review 가능 시간은 S1–S4를 마친 뒤 실제 SDK·migration·RPC proof 비용을 근거로 owner가 기록합니다. 근거 없는 선행 추정치를 Gate 0 결정으로 고정하지 않습니다. Primary가 합의한 handoff 시점에 작업할 수 없으면 backup이 최신 migration, 실행 명령, 환경 identifier와 미해결 blocker를 인수한 뒤 진행합니다.

## 7. 테스트 전략

| 층 | 범위 | 실행 위치 |
|---|---|---|
| (a) client contract | transport/DTO/error fixture, response ordering, mapping·composition failure | `MoyeobaTests`, network 없는 deterministic fake |
| (b) backend contract | schema/RLS/function grant, Data API caller, forged actor, privacy negative, transaction·constraint·idempotency | local Supabase/PostgreSQL + Data API backend test |
| (c) deployment smoke | real provider configuration, parallel race, stale-confirm, migration/deployment mismatch | hosted Seoul P1 project |

Fake transport는 (a)층 fixture이며 (b)·(c)를 대체하지 않습니다. 각 bundle은 계약에 영향을 주는 층만 실행하고 적용되지 않는 층은 이유와 함께 N/A로 기록하며, F가 전체 3층과 N/A 근거를 audit합니다. Exact test command, CLI/SDK version, schema migration version, seed/reset 결과와 hosted deployment identifier는 spike에서 실제 실행한 값만 기록합니다. S1의 Apple system sheet를 포함한 실계정 E2E는 실기기 검증으로 남기고, 실행하지 않은 결과를 자동 테스트 통과로 기록하지 않습니다.

### Backend Gate CI 결정

- Workflow/check: 별도 Linux **Backend Gate** workflow와 `backend-contract` job. 첫 실제 backend migration·test를 도입하는 A1 PR이 `.github/workflows/backend-gate.yml`을 함께 만들며, Gate 0에서 사용되지 않는 빈 workflow는 선적재하지 않습니다.
- Trigger: `main` 대상 모든 pull request와 `workflow_dispatch`. Required check 누락을 피하기 위해 workflow-level path filter를 두지 않습니다.
- Environment: Ubuntu runner + Docker-compatible runtime, S3에서 고정한 stable Supabase CLI exact version.
- Command sequence: local stack start → migration/seed reset → `supabase test db` → S4 Data API contract harness → stack cleanup. Exact executable command와 harness tool은 S3/S4에서 실제 통과한 값을 이 문서에 기록합니다.
- CI outage substitute: Actions 사용 불가 기간에는 같은 pinned CLI·Docker·command를 local에서 실행하고 OS, CLI version, migration commit과 결과를 `CI_OUTAGE_LEDGER.md`에 `local-preverified`로 기록합니다. 이는 remote Backend Gate 통과를 대체하지 않습니다.
- Required/provenance: workflow가 `main`에서 remote green으로 검증된 뒤 branch protection의 required check로 승격합니다. 그 전이나 설정상 required 지정이 불가능한 경우에도 A1의 첫 backend 도입 PR부터 이후 backend-coupled PR은 성공 run URL을 PR에 기록하고 누락·실패 상태로 merge하지 않습니다.

Supabase CLI는 local과 CI에서 같은 stack을 실행할 수 있지만, spike가 실제 command를 증명하기 전에는 예상 명령을 성공 기록으로 취급하지 않습니다.

## 8. A executable decomposition

A production 개발은 아래 A1 production entry gate가 닫힌 뒤 시작합니다. 그 뒤 A1과 A2의 독립 영역을 병렬 준비할 수 있지만 merge와 production integration은 **A1 → A2 → A3** 순서입니다. B와 M은 A3 merge 뒤에만 시작합니다.

| Bundle | Branch | 책임 | 안전한 종료 상태와 acceptance |
|---|---|---|---|
| A1 — Identity/account foundation | `feat/account-foundation` | pinned Supabase SDK의 protected session persistence·initial session 관찰, native SIWA, 기본 sign-in/sign-out, account find-or-provision·promotion reconcile과 display-name completion, private/public account DTO | Private account read/reconcile 성공 뒤 아래 persistent authenticated shell을 공개하되 shared runtime root는 열지 않음. SDK logout은 즉시 signed-out. Offline shell은 stale profile 대신 연결 안내+logout만 제공. SIWA name/stored-name completion, provider negative, duplicate provisioning, 매-bootstrap promotion idempotency 통과 |
| A2 — Device account V3 | `feat/device-account-v3` | `DeviceAccountStoreV3`, account isolation, V2 quarantine/default discard, `isVerified` 제거, V2/V3 golden·recovery | A1 AccountID에 귀속된 device state를 만들고 server projection 전에는 runtime root를 열지 않음. Crash point, cross-account 미노출, canonical golden 통과 |
| A3 — Authenticated bootstrap | `feat/authenticated-bootstrap` | restored/current session의 online shared-runtime bootstrap, expired/revoked 처리, in-memory projection 폐기와 account switch, complete projection·freshness proof·serialized device composition, single committed runtime source와 observable revision | Fresh projection과 matching Schedule의 합성 성공 때만 shell의 shared runtime을 활성화. Older response 차단, logout cleanup/offline/revoked/mapping failure/account switch와 Release auth-bypass 무효화 통과 |

**A1 authenticated shell은 A3 이후에도 유지되는 account-level production surface이며 runtime root나 placeholder가 아닙니다.** Signed-out에서는 로그인 화면을, authenticated session과 private account read/reconcile 성공 뒤에는 실제 display name, effective entitlement, logout과 Profile/account navigation을 제공합니다. Network가 없으면 stale private profile/shared state를 열지 않고 같은 shell 안에서 `인터넷 연결이 필요합니다`와 logout만 제공합니다. Shared group/Event 영역과 device Schedule이 필요한 product 영역은 demo data나 fake success로 채우지 않고 gated 상태로 둡니다. A3는 이 shell을 제거하거나 교체하지 않고 fresh complete projection + matching `DeviceAccountStoreV3` composition 성공 시 해당 shared runtime 영역만 활성화합니다.

A2는 `AccountID = UUID` 계약만 사용하므로 entry gate 뒤 A1과 일부 병렬 개발할 수 있지만, production wiring과 merge는 A1 뒤에 수행합니다. 각 branch는 후속 코드를 위한 빈 protocol이나 임시 mock 화면을 남기지 않습니다. **A1은 authenticated account bootstrap/reconcile과 shell을, A3는 shared-runtime bootstrap과 runtime-root 공개를 소유합니다.** 이 상태들은 같은 최종 auth/bootstrap state machine을 단계적으로 완성합니다.

## Gate 0 자체 종료 조건

다음이 모두 충족되면 provider·architecture·운영 결정을 Gate 0에서 확정할 수 있습니다. Gate 0 종료만으로 A1 production code를 시작하지 않습니다.

1. Apple Developer Portal에서 `io.github.spark-moyeoba.moyeoba` 등록 가능 여부와 SIWA capability를 확인
2. Supabase organization/project와 Seoul region 생성, owner·billing·deployment identifier 기록
3. S1–S4를 실제 실행하고 명령·환경·결과·blocker 없음 기록
4. Supabase Swift exact stable version과 protected credential storage 선택 기록
5. Backend local/hosted test 명령, migration/seed/reset·deterministic time test 방법과 Backend Gate CLI/harness exact command 기록
6. A1–A3 업무일 추정, backend review 가능 시간과 primary→backup handoff 조건 기록
7. P1 계획의 authority/V2/profile/dependency supersede 항목을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 추가
8. 세 core member 합의 링크와 날짜 기록

Gate 0 합의가 완료되면 이 문서의 상태를 `확정`으로 바꾸고 spike 전제와 실제 선택이 다른 문장을 수정합니다. Secret이나 실제 개인 정보는 이 문서와 합의 링크에 기록하지 않습니다.

## A1 production entry gate

Gate 0을 먼저 닫아도 다음 선행조건을 모두 충족하기 전에는 A1 production branch를 시작하지 않습니다.

1. 위 Gate 0 자체 종료 조건 완료
2. [P0.3 release gate](P0_3_RELEASE_GATE.md)의 actual sign-off 완료
3. [P0.4 계획](P0_4_IMPLEMENTATION_PLAN.md) code queue의 원격 gate 복구 계획 기록
4. P0.4 internal pre-validation handoff와 P1 반영안에 대한 세 core member 합의 기록
5. 선행 문서가 merge된 최신 `main`으로 P1 문서를 rebase하고 P0.4·CI ledger를 포함한 local link 정합 확인
6. Gate 0 supersede를 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 기록한 뒤 root [AGENTS.md](../AGENTS.md)의 durable authority/runtime contract와 active bundle cache를 P1 기준으로 갱신하고, plan·decision·working contract 사이에 충돌이 없음을 확인

이 entry gate가 닫힌 뒤에만 최신 `main`에서 `feat/account-foundation`을 만들고 A1 production code를 시작합니다.

위 책임 경계와 결과 계약에 대한 broad architecture review는 이 초안에서 닫고, 다음 단계는 S1–S4 capability spike와 A1 production entry 준비입니다. Spike가 전제를 반증하거나 새 architecture-contract 충돌이 발견되지 않는 한 provider-specific 세부사항은 해당 sub-bundle의 targeted implementation review에서 해결합니다.

## 공식 참고 자료

- [Supabase — Login with Apple](https://supabase.com/docs/guides/auth/social-login/auth-apple)
- [Supabase — Row Level Security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [Supabase — Database Functions](https://supabase.com/docs/guides/database/functions)
- [Supabase — Local development with schema migrations](https://supabase.com/docs/guides/local-development/cli-workflows)
- [Supabase — CLI setup and local stack](https://supabase.com/docs/guides/local-development/cli/getting-started)
- [Supabase — CLI config](https://supabase.com/docs/guides/local-development/cli/config)
- [Supabase — Database testing](https://supabase.com/docs/guides/local-development/testing/overview)
- [Supabase — Available regions](https://supabase.com/docs/guides/platform/regions)
- [Apple Developer — About Sign in with Apple](https://developer.apple.com/help/account/capabilities/about-sign-in-with-apple/)
- [Apple Developer — TestFlight overview](https://developer.apple.com/help/app-store-connect/test-a-beta-version/testflight-overview/)
- [Apple Developer — Add internal testers](https://developer.apple.com/help/app-store-connect/test-a-beta-version/add-internal-testers/)
