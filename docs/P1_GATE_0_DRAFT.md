# Moyeoba P1 Gate 0 결정 기록

> **상태: Gate 0 결정 확정(2026-09-24), repository publication은 PR #33 소유.** S1–S4의 최소 pass 근거와 backend backup 환경 재현을 기록했습니다. 이도향은 세 core member의 구두 합의를 확인했고, 업무일·review·handoff 기준은 고정 일정이 아닌 착수 시 조정 가능한 계획값으로 확정했습니다. 구두 합의는 각 구성원의 별도 서면 승인으로 표시하지 않습니다. P0.4 기존 제품 UI 후속 수정은 Gate 0 종료 조건이 아니며 다음 단계 전에 별도 처리합니다. **Gate 0 확정만으로 A1 production 착수를 승인하지 않습니다.**

이 문서는 [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md)의 Gate 0 item 1–11에 실제 선택값과 종료 조건을 배정합니다. 결과 계약은 provider 선택과 분리하고, Supabase 고유 구현은 아래 capability spike가 모두 통과할 때만 확정합니다.

- 기준 main: `origin/main` `69ae90634c8b981edb7d739d910034438bdcccf1` (2026-09-03 확인, local `main`과 동일)
- Gate 0 final provenance: 이 문서, [P1 구현 계획](P1_IMPLEMENTATION_PLAN.md), [A1 구현 준비 계약](P1_A1_IMPLEMENTATION_PREP.md), [설계 supersede](DESIGN_DECISIONS.md), `Spikes/S1`–`S4` proof를 [PR #33](https://github.com/spark-moyeoba/spark-app/pull/33)에서 함께 review합니다. 최종 merge SHA의 authoritative record는 해당 PR의 `mergeCommit` metadata입니다.
- 제품·운영 입력: 2026-08-26 이도향 결정
- Gate 0 완료: hosted Supabase project/ref/Seoul region, organization owner·billing 책임, S1–S4의 최소 pass 근거, Backend Gate의 pinned CLI·runner/runtime 구성요소·검증 순서·provenance 계약, A1–A3 계획 범위·review/handoff 기준, 2026-09-24 구두 합의 확인과 설계 supersede
- Gate 0 후속 검증: S1의 만료 refresh·in-flight logout race·다른 기기 session은 이번 실기기 실행에서 미검증이며 A1 검증에 이월
- A1 entry 미완료: P0.3 actual sign-off, P0.4 internal handoff 합의와 회의 후 UI 후속 범위, PR #33 반영 뒤 최신 `main` 정합. 설계 supersede와 `AGENTS.md` 전환 cache는 이 changeset에서 갱신
- A1 merge 미완료: production root의 actual Backend Gate runner path/exact command와 원격 `backend-contract` 성공 provenance. 이는 Gate 0 종료 조건이 아니라 A1 merge condition입니다.
- 로컬 Gate 0 재검토: CI outage cleanup actual main `69ae906` 기준으로 evidence 포함 범위, 링크, static syntax와 현재 실행 가능 검증을 재검토했습니다. 2026-09-24의 후속 S1 실기기·backend backup 재현은 아래에 별도 기록했습니다.
- Merge 순서: 이 파일을 기준 P1 plan보다 먼저 단독 merge하지 않고 같은 P1 문서 변경에 포함

## 결정 요약

| Gate 0 항목 | 확정 결정 | 상태 |
|---|---|---|
| 1. Managed backend | **Supabase 채택**. S1–S4의 최소 pass 기준을 충족했으며 production 결합은 A1부터 시작 | Gate 0 확정; A1 production entry 별도 |
| 2. Identity/auth | native Sign in with Apple only, 기존 Bundle ID 유지, provider session 사용 | S1 PASS: App ID/SIWA·provider 설정, 실기기 로그인·Keychain 복원·logout·재실행·재로그인 확인 |
| 3. Authority | shared state는 server authoritative, `DeviceAccountStoreV3`만 device durable, shared cache 없음 | 사용자 결정 |
| 4. API/profile | private/public profile 분리, Data API exposed schema는 `api` 하나, read는 RLS-backed invoker surface, mutation은 explicit transactional RPC authorization boundary | S3 schema parity·S4 caller matrix 통과 |
| 5. Legacy V2 | 실제 account import 없이 irrecoverable default discard | 사용자 결정 |
| 6. Verification | runtime/domain의 `isVerified` 제거, frozen V2 codec에만 보존 | 사용자 결정 |
| 7. Test | client fixture + local backend + hosted race smoke의 3층 | S4 local backend harness 근거 완료, Gate 0 CI 계약 확정; A1 production gate·bundle별 hosted smoke 대기 |
| 8. Backend 운영 | 같은 repository의 `supabase/`, 김나현 primary·이도향 backup, 이도향 Supabase owner | hosted project/ref/Seoul region·owner/billing, backup 환경 S3/S4 재현·계획 범위/review/handoff 기준 기록 |
| 9. Distribution | P1 Core는 local development와 Ad Hoc only, TestFlight/App Store 금지 | 사용자 결정 |
| 10. Entitlement | `p1-adhoc-2026` 임시 campaign, 2026-12-31까지 유효, lifetime grant 금지 | 사용자 결정 |
| 11. A 분해 | A1 identity/account → A2 device V3 → A3 authenticated bootstrap | 사용자 결정 |

표의 `사용자 결정`은 이도향이 해당 입력을 확정했다는 뜻입니다. 세 core member의 구두 합의는 아래 합의 기록처럼 이도향의 확인에 근거하며, 개별 서면 승인이나 회의록이 있었다는 뜻은 아닙니다.

## 1. Supabase 채택과 capability spike

### 채택한 stack

S1–S4의 Gate 0 pass 기준을 충족했으므로 P1 stack을 다음과 같이 채택합니다.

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

### S1 Apple 의존 전 준비·실기기 기록 — PASS (2026-09-24)

- 환경·SDK: Xcode 26.6 (`17F113`), Apple Swift 6.3.3, iPhoneOS 26.5 SDK, minimum iOS 18과 S2에서 고정한 `supabase-swift` 2.54.1/revision `b118484ae0eb4a6b6ce1b216711d660baf6ec1aa`를 그대로 사용했습니다.
- 재현 proof: [`Spikes/S1NativeSignInWithApplePreparation`](../Spikes/S1NativeSignInWithApplePreparation/README.md). Production app을 수정하지 않는 Swift package와 standalone iOS host이며 host의 Bundle ID는 primary `io.github.spark-moyeoba.moyeoba`, entitlement는 `com.apple.developer.applesignin = Default`로 준비했습니다.
- Native exchange boundary: 32-byte secure random raw nonce, Apple request용 SHA-256 nonce, `AuthenticationServices.SignInWithAppleButton`, provider 전송 전 untrusted claim의 `iss`/`aud`/`exp`/nonce local consistency check, SDK `signInWithIdToken(provider: .apple, idToken:, nonce:)`까지 compile했습니다. Local claim read는 configuration 진단일 뿐 signature/identity authorization이 아니며 검증 authority는 Supabase Auth입니다.
- Session boundary: explicit service name의 SDK `KeychainLocalStorage`, `emitLocalSessionAsInitialSession`, `authStateChanges`의 initial-session/sign-in/token-refresh/sign-out mapping과 SDK current-session local logout을 compile했습니다. 만료된 initial session은 refresh 전 authenticated로 취급하지 않고 sign-in은 initial restore가 signed-out으로 끝난 뒤에만 엽니다. UI reducer는 logout 요청 즉시 signed-out으로 전이하되 provider signed-out settlement 전 새 sign-in을 막습니다. 이미 in-flight인 SDK refresh가 뒤늦게 session을 다시 저장/event emit하면 이를 authenticated로 공개하지 않고 local cleanup을 재요청합니다. Remote revoke 실패는 signed-out 상태를 되돌리지 않습니다.
- Privacy·configuration: project URL/publishable key는 commit하지 않고 Xcode scheme의 `MOYEBA_S1_SUPABASE_URL`, `MOYEBA_S1_SUPABASE_PUBLISHABLE_KEY`로만 주입합니다. Harness는 ID/access/refresh token, Apple subject/name/email 값을 표시·log·저장하지 않고 issuer/audience/expiry/nonce 일치 여부와 optional name/email 제공 여부만 boolean으로 표시합니다.
- Local result: deterministic nonce SHA-256/base64url, malformed/issuer/audience/expiry/nonce identity-claim negative, expired initial-session refresh fencing, sign-in entry와 late-refresh-after-logout cleanup disposition, session restore/current-session logout reducer와 HTTPS configuration test 14개가 Release에서 통과했습니다. 같은 source의 standalone host가 signing 없이 generic iOS arm64 Release에서 exit 0으로 build됐습니다. 실제 Keychain durable cleanup은 아래 실기기 relaunch 전까지 통과로 간주하지 않습니다.

Canonical local commands는 다음과 같습니다.

```sh
cd Spikes/S1NativeSignInWithApplePreparation

swift test \
  -c release \
  --scratch-path /tmp/moyeoba-s1-swiftpm-build

xcodebuild \
  -project S1NativeSignInWithApplePreparation.xcodeproj \
  -scheme S1NativeSignInWithApplePreparationHost \
  -destination 'generic/platform=iOS' \
  -configuration Release \
  -derivedDataPath /tmp/moyeoba-s1-host \
  -clonedSourcePackagesDirPath /tmp/moyeoba-s1-source-packages \
  CODE_SIGNING_ALLOWED=NO \
  build
```

2026-09-24 Apple Developer Portal에서 Apple Developer Program 개인 멤버십 활성화를 확인하고, `io.github.spark-moyeoba.moyeoba` explicit App ID를 등록했습니다. 등록 뒤 상세 화면에서 Sign In with Apple enabled 및 **primary App ID**를 재확인했습니다. 이는 Gate 0의 Apple Portal 확인만 충족하며 S1 실기기 PASS는 아닙니다.

같은 날 hosted Supabase `Moyeoba-backend` (`udrlqjqxhvxhocdyzijl`, Seoul `ap-northeast-2`)를 Free plan에서 재개했습니다. Auth → Sign In / Providers의 Apple provider가 enabled이고 Client IDs가 정확히 `io.github.spark-moyeoba.moyeoba`인 것을 확인했습니다. OAuth Secret Key는 비어 있으며 native-only S1에는 사용하지 않습니다. 이 설정 확인은 Apple/Supabase 왕복 성공을 증명하지 않습니다.

실기기 signing·provisioning과 S1 표의 최소 pass 기준은 아래처럼 완료됐습니다. 만료 session의 refresh 전 authenticated 금지, in-flight refresh 중 `.local` logout의 late-event fencing, 다른 기기 session 보존은 이 실행에서 재현하지 않았습니다. 이들은 local deterministic test와 A1의 controlled storage integration/실기기 검증에 이월합니다. Services ID, web redirect와 `.p8` client-secret flow는 이 native-only 경로에 추가하지 않습니다.

2026-09-24 signed generic iOS Debug build는 미통과입니다. `xcodebuild`의 일반 실행은 해당 Bundle ID의 development provisioning profile이 없어 exit 65였고, 초기 `-allowProvisioningUpdates` 재실행도 Xcode Accounts에 계정이 없어 exit 65였습니다. 초기 `xcrun devicectl list devices`는 `No devices found`를 반환했습니다. 이 실패를 S1 PASS로 기록하지 않습니다.

후속 확인에서 Xcode Apple Accounts에 이도향 계정과 개발팀이 표시되고 iPhone은 `devicectl`에서 available로 나타났습니다. 당시 generic iOS signed build는 team의 provisioned device가 없어 exit 65였고, `xcodebuild -showdestinations`는 iPhone을 **unpaired**로 표시했습니다. Xcode Devices and Simulators는 기기에서 페어링 안내를 완료하라고 표시했습니다.

같은 날 유선 연결 후 재확인에서도 `devicectl device info details`의 `pairingState`는 `unpaired`이며 `The device must be paired before it can be connected`가 반환됐습니다. Xcode Devices 창은 기기에서 페어링 안내를 완료하라는 대기 상태입니다. 유선 연결만으로 페어링이 완료된 것으로 판정하지 않습니다.

이후 같은 기기의 `pairingState: paired`, `ddiServicesAvailable: true`와 Xcode 실행 대상 표시를 확인했습니다. `xcodebuild`의 기기 대상 첫 실행은 개발팀에 기기가 등록되지 않아 exit 65였고, `-allowProvisioningDeviceRegistration -allowProvisioningUpdates`를 지정한 Debug 기기 빌드는 개발용 프로파일을 생성해 `BUILD SUCCEEDED`로 끝났습니다. 서명된 앱의 entitlement에는 `com.apple.developer.applesignin = Default`가 있으며 기기에 설치됐습니다. 설치 전 앱 목록에 같은 Bundle ID는 없었습니다.

Xcode GUI의 Run은 기존 Apple Development 인증서의 개인 키가 Keychain에 없다는 경고와 함께 인증서 폐기를 제안했고, 폐기는 실행하지 않았습니다. 이미 서명·설치된 앱은 개인(ignored `xcuserdata`) Scheme의 Supabase URL·publishable key를 읽어 `devicectl device process launch`로 실행했고, 기기 process 목록에서 S1 host를 확인했습니다. 이는 Apple system sheet, hosted session, Keychain restore 또는 logout의 성공 증거가 아닙니다.

이후 사용자 제공 실기기 화면에서 `Authenticated session active`, `Token preflight: issuer/audience/expiry/non...`, `Optional profile payload: name=yes, email=yes`를 확인했습니다. preflight 문구 끝은 화면에서 잘렸지만, S1 host의 코드상 issuer/audience/expiry/nonce 검사를 모두 통과해야 Supabase token 교환과 authenticated 전이가 가능합니다. 따라서 native Apple → hosted Supabase session 왕복은 확인했고, 이름·이메일 값과 token은 기록하지 않았습니다. 아이콘에서 앱을 직접 재실행하면 Scheme 환경변수가 전달되지 않아 `S1 configuration required`가 나옵니다. 동일 환경변수를 전달하며 `devicectl --terminate-existing`로 재시작한 뒤 프로세스 PID가 635에서 837로 바뀌었고, 사용자는 Apple 재로그인 없이 `Authenticated session active`를 다시 확인했습니다. 이는 저장된 세션의 재실행 복원 증거이며 만료 세션 refresh나 logout의 실기기 증거는 아직 아닙니다.

이후 사용자가 `Logout`을 누른 즉시 `Signed out`으로 바뀌는 것을 확인했습니다. 동일한 환경변수로 `devicectl --terminate-existing`를 다시 실행했고 PID는 838로 바뀌었습니다. 사용자가 잠시 기다린 뒤에도 `Signed out`을 확인해, 재실행 시 local session이 복원되지 않는 것을 확인했습니다. 이미 진행 중이던 refresh와의 race, 다른 기기 session 보존, 만료 session refresh는 이 실기기 실행에서 확인하지 않았습니다.

마지막으로 사용자가 동일한 실기기에서 Sign in with Apple을 다시 수행했고 `Authenticated session active`로 전이했습니다. Preflight는 표시됐지만 좁은 화면에서 전체 문구를 읽을 수 없었고, hosted session 성공 경로가 4개 local consistency check를 통과한 사실을 뒷받침합니다. 두 번째 authorization의 optional payload 존재 여부는 `name=yes, email=no`였으며 값은 기록하지 않았습니다. 이로써 S1 표의 native Apple → Supabase session, protected restore, 명시적 logout·재실행, 재로그인 기준을 충족합니다. 이는 Gate 0 전체 확정 또는 A production 착수 승인이 아닙니다.

2026-09-24 Release local test를 다시 실행했습니다. SwiftPM의 별도 sandbox 중첩과 네트워크가 없는 환경에서 기본 명령 및 새 scratch path 재시도는 실패했고, 기존에 pin된 local dependency checkout을 쓰는 아래 명령은 **14/14 통과**했습니다. 이 재실행은 위 실기기 증거와 분리합니다.

```sh
env CLANG_MODULE_CACHE_PATH=/private/tmp/moyeoba-s1-clang-cache \
  XDG_CACHE_HOME=/private/tmp/moyeoba-s1-xdg-cache \
  swift test --disable-sandbox --skip-update -c release \
  --scratch-path /private/tmp/moyeoba-s1-source-packages
```

### S2 실행 기록 — PASS (2026-08-27)

- 환경: Xcode 26.6 (`17F113`), Apple Swift 6.3.3, iPhoneOS 26.5 SDK, generic iOS arm64 Release, minimum iOS 18.
- SDK: [`supabase-swift` 2.54.1](https://github.com/supabase/supabase-swift/releases/tag/2.54.1)을 exact pin했고, resolved revision은 `b118484ae0eb4a6b6ce1b216711d660baf6ec1aa`입니다.
- 재현 proof: [`Spikes/S2SupabaseSDKCompatibility`](../Spikes/S2SupabaseSDKCompatibility/README.md). Proof target은 앱과 같은 Swift 6, default actor isolation `nonisolated`, complete strict concurrency와 approachable-concurrency feature를 사용합니다. 외부 package target에는 dependency가 선언한 build setting을 보존합니다.
- 구성 proof: `Supabase`와 `Auth`를 함께 import하고 SDK의 `KeychainLocalStorage`를 명시적 service name으로 주입했습니다. Client factory의 구성 입력은 project URL과 publishable client key뿐이며 server secret, `service_role` key, Apple private key나 실제 credential을 사용하거나 저장하지 않았습니다.
- 결과: 아래 명령이 exit 0과 `BUILD SUCCEEDED`로 완료됐고 secret scan에서도 credential은 발견되지 않았습니다.

```sh
xcodebuild \
  -scheme S2SupabaseSDKCompatibility \
  -destination 'generic/platform=iOS' \
  -configuration Release \
  -derivedDataPath /tmp/moyeoba-s2-derived-data-target-settings \
  -clonedSourcePackagesDirPath /tmp/moyeoba-s2-source-packages \
  CODE_SIGNING_ALLOWED=NO \
  build
```

대조 검증으로 앱의 Swift build setting을 command line에서 dependency 전체에 전역 override하면 SDK의 deprecated `Realtime` target에 strict-concurrency compile error가 발생했습니다. 이는 production Xcode integration과 다른 구성입니다. 따라서 이 override는 사용하지 않고, app target setting과 dependency-owned setting을 분리하는 위 명령을 canonical S2 proof로 고정합니다.

S2는 SDK compile·client configuration capability만 증명합니다. 실제 Supabase project 연결, Keychain write/restore, native SIWA session 생성과 logout은 실행하지 않았으며 S1의 실기기 proof가 소유합니다. 그러므로 S2 통과만으로 Supabase 채택이나 Gate 0 전체를 확정하지 않습니다.

### S3 실행 기록 — PASS (2026-08-27)

- CLI: 실행 시점 최신 stable [`Supabase CLI 2.116.0`](https://github.com/supabase/cli/releases/tag/v2.116.0)을 exact pin했습니다. macOS arm64 archive의 공식 SHA-256과 실제 값은 모두 `8b750455d7b02c989cec0c6c26599d28b0aefcbeedf20a315bb1d5215a185a83`이었습니다.
- Runtime: Colima 0.10.3, Docker client 29.7.2, Docker Engine 29.5.2, PostgreSQL image `17.6.1.165`.
- 재현 proof: [`Spikes/S3LocalBackendWorkflow`](../Spikes/S3LocalBackendWorkflow/README.md). Production endpoint나 P1 application migration을 만들지 않는 격리된 schema·seed marker와 pgTAP test입니다.
- Local config: `api.schemas = ["api"]`, `api.auto_expose_new_tables = false`, database major version 17로 parse·실행됐습니다.
- Local result: pinned CLI version check → database start → migration/seed reset → pgTAP → 두 번째 reset → pgTAP 순서가 exit 0으로 완료됐습니다. 두 test run 모두 `Files=1, Tests=6, Result: PASS`였고 각 reset에서 migration `20260827000100`과 `seed.sql` 재적용을 확인했습니다.
- Hosted target: project `Moyeoba-backend`, ref `udrlqjqxhvxhocdyzijl`, Northeast Asia (Seoul). 기존 exposed schema는 `public`, `graphql_public`이었고 `api` schema는 없었습니다.
- Hosted parity: 빈 `api` schema만 생성하고 Data API exposed schema를 `api` 하나로 저장했습니다. `public`·`graphql_public`은 해제했고 Automatically expose new tables도 비활성화했습니다. Dashboard reload 뒤 `api`만 checked인 `1 of 3 schemas exposed` 상태를 확인했으며, linked schema-only dump에서도 `CREATE SCHEMA IF NOT EXISTS "api"`를 확인했습니다. Spike의 `private.s3_workflow_probe` migration·seed data는 hosted project에 배포하지 않았습니다.

Canonical local command는 다음과 같습니다.

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S3LocalBackendWorkflow/run-local.sh
```

CLI binary, OAuth/access token, database credential, local `.temp/` link state와 실제 secret은 repository에 저장하지 않습니다. S3는 local workflow와 local/hosted exposed-schema parity만 증명하며 S4 authorization·transaction caller matrix를 대체하지 않습니다.

### S4 실행 기록 — PASS (2026-08-27)

- 환경: S3와 같은 exact Supabase CLI 2.116.0, Colima 0.10.3, Docker Engine 29.5.2, PostgreSQL major 17과 full local Auth/Data API stack을 사용했습니다.
- 재현 proof: [`Spikes/S4AuthorizationTransactionProof`](../Spikes/S4AuthorizationTransactionProof/README.md). Production endpoint나 P1 migration이 아닌 격리된 `private` base table, `api` invoker projection·privileged RPC, local Auth fixture와 test-only logical clock입니다.
- Database contract: RLS, view `security_invoker`, table/function grant, base-table DML denial, privileged function의 `SECURITY DEFINER` + `search_path = ''`, app role의 clock-control denial과 fixed initial clock을 pgTAP 27개로 확인했습니다. Reset 전후 두 실행이 모두 `Files=1, Tests=27, Result: PASS`였습니다.
- Actual caller matrix: service-only setup으로 무작위 local Auth user 3명을 만든 뒤 실제 `anon` key와 두 group에 속한 `authenticated` JWT caller를 사용했습니다. 자기 group complete projection read는 성공했고 `anon` read는 거부됐으며, 다른 group row는 빈 결과로 비노출됐습니다. `private` schema read/DML route, forged actor 추가 인자, 권한 밖 mutation과 `anon`/`authenticated` clock control은 모두 무변경 거부됐습니다.
- Concurrent transaction: 같은 group의 두 authenticated caller가 서로 다른 operation key로 RPC를 병렬 호출한 결과는 HTTP 200 하나와 unique violation HTTP 409 하나였습니다. 최종 reservation은 1개였고 선행 side-effect도 1개여서 losing transaction의 선행 insert가 함께 rollback됐음을 확인했습니다. 저장 actor와 operation key는 성공한 session에서 유도된 쌍과 일치했습니다.
- Deterministic time: service-only helper가 fixed logical time을 `2026-08-27T09:00:00Z`로 설정했고 같은 mutation transaction에서 `reservedAt`과 1시간 뒤 `expiresAt`이 결정적으로 생성됐습니다. `anon`과 `authenticated`에는 helper 실행 권한이 없고 실제 HTTP 호출도 거부됐습니다.
- Cleanup·secret: harness는 access token, API key, 생성 password와 database credential을 출력하거나 저장하지 않고 임시 파일 권한을 제한하며 종료 시 proof group과 local Auth user를 제거합니다. Canonical runner는 local stack start가 출력하는 development key도 폐기합니다. 이후 reset·pgTAP 재실행으로 clean reproducibility를 확인했습니다.

Canonical S4 command는 다음과 같습니다.

```sh
MOYEBA_SUPABASE_CLI=/absolute/path/to/supabase \
  Spikes/S4AuthorizationTransactionProof/run-local.sh
```

Disposable S4 schema·RPC를 hosted P1 project에 배포하는 것은 의도적으로 N/A입니다. S4의 Gate 0 질문은 provider의 authorization·transaction 표현력을 실제 local provider caller로 증명하는 것이고, hosted `api`-only parity는 S3에서 별도로 확인했습니다. Production migration이 생긴 뒤의 deployment identifier·parallel race·stale/mismatch smoke는 각 backend-coupled bundle의 (c)층과 F audit이 소유합니다.

### 2026-09-03 현재 changeset 재검토

- S1: repository에 포함된 proof에서 Release test 14/14와 unsigned generic iOS Release host build를 다시 실행해 통과했습니다. 이 2026-09-03 local 재검토는 Apple Portal/provider/실기기 검증을 대체하지 않았습니다. 후속 2026-09-24 실기기 결과는 위 S1 기록에 분리했습니다.
- S2: repository에 포함된 canonical generic iOS Release build를 다시 실행해 `BUILD SUCCEEDED`를 확인했습니다.
- S3/S4: shell syntax, pinned CLI version guard, `api`-only config, PostgreSQL 17 설정과 migration/test/harness 구성을 static verification했습니다. 현재 PATH에는 exact Supabase CLI 2.116.0이 없고 Docker client가 engine에 연결되지 않아 local stack을 새로 실행하지 않았습니다. 따라서 2026-08-27의 PASS는 당시 실행 provenance로만 유지하며, 이번 재검토를 새 PASS나 production Backend Gate 통과로 기록하지 않습니다.
- `Spikes/S1NativeSignInWithApplePreparation`부터 `Spikes/S4AuthorizationTransactionProof`까지의 proof와 README는 이 Gate 0 changeset에 포함합니다. CLI binary, credential, ignored `.temp/`·`.branches/` state는 포함하지 않습니다.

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

`supabase-swift`의 protected session persistence를 사용합니다. **A1**은 저장된 initial session 관찰, 기본 sign-in/sign-out, provider SDK의 current-session `.local` 제거와 signed-out↔authenticated account shell 전이를 소유합니다. 만료된 initial session은 nonexpired refresh 전 account RPC나 shell을 열지 않습니다. **A3**는 A1이 관찰한 restored/current session을 이용한 online shared-runtime bootstrap, expired/revoked 처리, in-memory shared projection 폐기, account switch와 fresh projection + device state composition 뒤 runtime activation을 완결합니다. A1 logout은 다른 기기 session을 account-wide revoke하지 않고 즉시 signed-out까지 독립적으로 끝나며 A3 이후 shared runtime cleanup이 같은 전이에 결합됩니다.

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
| active window | `2026-09-24T00:00:00+09:00`부터 `2027-01-01T00:00:00+09:00` 직전까지. 실제 grant 발급은 A1 backend 배포·campaign 활성화 뒤 시작 |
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

S1–S4와 A1–A3의 현재 acceptance 범위를 기준으로 다음 **계획 범위**를 사용합니다. 이는 마감일이나 개인별 공수 약속이 아니며, 선행 gate와 PR 대기 시간을 제외한 묶음별 경과 업무일 추정입니다. 각 묶음 착수 때 담당자가 범위를 다시 추정할 수 있고, 결과 계약이나 의존 순서를 바꾸지 않는 일정 조정은 Gate 0 재개정 사유가 아닙니다.

| 묶음 | 계획 범위 | 포함한 큰 작업 |
|---|---:|---|
| A1 | 12–18 업무일 | native auth/account reconcile·promotion, account shell, 첫 backend migration·contract gate |
| A2 | 8–12 업무일 | account-keyed V3, V2 default discard, canonical golden·crash recovery |
| A3 | 10–16 업무일 | online projection·freshness, device composition, logout/account switch·failure 검증 |

Backend review는 김나현이 각 backend 변경 PR의 준비 시점에 가능한 시간을 알려주는 비동기 방식이며, **준비 뒤 약 2업무일 내 첫 review**를 계획 기준으로 둡니다. 이는 보장된 SLA가 아닙니다. 그 시점에 참여할 수 없거나 순차 경로가 2업무일 이상 밀릴 전망이면 이도향 backup과 일정을 재조정합니다. Backup은 최신 source commit, migration 목록, exact local reset/test 결과, hosted project/deployment·applied migration identifier, 남은 blocker를 인수합니다. Secret은 handoff 기록에 넣지 않습니다. A1 첫 production migration·hosted deploy가 생긴 뒤의 실제 recovery 재현과 remote Backend Gate provenance는 A1 merge 조건으로 남기며 Gate 0의 S3/S4 disposable proof를 production 배포로 취급하지 않습니다.

2026-09-24 backup 환경 재현: 기존 Colima default VM의 Docker Engine `29.5.2`를 시작했습니다. 공식 Supabase CLI `2.116.0` macOS arm64 archive를 다시 받아 SHA-256 `8b750455d7b02c989cec0c6c26599d28b0aefcbeedf20a315bb1d5215a185a83`가 앞선 공식 release 검증 기록과 일치함을 확인했고, 임시 위치에서 CLI 버전 `2.116.0`을 확인했습니다. `MOYEBA_SUPABASE_CLI=/private/tmp/moyeoba-supabase-cli-2.116.0/supabase Spikes/S3LocalBackendWorkflow/run-local.sh`는 두 차례 reset 각각의 DB test 6/6 PASS, S4의 동일 형식 `run-local.sh`는 두 차례 DB test 각각 27/27 PASS와 HTTP caller matrix PASS로 종료됐습니다. 각 spike의 `stop-local.sh`는 exit 0으로 격리 stack을 삭제했고 Colima VM도 다시 종료했습니다. 이는 local backup 절차 재현이며 hosted deploy/recovery나 김나현 primary의 handoff 합의 완료 증거가 아닙니다.

## 7. 테스트 전략

| 층 | 범위 | 실행 위치 |
|---|---|---|
| (a) client contract | transport/DTO/error fixture, response ordering, mapping·composition failure | `MoyeobaTests`, network 없는 deterministic fake |
| (b) backend contract | schema/RLS/function grant, Data API caller, forged actor, privacy negative, transaction·constraint·idempotency | local Supabase/PostgreSQL + Data API backend test |
| (c) deployment smoke | real provider configuration, parallel race, stale-confirm, migration/deployment mismatch | hosted Seoul P1 project |

Fake transport는 (a)층 fixture이며 (b)·(c)를 대체하지 않습니다. 각 bundle은 계약에 영향을 주는 층만 실행하고 적용되지 않는 층은 이유와 함께 N/A로 기록하며, F가 전체 3층과 N/A 근거를 audit합니다. Exact test command, CLI/SDK version, schema migration version, seed/reset 결과와 hosted deployment identifier는 spike에서 실제 실행한 값만 기록합니다. S1의 Apple system sheet를 포함한 실계정 E2E는 실기기 검증으로 남기고, 실행하지 않은 결과를 자동 테스트 통과로 기록하지 않습니다.

### Backend Gate CI 결정

- Gate 0은 S3/S4 근거에서 **검증 계약**만 고정합니다. actual production root/runner path, repository-root exact command와 원격 성공 run은 production migration이 처음 생기는 A1에서만 확정·실행할 수 있으므로 아래 A1 merge condition이 소유합니다.
- Workflow/check: 별도 Linux **Backend Gate** workflow와 `backend-contract` job. 첫 실제 backend migration·test를 도입하는 A1 PR이 `.github/workflows/backend-gate.yml`을 함께 만들며, Gate 0에서 사용되지 않는 빈 workflow는 선적재하지 않습니다.
- Trigger: `main` 대상 모든 pull request와 `workflow_dispatch`. Required check 누락을 피하기 위해 workflow-level path filter를 두지 않습니다.
- Environment: Ubuntu runner + Docker-compatible runtime + PostgreSQL 17 stack, exact Supabase CLI `2.116.0`, `curl`과 `jq`.
- Command sequence contract: pinned-version 확인 → isolated local stack start → production migration/seed reset → `supabase test db` → authenticated JWT Data API caller matrix → 두 번째 reset/DB test → isolated stack cleanup. 실패·취소 때도 cleanup을 수행하며 secret/token을 log나 artifact에 남기지 않습니다.
- CI outage substitute: Actions 사용 불가 기간에는 A1에서 확정한 같은 exact command와 version을 local에서 실행하고 OS, CLI version, migration commit과 결과를 해당 PR 또는 임시 recovery 기록에 `local-preverified`로 남깁니다. 이는 복구 뒤 remote Backend Gate 통과를 대체하지 않습니다.
- Required/provenance: workflow가 `main`에서 remote green으로 검증된 뒤 branch protection의 required check로 승격합니다. 그 전이나 설정상 required 지정이 불가능한 경우에도 A1의 첫 backend 도입 PR부터 이후 backend-coupled PR은 성공 run URL을 PR에 기록하고 누락·실패 상태로 merge하지 않습니다.

S3/S4의 canonical commands는 provider capability proof이며 production root의 exact command가 아닙니다. 예상 production 명령을 Gate 0 성공 기록으로 취급하지 않습니다.

## 8. A executable decomposition

A production 개발은 아래 A1 production entry gate가 닫힌 뒤 시작합니다. 그 뒤 A1과 A2의 독립 영역을 병렬 준비할 수 있지만 merge와 production integration은 **A1 → A2 → A3** 순서입니다. B와 M은 A3 merge 뒤에만 시작합니다.

| Bundle | Branch | 책임 | 안전한 종료 상태와 acceptance |
|---|---|---|---|
| A1 — Identity/account foundation | `feat/account-foundation` | pinned Supabase SDK의 protected session persistence·initial session 관찰, native SIWA, 기본 sign-in/sign-out, account find-or-provision·promotion reconcile과 display-name completion, private/public account DTO | Private account read/reconcile 성공 뒤 아래 persistent authenticated shell을 공개하되 shared runtime root는 열지 않음. SDK logout은 즉시 signed-out. Offline shell은 stale profile 대신 연결 안내+logout만 제공. SIWA name/stored-name completion, provider negative, duplicate provisioning, 매-bootstrap promotion idempotency 통과 |
| A2 — Device account V3 | `feat/device-account-v3` | `DeviceAccountStoreV3`, account isolation, V2 quarantine/default discard, `isVerified` 제거, V2/V3 golden·recovery | A1 AccountID에 귀속된 device state를 만들고 server projection 전에는 runtime root를 열지 않음. Crash point, cross-account 미노출, canonical golden 통과 |
| A3 — Authenticated bootstrap | `feat/authenticated-bootstrap` | restored/current session의 online shared-runtime bootstrap, expired/revoked 처리, in-memory projection 폐기와 account switch, complete projection·freshness proof·serialized device composition, single committed runtime source와 observable revision | Fresh projection과 matching Schedule의 합성 성공 때만 shell의 shared runtime을 활성화. Older response 차단, logout cleanup/offline/revoked/mapping failure/account switch와 Release auth-bypass 무효화 통과 |

**A1 authenticated shell은 A3 이후에도 유지되는 account-level production surface이며 runtime root나 placeholder가 아닙니다.** Signed-out에서는 로그인 화면을, authenticated session과 private account read/reconcile 성공 뒤에는 실제 display name, effective entitlement, logout과 Profile/account navigation을 제공합니다. Network가 없으면 stale private profile/shared state를 열지 않고 같은 shell 안에서 `인터넷 연결이 필요합니다`와 logout만 제공합니다. Shared group/Event 영역과 device Schedule이 필요한 product 영역은 demo data나 fake success로 채우지 않고 gated 상태로 둡니다. A3는 이 shell을 제거하거나 교체하지 않고 fresh complete projection + matching `DeviceAccountStoreV3` composition 성공 시 해당 shared runtime 영역만 활성화합니다.

A1의 DTO, auth/account state, private/member profile, production migration 방향, 3층 test matrix와 branch 내부 task 경계는 [P1 A1 구현 준비 계약](P1_A1_IMPLEMENTATION_PREP.md)에 내렸습니다. 이 준비 문서는 아래 production entry gate를 대신하거나 branch 생성을 승인하지 않습니다.

A2는 `AccountID = UUID` 계약만 사용하므로 entry gate 뒤 A1과 일부 병렬 개발할 수 있지만, production wiring과 merge는 A1 뒤에 수행합니다. 각 branch는 후속 코드를 위한 빈 protocol이나 임시 mock 화면을 남기지 않습니다. **A1은 authenticated account bootstrap/reconcile과 shell을, A3는 shared-runtime bootstrap과 runtime-root 공개를 소유합니다.** 이 상태들은 같은 최종 auth/bootstrap state machine을 단계적으로 완성합니다.

## Gate 0 자체 종료 조건

다음 provider·architecture·운영 결정은 2026-09-24에 확정했습니다. Gate 0 종료만으로 A1 production code를 시작하지 않습니다.

1. Apple Developer Portal에서 `io.github.spark-moyeoba.moyeoba` 등록 가능 여부와 SIWA capability를 확인
2. Supabase organization/project와 Seoul region 생성, owner·billing·deployment identifier 기록
3. S1–S4를 실제 실행하고 명령·환경·결과·blocker 없음 기록
4. Supabase Swift exact stable version과 protected credential storage 선택 기록
5. S3/S4 근거로 Backend Gate의 exact Supabase CLI version, runner/runtime 구성요소, migration/seed/reset·deterministic-time·caller-matrix 순서, secret/cleanup과 local-substitute/remote-provenance 계약 기록
6. 위 A1–A3 업무일 계획 범위, backend 첫 review 기준과 primary→backup handoff 조건 기록
7. P1 계획의 authority/V2/profile/dependency supersede 항목을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 추가
8. 아래 세 core member 구두 합의 기록과 기록 날짜 확인

Secret이나 실제 개인 정보는 이 문서와 합의 기록에 남기지 않습니다. 이 문서는 PR URL을 기록하고 최종 merge SHA는 위 PR의 `mergeCommit` metadata로 확인합니다.

### 세 core member 합의 기록

- 기록 날짜: **2026-09-24 (Asia/Seoul)**. 구두 합의가 실제로 이뤄진 날짜는 별도로 확인되지 않아 기록 날짜를 합의 일자로 바꾸어 쓰지 않습니다.
- 근거: 이도향이 김나현·정보라를 포함한 세 core member의 P1 Gate 0 결정에 구두 합의했다고 확인했습니다. 독립적인 서면 승인이나 회의록은 수집하지 않았습니다.
- 후속 운영 입력: 이도향은 방법·절차를 유동적으로 정하도록 승인했고, 위 업무일 범위·review·handoff 기준을 초기 계획값으로 채택했습니다. 실제 착수 시 담당자가 조정할 수 있습니다.
- P0.4 기존 제품 UI 소규모 수정은 Gate 0 합의의 선행조건이 아닙니다. 회의 후 범위를 정하고 Gate 0 뒤 다음 단계 전에 처리합니다.

변경 대상·before/after·검증 범위가 아직 정해지지 않은 P0.4 UI 수정은 S1–S4 검증 결과나 Gate 0 결정 내용으로 간주하지 않습니다.

## A1 production entry gate

Gate 0을 먼저 닫아도 다음 선행조건을 모두 충족하기 전에는 A1 production branch를 시작하지 않습니다.

1. 위 Gate 0 자체 종료 조건 완료
2. [P0.3 release gate](P0_3_RELEASE_GATE.md)의 actual sign-off 완료
3. [P0.4 release gate](P0_4_RELEASE_GATE.md)의 code queue 원격 gate와 final actual-main full 완료 기록 확인
4. P0.4 internal pre-validation handoff와 P1 반영안에 대한 세 core member 합의 기록
5. 선행 문서와 CI outage cleanup이 merge된 최신 `main`으로 P1 문서를 rebase하고 local link 정합 확인
6. Gate 0 supersede를 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 기록한 뒤 root [AGENTS.md](../AGENTS.md)의 durable authority/runtime contract와 active bundle cache를 P1 기준으로 갱신하고, plan·decision·working contract 사이에 충돌이 없음을 확인

이 entry gate가 닫힌 뒤에만 최신 `main`에서 `feat/account-foundation`을 만들고 A1 production code를 시작합니다.

## A1 merge condition — production Backend Gate

다음 항목은 Gate 0이나 A1 branch 생성 조건이 아니라 **A1 merge 조건**입니다.

1. 첫 production migration과 함께 root `supabase/`, canonical runner의 actual repository path와 exact local command, `.github/workflows/backend-gate.yml`의 `backend-contract` job을 한 A1 changeset에 포함
2. Gate 0에서 고정한 CLI/runtime/순서/secret·cleanup 계약을 production root에 적용하고, 같은 exact command의 local green 결과를 A1 PR provenance에 기록
3. A1 commit을 대상으로 원격 Backend Gate가 green인 run URL과 commit SHA를 기록. Actions 장애 중 `local-preverified`는 merge 승인이 아니며 복구 뒤 remote green 전에는 A1을 merge하지 않음

위 책임 경계와 결과 계약에 대한 broad architecture review는 Gate 0에서 닫았습니다. 다음 단계는 P0.3 actual VoiceOver sign-off, P0.4 handoff·후속 UI 범위 정리와 A1 production entry 준비입니다. Spike가 전제를 반증하거나 새 architecture-contract 충돌이 발견되지 않는 한 provider-specific 세부사항은 해당 sub-bundle의 targeted implementation review에서 해결합니다.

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
