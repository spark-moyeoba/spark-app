# Moyeoba P1 구현 계획 — 실제 multi-user 제품 검증 (제안)

> **상태: 세 core member 합의 전 제안 초안입니다.** P1 범위는 [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11에 따라 P0.4(UI/UX Polish)와 실제 사용자 검증 후 확정하며, 이 문서는 그 논의의 기준안입니다. 2026-08-21 승인 보류 리뷰의 blocking finding 11건을 반영해 개정했습니다. 합의 시 이 안내를 제거하고 확정 계획으로 전환합니다.

이 문서는 P0.4 이후 P1의 목표, 실행 순서와 완료 기준을 정의합니다. P1은 기능을 넓게 추가하는 단계가 아니라 **"서로 다른 실제 사용자가 같은 그룹에서 시간을 공유하고 자동으로 일정을 조율할 수 있는가"**라는 핵심 가설을 가장 얇은 수직 경로로 검증하는 단계입니다.

- 제품 방향과 판단 기준: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md)
- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 완료된 P0.3 baseline: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md)
- P0.3 잔여 sign-off: [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md)
- 선행 단계 P0.4 계획: [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)
- CI 사용량 소진 기간 임시 운영: [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md) (복구 시 폐기)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

이 계획은 구체적인 Swift 파일 수나 type 배치를 고정하지 않습니다. 필요한 abstraction은 실제 사용처가 생기는 묶음에서 도입합니다.

> 개정 이력: 2026-08-20 초안 작성(코드베이스 전수 감사, 세 순서 대안 비교, 계약·완결성 검증 2회, 팀 리뷰 2회 반영). 같은 날 CI 2-workflow 개편과 `637f3e1` full run 결과 반영. 2026-08-21 임시 CI 운영 규율 추가 후, 승인 보류 리뷰(blocking 11건)을 세 차례 반영 — Event 전체 command와 D1/D2 gating, 동시 join 의미 유지, confirm hard-constraint, private/public profile과 A의 V3, fail-closed auth/cache 상태표, live catalog, executable idempotency·projection 계약, fresh busy read-set·durable publish repair, membership 이탈 제외, backend 검증 3층·운영 provenance를 확정. UI/UX Polish는 P0.4로 분리하고 임시 CI 규율은 CI_OUTAGE_LEDGER로 이관했으며 문서 merge 순서는 ledger → P0.4 → P1입니다.

## P1 완료 판정 (한 문장)

> **서로 다른 두 실제 계정이 같은 그룹에 가입하고 각자의 busy 정보를 공유한 뒤, session owner가 계산한 추천으로 일정을 확정하면, 양쪽 기기에서 동일한 확정 Event와 participation 상태를 확인할 수 있다.**

추천 계산은 session owner(creator)의 기기에서 수행됩니다 — 이는 현행 owner-only 세션 계약과 일치하며, 다른 구성원의 조율 화면 참여는 P1 범위가 아닙니다. Universal link, push, Calendar 고도화, 정기 모임, OCR은 이 가설 검증에 필수적이지 않으므로 P1.x로 미룹니다.

## 시작 전 선행 단계 (P1 밖)

1. **P0.3 잔여 sign-off** ([P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md) "남은 최종 gate"): `637f3e1` 대상 full run의 UI test 2건 실패 중 **첫 건은 test 준비 상태 판정 결함으로 확정**되었고 **둘째 건은 동일 계열로 추정**됩니다(재발 시 확정할 진단 보강 포함). 두 자리 모두 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 수정합니다. Actions 사용량 소진 기간의 동일 사양 local full clean gate 기록은 **sign-off 완료가 아니라 잠정 계속(provisional continuation) 판정**이며, 원격 Xcode Gate `full` 재실행 전까지 P0.3 완료를 선언하지 않습니다. 실제 VoiceOver 수동 확인은 Actions 소진과 무관한 별도 보류 항목입니다. 이 기간의 운영 규율과 검증 provenance는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다.
2. **P0.4 — UI/UX Polish + 사용자 검증**: 범위·순서·완료 기준은 [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)가 소유합니다. P0.4의 실제 사용자 검증 결과를 A~F별 `관찰 근거 / 유지·변경·연기 / 미검증 / Gate 0 질문 / owner` 결정표로 반영하고 세 core member가 합의하기 전에는 Gate 0을 닫지 않습니다.

두 선행 단계는 잠정 계속 판정 뒤 **병렬로 진행할 수 있으며**, P0.3 actual sign-off와 P0.4 완료·handoff가 모두 끝난 뒤에만 Gate 0을 닫습니다.

## 계획 전제와 원칙

- **V3는 A에서 두 독립 envelope로 도입합니다.** `DeviceAccountStoreV3`(account별 Schedule + logout/pending-operation metadata)와 `ServerProjectionCacheV3`(private account projection + shared users/groups/events 등)를 물리적으로 분리해 독립 decode·atomic replace·corruption domain을 가집니다. Cache purge/corruption은 device store bytes에 닿지 않고, device store corruption은 Schedule을 자동 삭제하지 않는 recovery로 갑니다. V2 mapping은 **codec decode 경계**에서 보존된 V2 DTO를 거쳐 수행하며, durable 전환은 persistence coordinator의 idempotent state machine이 소유합니다. 같은 `migrationID + sourceV2Digest`를 가진 두 V3 generation을 staging에 각각 atomic write·readback decode하고 두 envelope를 compose·전체 invariant 검증한 뒤, 두 generation을 가리키는 작은 activation manifest를 마지막에 atomic replace하는 것을 유일한 commit point로 삼습니다. Activation 전 crash는 남아 있는 V2를 사용해 staging을 폐기·재시도하고, activation 후에는 같은 migrationID의 두 generation만 열며 한쪽 누락·손상 시 V2와 혼합하거나 rollback하지 않고 해당 store recovery로 갑니다. V2 제거는 activation 뒤 best effort cleanup입니다. V1 이하는 기존 `unsupportedVersion`을 유지하고, V2 codec·golden은 과거 fixture로 보존하며 manifest와 두 V3 envelope의 canonical encode·golden을 A에서 고정합니다. → [AGENTS.md](../AGENTS.md) wire 경계 계약
- **Local persistence schema(V2/V3)와 backend API wire 계약은 별개입니다.** V2/V3 canonical encode는 byte-강제 로컬 계약이며 network 전송 계약으로 재사용하지 않습니다. API DTO는 별도로 정의합니다.
- **Authority 전환**: 공유 상태(users, groups, membership, events, participation, sessions, 타인 busy interval)는 **server authoritative**, 기기 상태(auth credential, UI state, Calendar 권한, local cache, offline 표시)는 device 소관입니다. 개인 Schedule **원문은 device-only**로 유지하고 서버에는 파생 busy projection만 보냅니다(P0.2 privacy 계약 유지). 로그아웃해도 Schedule은 `DeviceAccountStoreV3`에 account별로 격리 보존하고 signed-out·다른 account에서는 절대 노출하지 않으며, 명시적 "계정 데이터 삭제"에서만 제거합니다. P1 auth는 account당 active device session 1개만 허용해 동일 account의 동시 Schedule authoring을 막고, 새 device 로그인은 이전 session family를 revoke합니다. Raw Schedule transfer·merge는 P1.x로 제외합니다. 이는 기존 "production durable state는 app snapshot 하나가 authoritative" 결정([DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §8·§10, [AGENTS.md](../AGENTS.md))의 명시적 supersede이며 Gate 0에 기록합니다.
- **서버측 SchedulingEngine(추천 순위 계산)은 만들지 않습니다.** Top-3 ranking은 클라이언트 engine이 계속 수행합니다. 단, **confirm 시점의 hard constraint 검증은 서버의 필수 책임입니다**: 서버가 세션과 role에서 required set을 직접 파생해 candidate와 해당 참가자들의 현재 busy 충돌을 검사합니다(D 참조). 이는 순위 재계산이 아니라 확정 invariant 검증입니다.
- **snapshot blob LWW sync는 만들지 않습니다.** membership·participation·session·Event 전이는 server command, 참가자별 busy interval은 단일 작성자 record + revision입니다.
- Identity는 **Apple subject → 서버 mapping → 내부 UUID**로 유지합니다. Apple identifier를 domain identity로 만들지 않으므로 `GroupMember.userID`, `Event.creatorID`, participation 등 기존 UUID 계약은 변하지 않습니다. Apple subject는 서버 내부 값이며 group/member API 응답에 노출하지 않습니다.
- placeholder 금지, 미래 필드 선적재 금지, 필요 전 abstraction 금지 원칙은 P0과 동일하게 적용합니다. → [WORKFLOW.md](WORKFLOW.md)

## Gate 0 — A 착수 전 필수 결정 (세 core member 합의)

A 자체가 서버를 요구하므로 다음이 결정되기 전에는 A를 시작하지 않습니다.

1. **Backend stack**: 관리형 BaaS vs CloudKit vs 자체 서버. 기준: 3인 팀 운영 부담, Sign in with Apple 통합, per-operation command(동시 참여 중재·confirm transaction) 표현력, 서버측 권한 검증 가능성, Gate 0 item 7의 검증 3층을 실행할 수 있는가, **클라이언트 SDK 도입 여부**(도입 시 "외부 dependency 없음" 결정의 supersede 기록 필요).
2. **Auth/session 방식**: SIWA 단독 vs 병행. **Apple Developer Program 등록, signing team, SIWA capability, Bundle ID 최종 확정**이 선행 조건. Apple identity token은 JWK rotation 대응 서명과 `iss/aud/exp/nonce/sub`를 검증하고 login attempt nonce는 5분 안에 한 번만 소비합니다. App access token은 최대 15분, refresh token family는 최대 30일이며 매 refresh마다 rotation하고 reuse 감지·logout 시 family 전체를 revoke합니다. P1은 account당 active device session family 1개만 허용합니다. 새 device login transaction은 account의 monotonic `authoringEpoch` 증가, 이전 family revoke, 새 active family 설정을 원자 수행합니다. Access token에는 `sessionFamilyID + authoringEpoch`을 bind하고 서버는 **모든 authenticated read/write마다** 현재 account의 active family·epoch와 대조해, 새 login 뒤 아직 만료되지 않은 이전 access token도 즉시 typed `sessionRevoked`로 거부합니다. 유일한 좁은 예외는 revocation-only credential로 호출하는 exact logout retry/status입니다. 이 endpoint는 해당 account/family/operation의 cryptographic proof만 받아 active family면 revoke하고 이미 inactive·revoked·expired면 terminal success만 반환하며, account data read나 다른 mutation은 허용하지 않습니다. 클라이언트는 일반 endpoint의 `sessionRevoked`를 A 상태표의 revoked 전이로 처리합니다. Refresh credential은 `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`로 저장합니다. Apple `sub` unique constraint 기반 **idempotent provisioning**으로 재시도·중복 가입을 막고, 최초 authorization의 name/email이 없거나 응답이 유실돼도 동일 `sub` flow를 재개합니다. 최초 name/email payload는 identity 증거로 신뢰하지 않고 nil 재시도는 기존 값을 덮어쓰지 않습니다. 저장된 display name이 없으면 onboarding에서 보완하고 private email은 V3에서 optional로 허용합니다. 각 claim·lifecycle·single-session revocation·Keychain 저장/삭제 실패를 negative/retry backend·client test로 고정합니다.
3. **Authority supersede**: 위 "계획 전제" 절의 server/device authority, 두 V3 corruption domain과 account-scoped Schedule 보존 규칙을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 기록. Server projection replace·logout cache purge·cache corruption recovery는 device store를 열거나 쓰지 않으며, account mismatch에서는 해당 Schedule을 잠근 채 올바른 account session에서만 다시 엽니다. Device store corruption은 cache refetch로 성공 처리하지 않고 별도 recovery를 표시합니다.
4. **API·profile 계약**:
   - **Profile privacy 분리**: private authenticated account profile(본인 optional email 등)과 public member summary(표시 이름·role 수준)를 분리하고, **group/member API 응답에 email과 Apple subject를 금지**합니다. 현행 `UserProfile`은 email이 필수이고 V2가 모든 사용자의 email을 저장하므로, member summary 기반 cache shape는 A의 **V3 도입 사유**입니다.
   - 로컬 `users` 구성: **`{currentUser} ∪ 소속 그룹 전체 member 합집합`**. currentUser를 항상 포함해야 그룹 0개 로그인 직후에도 catalog invariant(currentUser ∈ users)가 성립합니다.
   - **Mutation 공통 계약**: key scope는 `account + operation`이고 client는 terminal 결과 또는 authoritative reconciliation까지 operation key를 durable하게 유지합니다. 서버는 idempotency record를 최소 7일 보존하고, same key/same request digest는 같은 terminal 결과를 replay하며 same key/different digest는 typed `idempotencyConflict`로 거부합니다. 인증·rate-limit·transport 단계처럼 command claim 전에 끝난 실패는 nonterminal/no record이고, authenticated key claim 뒤의 success와 typed domain reject는 모두 terminal record입니다. Reject는 domain mutation 0회와 terminal error record 1회를 같은 transaction에 commit하며, 수정·stale 재계산 뒤 재시도는 새 operation key를 사용합니다. 보존 기간을 넘긴 ambiguous operation은 새 mutation 전에 authoritative read로 결과를 reconcile합니다. **wire에는 `actingUserID`를 두지 않습니다** — actor는 서버가 session에서만 유도하며, 현행 repository의 actingUserID 인자는 network 경계에서 소멸합니다.
   - **Projection/cache 적용 계약**: account-scoped server projection은 비교 가능한 monotonic `serverProjectionRevision`과 complete envelope를 필수로 가집니다(ETag는 conditional fetch/equality에만 보조 사용). `ServerProjectionCacheV3`에 last-applied revision을, `DeviceAccountStoreV3`의 concrete operation record에 unresolved operation identity와 필요한 terminal causal tombstone을 durable하게 저장합니다. Record shape는 `accountID + operationID + namespace + requestDigest + authoringEpoch + localGeneration + state`이고 state cases는 A에서 실제 사용하는 `pending / outcomeUnknown / acknowledged`로 고정합니다. 같은 store는 record 교체·정리 뒤에도 유지되는 `operationGenerationHighWatermark(accountID, namespace, authoringEpoch)`를 저장하며, A의 logout cleanup이 이 shape·states·high-watermark allocation을 실제로 먼저 사용하고 B/C가 그대로 재사용합니다. Allocation은 high-watermark 증가와 operation record write를 한 device-store transaction으로 수행합니다. Older projection response는 폐기하고 equal은 no-op입니다. Newer response는 server projection 자체를 mapping·검증한 뒤 serialized composition coordinator에서 matching device-store revision을 잡아 `AppDomainSnapshot` candidate를 구성·전체 invariant 검증하고, 성공한 candidate에 한해서만 **server cache envelope를** 1회 atomic replace합니다. Replace 완료 뒤 device-store revision이 같으면 candidate를 UI에 한 번 publish하고, 달라졌으면 최신 Schedule로 다시 compose·검증한 root만 publish합니다. Partial command response는 cache에 직접 적용하지 않고 complete projection fetch를 유도합니다. Server mapping·projection invariant·cache disk replace 실패는 memory/root/local revision을 바꾸지 않고 `remoteCommitted/cacheStale`로 분류합니다. Cache replace 전후의 device-store read/decode·Schedule composition 실패는 runtime root를 publish하지 않고 `deviceStoreRecovery`로 분류하며, 이미 교체된 server cache는 그대로 둘 수 있지만 authoritative refetch를 Schedule 복구로 사용하지 않습니다. Response 전 timeout·cancel은 commit 여부를 단정하지 않고 `outcomeUnknown/cacheStale`로 분류합니다. Cache-stale 두 상태는 같은 operation identity의 status/retry 또는 authoritative refetch로 수렴하며 일반 command failure로 재전송하지 않습니다. Process restart에도 operation identity를 재사용하고 confirm 재시도는 같은 Event를 반환합니다.
   - **Consistency envelope**: cache에 포함하는 그룹은 "그룹 + 전체 membership + member summary"를 하나의 일관성 단위로 받습니다. `AppDomainSnapshot`의 closed-world invariant는 완화하지 않습니다.
   - **Apple Calendar trust boundary**: Apple Calendar busy는 P0.2처럼 device-side candidate **hard feasibility와 ranking**에 반영하고 availability override도 같은 engine 의미를 유지합니다. 다만 Calendar busy는 서버에 전송·저장하지 않으므로 server confirm이 보안상 강제하는 hard constraint는 published Schedule busy에 한정합니다. 조작 client의 Calendar conflict를 서버가 독립 검증하지 못하는 점은 P1의 의도된 privacy/trust-boundary 제한이며 Gate 0과 README known limitation에 기록합니다. 이를 허용하지 않기로 합의하면 C 착수 전에 별도 동의·coverage·revision을 갖춘 Calendar busy publish로 범위를 명시적으로 확장해야 합니다.
5. **P0 demo snapshot 폐기 정책**: 실제 인증 최초 진입 시 기존 demo snapshot은 승계하지 않고 폐기하며, provision된 현재 사용자로 빈 authenticated cache를 생성합니다. demo root는 ID가 얽힌 closed graph라 부분 치환이 불가능하고 배포 전 prototype 데이터의 migration은 가치가 없습니다. **적용 범위는 production 최초 로그인 경로에 한정**하며, UI test harness와 unit test의 demo fixture는 유지합니다.
6. **`isVerified` 의미론**: P1에서 `isVerified`는 "서버 인증(provisioning) 완료"를 뜻하고 학교 소속 인증은 범위 밖입니다. 현행 "학교 이메일 인증됨" 표시 문구(ProfileTab)도 A에서 함께 수정합니다.
7. **테스트 전략 3층 확정**: (a) client transport/DTO/error fixture test(결정적, 네트워크 없음), (b) backend provider·authz negative·DB transaction test, (c) 배포 환경에서의 실제 병렬 race·stale-confirm smoke test. 각 층의 실행 위치와 기록 방식을 stack 선택과 함께 확정합니다.
8. **Backend 운영·검증 provenance**: backend source repository와 owner, schema migration 도구·version·rollback 책임, ephemeral local/CI DB 또는 emulator의 seed/reset, deterministic clock, secret·JWK test fixture 관리, 실제 test command·CI workflow, deploy environment와 deployment identifier를 Gate 0 산출물로 고정합니다. 실제 credential·invite code·email은 source, fixture와 log에 남기지 않습니다.

## 묶음 구조와 hard dependency

```text
[P0.3 provisional continuation]
├→ [P0.4 Polish + 사용자 검증] ─┐
└→ [P0.3 실제 sign-off] ────────┴→ [Gate 0]
→ A Authentication + Account Bootstrap
→ B Group Backend Vertical Slice
→ C Multi-user Availability
→ D Server-authoritative Events & Scheduling (D1 → D2)
→ E Invite-code UX
→ F P1 Release Gate
```

| 묶음 | 권장 branch | 핵심 책임 | Hard dependency |
|---|---|---|---|
| A | `feat/authentication` | SIWA + 서버 token 검증 + user provisioning + 인증 상태표 기반 bootstrap | Gate 0 |
| B | `feat/group-backend` | 그룹 생성·code 가입·membership(server authoritative), live catalog·refresh 계약 | A |
| C | `feat/multi-user-availability` | 기본 시간표, busy publish/fetch, busy read-set(revision), engine 실데이터 입력 | B |
| D1 | `feat/server-events` | Event 조회·public create/updateDetails/cancel 서버 전환 + internal reschedule primitive | C |
| D2 | `feat/server-scheduling` | participation·waitlist·session·confirm 서버 전환과 stale guard | D1 |
| E | `feat/invite-code-ux` | 초대 code 공유·입력 UX | B |
| F | `test/p1-release-gate` | 실계정 2개 E2E, 검증 3층 누락 audit, P0.2 실기기 gate, V3 최종 확인 | A~E |

Backend 담당과 iOS 담당은 각 묶음에서 "실제 사용할 endpoint·DTO를 좁게 확정 → 서버는 실제 구현, iOS는 동일 계약의 deterministic fake response로 병렬 구현·테스트" 방식으로 진행할 수 있습니다. Fake response는 즉시 test fixture로 사용되므로 placeholder가 아닙니다. 단 fake는 Gate 0 item 7의 (a)층일 뿐이며 (b)·(c)층을 대체하지 않습니다.

## 작업별 핵심 계약

### A — Authentication + Account Bootstrap (`feat/authentication`)

포함:

- Sign in with Apple → identity token → **서버 검증** → Moyeoba 계정 생성/조회 → app session 발급까지의 완결 flow. 클라이언트 credential 수령만으로 인증 완료로 간주하지 않습니다. 이름·email은 최초 authorization에만 제공되므로 provisioning 시 서버에 보존하고, session은 Keychain 소관입니다.
- **인증·cache 상태표를 다음과 같이 고정하고 구현합니다** (현행 bootstrap은 인증 확인 없이 snapshot을 먼저 공개하며 persistence에 purge 계약이 없음):
  - credential 없음 → cache를 화면에 노출하지 않는 signed-out 상태
  - 만료 전 access session + server-cache account 일치 → cache 표시 후 refresh. Offline이면 **matching cache만 read-only**로 허용하고 모든 mutation을 명시적으로 거부
  - access session 만료 → refresh credential이 있어도 offline에서는 cache를 열지 않음(no offline grace). Online refresh 성공 뒤에만 matching cache 공개
  - demo 또는 다른 account의 cache → 화면에 한 frame도 공개하지 않고 shared projection을 quarantine·전체 교체(Gate 0-5). Device Schedule은 account별로 잠가 보존
  - revoked/invalid session → 즉시 fail-closed UI, credential 제거 시도, shared cache quarantine·purge. 삭제 실패가 있어도 cache UI를 다시 열지 않고 다음 bootstrap에서 재시도
  - logout → UI를 먼저 fail-closed로 잠그고 device store의 해당 `(account, logout.cleanup, authoringEpoch)` high-watermark 증가와 pending-operation record를 network I/O 전에 한 transaction으로 기록. Active Keychain slot의 refresh credential은 일반 login/refresh에서 읽을 수 없는 revocation-only quarantine item으로 옮기고, 실패하면 locked recovery로 갑니다. Memory credential 또는 quarantine proof로 idempotent remote revoke를 실행하며 응답 유실은 `outcomeUnknown`, 성공·already-revoked·family expiry/current-family 교체 확인은 `acknowledged`로 기록합니다. Local cache purge는 remote 결과와 무관하게 진행하고 local logout을 되돌리지 않습니다. Offline·response-loss·kill 뒤 bootstrap은 operation record 때문에 cache를 열지 않고 quarantine proof로 narrow logout retry/status만 재개합니다. Terminal remote proof, revocation-only Keychain item 삭제, cache quarantine/purge가 모두 확인된 뒤에만 operation record를 지우며 high-watermark는 보존합니다. Keychain 삭제 실패는 locked recovery로 재시도합니다.
  - device-only Schedule → logout·shared-cache purge 후에도 account-scoped protected storage에 보존하고 signed-out/다른 account에서 미노출. 명시적 계정 데이터 삭제에서만 제거
- Bootstrap 재정의: `.missing → 즉시 demo seed` 경로를 로그인/onboarding으로 대체. Persistence에 server-cache purge/quarantine, account-scoped Schedule load/delete와 두 store composition 계약을 추가.
- V2→V3 codec migration과 crash-safe activation manifest, private account/public member projection, `DeviceAccountStoreV3`·`ServerProjectionCacheV3` 분리, A에서 실제 사용하는 pending-operation record와 manifest·두 envelope canonical golden을 이 묶음에서 구현. 이후 묶음은 V3 key/case를 추가하지 않습니다.
- `isVerified` 표시 재정의: "학교 이메일 인증됨" 문구를 서버 provisioning 의미로 교체.
- UI test 경로(in-memory·persistence fixture) 각각에 auth bypass 스위치 병행 추가. Bypass는 `#if DEBUG` test composition root와 explicit launch argument에서 fake session/transport로만 동작하고 Release build와 production Keychain/backend에서는 무시됩니다.

제외: 그룹 기능 변경(B), 학교 인증, 소셜 로그인 추가.

Acceptance: 상태표의 각 상태와 logout partial-failure·account switch·kill/relaunch 전이가 unit test로 고정됨. Invalid signature/audience/expiry/nonce/replay, refresh rotation/revoke, duplicate provisioning·response loss·nil profile, concurrent second-login에서 active family 하나만 남는지, second-device login 뒤 **아직 만료되지 않은 이전 access token의 group read/write·busy publish·confirm 거부**를 backend negative/retry test로 검증. Logout request 미도달·commit 후 response loss·offline·각 cleanup 경계 kill/relaunch에서 UI는 계속 signed-out이고 revocation-only proof가 일반 read/refresh에 사용되지 않으며, exact retry/status가 terminal revoke 또는 expiry proof로 수렴한 뒤에만 proof/operation을 제거함. 실기기에서 로그인 → 재실행 session 유지 → offline read-only → 로그아웃 → 재로그인 완주. Demo snapshot 최초 로그인 폐기, 다른 account cache 미노출, Schedule 격리 보존, Release auth bypass 무효화 확인. **Server cache 파일 corruption·purge 뒤 device Schedule bytes가 동일하게 남고 refetch로 복구되며, device store corruption은 Schedule을 자동 삭제하지 않고 recovery에 도달**하는 integration test 통과. V2→두 V3 staging의 각 write·readback·composition validation·manifest activation·V2 cleanup 경계마다 crash를 주입해 재시도 또는 정확한 recovery로 수렴하고 V2/V3나 서로 다른 migrationID를 혼합 공개하지 않음. Manifest·두 V3 envelope golden·forbidden-key test와 기존 회귀 green.

### B — Group Backend Vertical Slice (`feat/group-backend`)

포함:

- 서버 authoritative 그룹 생성(서버 발급 groupID), 초대 code 발급, code 입력 **가입**, membership·role 조회. Gate 0-4의 mutation·projection 계약(idempotency·revision·응답 역전·cache failure, wire `actingUserID` 금지) 적용.
- **Create/join 예외와 권한 계약**: `createGroup`은 authenticated actor에게 허용하고 group과 actor의 organizer membership을 한 transaction에서 생성합니다. `joinByCode`는 authenticated nonmember가 valid code로 호출할 수 있으며 member membership을 원자 upsert합니다. 동일 actor의 재가입·응답 유실 재시도는 기존 membership을 반환합니다. 이 두 command를 제외한 group-scoped read/write는 session actor의 membership을 요구하고, invite 발급·rotation·revoke는 organizer-only입니다. Role은 서버가 부여하며 클라이언트가 지정하지 않습니다.
- **Invite code lifecycle**: group마다 **7일 TTL의 active reusable code는 최대 1개**입니다. Rotation·revoke 시 이전 code는 즉시 무효화하고, TTL 이후 `expired`, 명시적 폐기 후 `revoked`, 형식·값 오류는 `invalid`, 제한 초과는 `rateLimited(retryAfter)` typed error를 반환합니다. 입력은 ASCII uppercase로 canonicalize하고 공백·hyphen을 제거합니다. 서버는 CSPRNG로 최소 64-bit entropy를 가진 code를 생성하고 server secret 기반 HMAC만 저장하며 source·log·analytics에는 원문을 남기지 않습니다. Account+IP 기준 10분 동안 invalid 시도 5회 뒤 rate-limit하고, 동일 code 동시 join과 already-member replay를 DB/idempotency test로 고정합니다. E의 code 입력 UX는 이 normalization과 typed error를 그대로 소비합니다.
- **Live catalog**: 현행 `AppEnvironment.catalog`는 생성 시점의 불변 복사본이라 cache 교체가 화면에 반영되지 않습니다. B에서 (a) AppEnvironment와 repository가 동일한 committed catalog source를 읽도록 재구성, (b) cache commit 시 관찰 가능한 catalog revision 발행, (c) detail 화면은 캡처한 `Group` 값이 아니라 `groupID`로 최신 값을 재해석, (d) server refresh 시점 계약: bootstrap, foreground 진입, 화면 재진입, command 성공 직후, 명시적 retry. Push가 없는 P1에서 두 기기가 수렴하는 시점은 이 refresh 계약이 정의합니다.
- Cache 반영은 "server command 성공 → complete projection mapping·검증 → serialized coordinator가 device-store revision을 잡고 compose·전체 invariant 검증 → `ServerProjectionCacheV3` 1회 atomic replace → device revision 재확인·필요 시 최신 Schedule로 재compose → `LocalAppStore`에 완성된 root 1회 publish" 순서입니다. Server-cache replace가 실패하면 device store를 쓰지 않고 `remoteCommitted/cacheStale`로 authoritative refetch에 수렴합니다. Device-store read/compose 실패는 cache replace 전이면 cache를 교체하지 않고, replace 뒤 재확인에서 발생하면 최신 cache를 유지한 채 `deviceStoreRecovery`로 전환합니다.
- Repository actor isolation **재검토 수행·기록**: `await`는 actor를 양보하므로 network I/O 자체는 문제가 아니며, CPU-heavy decode/mapping이 실측에서 문제가 될 때만 경계를 분리합니다. 선제 protocol annotation 제거는 하지 않습니다.
- 서버측 create/join 예외와 그 밖의 membership 기반 read/write 권한 검증을 함께 완결.
- **B~D 전환기 gating**: 실제(서버) 그룹에 대해 **D1 완료 전까지 Event 쓰기, D2 완료 전까지 participation·waitlist·SchedulingSession 쓰기**를 인증 사용자에게 노출하지 않습니다. D1 기간에는 서버 그룹의 세션 생성이 여전히 gated이므로 D1의 Event 취소가 연동 종결할 coordinating 세션이 존재하지 않고, cancel↔세션 종결 cascade는 D2에서 서버 transaction으로 완결됩니다.

제외:

- **Membership 이탈(leave/kick/role-transfer) 전체 — P1 제외.** 현행 root invariant는 과거·취소 Event의 creator/participant와 confirmed/cancelled 세션 target까지 현재 group member일 것을 요구하고 마지막 organizer 이탈은 Group invariant를 깨뜨리므로, 이탈은 former-member/tombstone·history·waitlist·busy/profile 제거·마지막 organizer 규칙을 갖춘 전면 설계(필요 시 V4)와 함께 P1.x에서 도입합니다. P1은 가입만 지원합니다.

Acceptance: 계정 2개로 생성 → code 가입 → 양쪽에서 같은 그룹·구성원·role 조회 E2E(수동, refresh 계약 시점 포함). Cache 반영 후 `AppDomainSnapshot` invariant 전체 통과. Create/join exception, organizer-only invite 관리, nonmember/cross-group read/write, forged actor/role, invalid/expired/revoked/rate-limited code와 canonicalization·HMAC forbidden-log를 (b)층 negative/contract test로 고정. Same key/same payload replay, same key/different payload conflict, concurrent duplicate, timeout·cancel·relaunch after remote commit, older/equal/newer projection response, mapping·invariant·cache disk failure와 forced refetch를 (a)·(b)층에서 검증. Cache replace 전·직후 device read failure와 compose 중 Schedule revision 변경은 runtime root를 잘못 publish하거나 refetch loop로 숨기지 않고 각각 recovery 또는 최신 Schedule 재compose로 수렴함. 서버 그룹에서 Event/SchedulingSession 쓰기 진입점이 노출되지 않음을 확인(B~D 전환기 gating).

### C — Multi-user Availability (`feat/multi-user-availability`)

포함:

- 내 기본 시간표(기존 Schedule CRUD)에서 파생한 **busy interval publish**와 그룹 구성원의 busy fetch. `invalidScheduleOwner` invariant는 유지합니다(개인 일정 원문은 본인만, 공유는 busy interval만 — P0.2 privacy 계약 유지). 본인 busy record의 sync round-trip은 ingest 필터로 처리.
- **Remote busy의 저장 경계 확정**: account-scoped complete projection이 제공하는 타 구성원 busy interval은 기존 `participantBusyIntervals` record shape로 `ServerProjectionCacheV3`에 저장하되 offline 표시 전용으로 취급합니다. Fresh availability-read 응답은 persisted cache를 부분 patch하지 않습니다. Revision·coverage를 버린 persisted record는 recommendation이나 `availabilityReadSet` 입력으로 절대 사용하지 않습니다. 추천 계산은 exact candidate coverage에 대해 모든 target이 fresh response의 explicit-empty 또는 intervals로 존재할 때만 시작하며 missing·coverage gap은 typed `availabilityIncomplete`로 거부합니다.
- **Publish 실패·재실행 복구**: 각 device Schedule commit은 `(account, busy.publish, authoringEpoch)` durable high-watermark를 증가시켜 새 `localGeneration`을 할당하고, V3의 기존 pending-operation record에 `namespace=busy.publish`, 새 `operationID`, 현재 `authoringEpoch`, generation, canonical projection digest를 Schedule과 같은 device-store transaction으로 기록합니다. Process restart 뒤에도 high-watermark는 줄지 않습니다. Bootstrap·foreground 분기는 순서대로 고정합니다: (1) current epoch/digest와 일치하는 `pending`·`outcomeUnknown`이 있으면 같은 operationID로 retry/status, (2) matching `acknowledged` tombstone이 있으면 online에서 **새 operation 없이** fresh self-read하고 tuple이 일치하면 종료, offline이면 read-only로 대기, (3) tombstone이 없거나 online self-read가 missing/mismatch를 확인했을 때만 **빈 Schedule을 포함한 현재 coverage 전체**로 새 atomic allocation을 수행해 initial/repair full-replace operation을 만듭니다. 빈 projection의 server record는 missing이 아니라 explicit-empty입니다. 같은 operation retry만 operationID를 재사용하고 내용이 A→B→A로 돌아와도 세 commit은 서로 다른 generation/operation입니다. 서버 적용 순서는 `(authoringEpoch, localGeneration)` lexicographic이며, exact operation replay만 기존 결과를 반환하고 같은 epoch/generation의 다른 operation은 typed `generationConflict`, 이전 epoch 또는 낮은 generation은 typed `sessionSuperseded`/stale 결과로 current projection을 반환합니다. Active family/epoch 검증은 idempotency replay보다 먼저 수행합니다. Logout·새 login 뒤 남은 이전-epoch pending은 새 credential로 전송하지 않고 먼저 status/read로 결과를 reconcile한 뒤, Schedule 내용이 바뀌지 않았어도 현재 Schedule에서 새 operationID·새 epoch high-watermark generation의 projection을 같은 device-store transaction으로 재파생합니다. Matching acknowledgement는 pending을 `acknowledged` terminal tombstone으로 바꿔 현재 `authoringEpoch + operationID + generation + digest`를 다음 Schedule commit까지 보존하고, high-watermark는 영구적으로 줄이지 않습니다. 실패·timeout·kill 뒤에는 bootstrap·foreground·명시적 retry에서 현재 Schedule로 projection을 다시 파생해 전송합니다. 이는 general offline mutation queue가 아니라 single-writer derived projection repair이며 **C에서 V3 shape/key/case를 추가하지 않습니다**.
- **Availability API authz·shape 계약**: publish actor는 session에서만 유도하고 wire의 `publisherID`·`actingUserID`를 금지합니다. Read는 requester가 속한 group 하나와 그 group의 현재 member subset만 허용하며 nonmember·cross-group·arbitrary participantID를 거부합니다. 참가자별 `participantID + coverage(조회 구간) + explicit-empty와 missing의 구분 + revision + intervals`를 반환하고, requester 자신의 record에만 server가 적용한 `authoringEpoch + localGeneration + projectionDigest` causal tuple을 함께 돌려줍니다. "빈 시간표"와 "아직 publish 안 함"을 구분하지 못하면 추천이 침묵 속에서 왜곡됩니다.
- **Busy revision은 추천과 결합할 transient read-set입니다**: fresh API response의 참가자별 `coverage + revision` map만 adapter 입력으로 넘기고 durable snapshot에 저장하지 않습니다. Current user는 pending/unknown publish가 없고, 현재 Schedule에서 계산한 digest·active epoch·마지막 acknowledged tombstone과 fresh self causal tuple이 모두 일치할 때만 해당 self revision을 사용합니다. 하나라도 불일치하면 typed `busyPublishPending`으로 추천·confirm을 막고 status reconciliation 또는 publish 완료 후 다시 fetch합니다. Persisted cache record로 self revision을 복원하지 않습니다. 세션 재개 시 exact coverage refetch·추천 재계산하는 실제 flow는 session server 전환과 함께 D2에서 엽니다.
- SchedulingEngine adapter 입력을 fixture가 아닌 fresh API data로 연결하고 세 policy를 contract/integration test에서 재검증합니다. **C에서는 서버 그룹의 SchedulingSession 생성·갱신·조회·재개와 추천 UI를 열지 않습니다.**
- **Engine은 기본적으로 변경하지 않습니다.** 세션별 예외 의미("수업이 있지만 감")가 사용자 검증에서 필요해질 때만 다중 override 일반화를 결정합니다(C의 decision gate; 그 시점에 engine rename 부채 함께 처리).

제외: 투표(vote) domain 개념(제품 방향은 자동 비교 — [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §5·§9), 타 구성원 시간표 원문 공유, busy revision/read-set의 durable 보존, 서버 그룹의 실제 추천·session resume UI(D2).

Acceptance: 계정 2개가 각자 시간표 입력·publish → 상대 account가 exact coverage busy를 fetch하고 adapter/engine contract test에서 상대 busy가 입력에 반영됨. 이때 서버 그룹의 SchedulingSession repository call·추천/resume CTA는 계속 0회/미노출입니다. 신규 account와 V2 migration의 empty Schedule도 edit 없이 initial full replace를 생성해 remote read에서 missing이 아닌 explicit-empty가 됨. Ack → kill → unchanged relaunch는 matching tombstone 기반 self-read만 1회 수행하고 generation/publish를 늘리지 않으며, offline relaunch도 mutation을 만들지 않음. Persisted stale cache 미사용, fresh availability 응답의 cache 부분 patch 금지, exact coverage·coverage gap, explicit-empty·missing을 (a)층 fixture test로 고정. Current Schedule publish가 pending·outcome-unknown이거나 fresh self causal tuple과 current digest/ack tombstone이 다르면 `busyPublishPending`으로 adapter 진입을 거부하고, matching 상태에서만 허용함. Schedule commit 뒤 publish 실패·timeout·kill/relaunch에서 pending record가 남고 matching acknowledgement 뒤에만 acknowledged tombstone으로 바뀌는 integration test 통과. Ack 뒤 relaunch·다음 edit에서도 generation을 재사용하지 않고, equal-generation/different-operation을 서버가 거부함. A→B→A content replay, acknowledgement 역전, pending이 남은 logout·relogin과 다른 device takeover 뒤 원 device 복귀(Schedule 무수정 포함)에서 이전 epoch operation을 재인증 전송하지 않고 status/reconcile 후 새 epoch operation을 파생하며, 이전 session epoch·낮은 generation 지연 요청이 current projection을 덮어쓰지 않음을 (a)·(b)층에서 검증. Forged publisher, nonmember·cross-group read, 다른 group/arbitrary participantID를 (b)층 negative test로 거부. C 전후 manifest·두 V3 envelope golden byte와 forbidden keys가 불변이고, busy 외 Schedule 원문이 wire에 실리지 않음. Engine package 테스트 무변경 통과.

### D — Server-authoritative Events & Scheduling

D1·D2는 **별도 branch·별도 acceptance의 순차 PR**입니다(`feat/server-events` → `feat/server-scheduling`). D1이 열어도 되는 표면과 D2까지 gated로 남는 표면을 아래에 명시합니다.

**D1 — Event read model과 public mutation의 서버 전환** (`feat/server-events`)

- Event **조회**와 public repository mutation — `create`(활동 직접 생성), `updateDetails`, `cancel` — 을 server command로 전환합니다. Low-level `reschedule`은 server-internal transaction primitive로만 이관하고 HTTP/SDK/iOS repository route에는 노출하지 않으며 D2 confirm만 호출합니다. Direct client 호출은 route 부재 또는 typed `notFound`로 거부합니다. Participation만 옮기고 생성·수정을 local에 남기는 부분 전환은 하지 않습니다.
- B gating 중 Event read·직접 create·details edit·cancel만 UI에 엽니다. **현재 reschedule 화면은 후보 계산 전에 SchedulingSession을 생성·갱신하므로 reschedule CTA는 D2까지 gated**로 유지하고, D1의 internal primitive는 backend contract test에서만 검증합니다. Participation(join/leave)·waitlist·session 생성·재개 CTA도 D2까지 gated입니다.
- D1 기간 server group에는 coordinating session 생성 경로가 없으므로 Event cancel의 연동 session 집합은 공집합입니다. D2에서 session을 열 때 cancel command를 `0 or 1 coordinating session` 종결과 같은 server transaction으로 승격해 현행 cascade를 완결합니다.
- D1 acceptance: 서버 그룹에서 Event read·직접 create·updateDetails·cancel이 서버 경유로 완주하고 internal reschedule primitive의 backend contract가 통과함. Client transport/repository에 reschedule route가 없고 조작한 direct request도 Event를 바꾸지 않음. Reschedule·participation·waitlist·session CTA가 노출되지 않고 직접 생성 Event의 participants=[creator] 규칙이 유지됨.

**D2 — Participation·waitlist·session·confirm** (`feat/server-scheduling`)

- `join`/`leave`, waitlist(신청·승인·offer·만료·승급), session 생성·재개·취소, **reschedule UI**, confirm을 server command로 전환. 현행 `snapshot()`의 read-that-writes(조회 시 offer 만료·승급)와 device clock 규칙(offer 만료 등)을 서버로 이관. Event cancel은 관련 coordinating session 0개 또는 1개를 같은 transaction에서 종결.
- **Reschedule target 계약**: reschedule session의 create/update/refresh에서 client가 보낸 targetParticipantIDs를 신뢰하지 않고 서버가 target Event의 current `.attending` set을 직접 파생해 session target에 저장합니다. Recommendation 준비 응답은 이때의 `targetParticipationRevision`을 transient guard로 반환하며 local V3에는 저장하지 않습니다. 새 Event session의 사용자 선택 target은 별도 membership validation을 유지합니다.
- **동시 join 계약 — P0.3 C participation 계약을 그대로 유지합니다**: 정원 1석에 두 사용자가 동시에 join하면 서버가 한 명만 `joined`로 중재하고, 다른 한 명은 **상태 무변경의 typed `capacityFull` 결과**를 받습니다(participant record 부재). 이후 그 사용자가 **명시적으로 `joinWaitlist`를 실행해야** `.waitlisted`가 됩니다. 자동 waitlist 전환은 도입하지 않습니다(도입하려면 P0.3 C의 명시적 supersede가 선행 조건).
- **Transaction/isolation 계약**: D2의 participation·waitlist·session·Event mutation은 provider의 serializable transaction 또는 동등한 row lock + revision CAS로 같은 결과를 보장합니다. Confirm은 authenticated operation key의 unique claim, session, group membership/role, target Event와 participation revision, 모든 target busy version을 한 isolation boundary에서 읽고 success 또는 typed reject terminal idempotency result까지 같은 commit에 기록합니다. Exact terminal replay는 actor와 operation scope를 인증한 뒤 mutable session lifecycle 검사보다 먼저 같은 Event/error를 반환합니다. Waitlist expiry·offer·seat reconcile도 Event/offer row를 같은 경계로 serialize해 read-that-writes와 join/leave/offer response가 좌석을 이중 배정하지 않게 합니다.
- **Confirm은 하나의 서버 transaction으로 다음을 모두 수행합니다**:
  1. Authenticated actor와 operation scope를 확인하고 same key/same digest terminal result가 있으면 session state를 다시 검사하지 않고 같은 Event를 반환
  2. Actor가 session owner이고 session이 coordinating인지, group membership·role이 유효한지, reschedule target Event가 존재하며 같은 group의 active·upcoming Event인지 서버 상태에서 검증
  3. Candidate의 finite/order, Asia/Seoul same-day, exact duration, 30분 정렬, scheduling scope 포함 여부와 absolute deadline을 검증
  4. Reschedule이면 recommendation 때 받은 `targetParticipationRevision`을 비교하고 current `Event.attending` set과 session target set의 equality를 확인합니다. 불일치하면 busy 검증 전에 거부하고, owner의 명시적 session refresh command가 current attending set을 서버에서 다시 파생해 target set을 갱신한 뒤 busy refetch·추천 재계산
  5. Busy·session·membership revision 확인 — 추천 계산 시 사용한 **모든 target의 availabilityReadSet**(`coverage + revision`)을 현재 상태와 비교해 추천 신선도를 보호
  6. 세션 policy와 group role에서 **required set을 서버가 직접 파생**하고(클라이언트 required set/feasible flag 불신), read-set이 일치할 때만 required 참가자의 current busy hard conflict를 검증. Session owner의 validated `availabilityOverrides`는 P0.2와 같은 순서인 busy merge·buffer 뒤 30분 cell mask로 owner의 **서버에 publish된 Schedule busy**에만 적용합니다. Apple Calendar busy는 정상 client의 device-side hard feasibility/override에는 계속 포함하지만 server hard constraint/read-set에는 포함하거나 전송하지 않습니다. Required set이 비는 `maximizeAttendance`에서는 non-required target busy 충돌을 허용
  7. Event 생성(또는 internal reschedule primitive를 통한 시간 변경), session 종결, terminal idempotency result를 원자적으로 commit
- **Confirm error taxonomy와 우선순위**: actor가 존재를 볼 수 없는 random ID·다른 group의 session/Event는 항상 `notFound`, 같은 visible group에서 owner/role만 부족하면 `permissionDenied`이며 이 검사를 통과한 뒤에만 lifecycle 오류를 반환합니다. Lifecycle 위반은 `sessionNotCoordinating`, deadline은 기존 `sessionDeadlineExpired`, reschedule target은 기존 `rescheduleEventNotFound`·`rescheduleEventMismatch`·`rescheduleEventNotActive`·`rescheduleEventNotUpcoming` 의미를 보존합니다. Candidate는 `invalidConfirmationInterval`·`confirmationCrossesSeoulDate`·`confirmationDurationMismatch`·`confirmationOutsideSchedulingScope`(30분 grid 포함)를 구분합니다. Reschedule participation revision/attending-set 불일치는 busy보다 먼저 `staleParticipation`, availabilityReadSet coverage/revision 불일치는 required-busy conflict보다 먼저 `staleAvailability`, read-set이 일치한 상태의 current required-busy 충돌은 `requiredParticipantUnavailable`입니다. Deadline은 명시적 refresh/cancel, target unavailable은 세션 cancel/활동 복귀, stale participation은 session target refresh 후 busy refetch·추천 재계산, stale availability는 busy refetch·추천 재계산으로 복구합니다. Authenticated claim 이후 모든 거부 경로는 Event/session mutation 0회와 typed terminal error record 1회이며 same key/same digest는 같은 error를 replay합니다. 복구 동작은 새 key를 사용합니다.

제외: 실시간 push 반영(P1.x), offline mutation queue(offline은 read-only cache + 명시적 실패).

D2 acceptance: 계정 2개의 fresh busy가 실제 추천 UI에 반영되고, session 생성 → 종료 전 이탈 → 재개 시 exact coverage refetch·추천 재계산 → confirm과 reschedule/cancel cascade가 서버 경유로 완주. 조작 client가 reschedule create/update에서 attending organizer를 빼거나 non-attending member를 넣어도 서버가 current attending set으로 정규화함. 동시 join 중재가 (b)층 DB transaction test와 (c)층 실환경 race smoke로 고정("1명 joined, 1명 capacityFull 무변경"). Stale confirm 왕복(수정 → terminal 거부 → 새 key로 재계산·확정) E2E. Random ID, 다른 group의 실제 ID, same-group nonowner/role 부족의 error precedence와 무변경을 negative test로 고정. Owner/state/target/scope/deadline/grid/same-day/duration/required-busy를 위반한 조작 client가 보존된 typed error로 거부되고 각 오류에서 Event/session mutation 0회·terminal error record 1회임을 검증. Same rejected key/digest는 상태 변화 뒤에도 같은 error를 replay하고 corrected payload/recalculation은 새 key를 사용하며 same-key/different-digest는 conflict임. Reschedule 추천 뒤 participant join/leave 양쪽에서 `staleParticipation`이 busy 오류보다 먼저 나고, session target refresh·busy refetch 뒤 current attending 전체를 검증해 확정함. Deadline refresh/cancel과 target-unavailable cancel/복귀 UX를 구분하고, read-set stale와 required-busy conflict가 동시에 존재하면 `staleAvailability`가 우선함. Matching revision의 owner Schedule override candidate는 허용하고 같은 raw busy를 override하지 않은 required participant에게는 거부하며, client/server shared fixture가 merge·buffer→cell-mask 순서를 고정함. 정상 client는 required owner의 Apple Calendar busy 후보를 override 없이는 추천하지 않고, Calendar busy/metadata forbidden-wire fixture는 유지하며, server confirm이 published Schedule busy만 독립 검증한다는 의도된 한계를 backend test와 README에 기록함. `maximizeAttendance`의 non-required busy는 허용하되 stale all-target revision은 거부됨. Exact confirm replay는 이미 confirmed인 session lifecycle 검사보다 먼저 같은 Event를 반환함. Confirm과 concurrent busy publish/session cancel/Event cancel·두 confirm·participant join/leave, waitlist reconcile과 concurrent join/leave/offer response race를 (b)층 serializable/CAS test와 (c)층 실환경 smoke로 검증. 기존 waitlist lifecycle과 P0.3 scheduling·reschedule 흐름 회귀 green.

### E — Invite-code UX (`feat/invite-code-ux`)

포함: B의 초대 code를 사람이 쓸 수 있게 하는 최소 UX — code 공유(share sheet), B와 같은 canonical normalization을 적용한 code 입력 가입 화면, `invalid`·`expired`·`revoked`·`rateLimited` typed error별 복구 UX와 신규 화면 접근성 audit.

제외: universal link/deep link, push, `NotificationService`, **local reminder(P1.x로 이동)** — reminder는 P1 완료 판정과 무관하며 push 없이는 "이 기기가 이미 fetch한 Event"에만 동작합니다.

Acceptance: 계정 A가 code 공유 → 계정 B가 공백·hyphen·대소문자가 섞인 표현을 입력 → canonical join 완료 E2E. Invalid·expired·revoked·rate-limited 상태가 서로 잘못 합쳐지지 않고 적절한 retry/재발급 안내를 제공함.

### F — P1 Release Gate (`test/p1-release-gate`)

- **실계정 2개·실기기 2대 수동 E2E 체크리스트** 실행·기록: P1 완료 판정 한 문장의 전체 경로. **수동으로 한정되는 것은 SIWA 시스템 sheet를 포함하는 실계정 E2E뿐입니다** — (a)(b)(c) 각 층의 자동 테스트는 A~E 각 묶음이 배치하고, F는 누락 audit과 최종 실행 기록을 소유합니다.
- **검증 3층 누락 audit**: A~E 각 묶음이 배치한 (a) client fixture, (b) backend provider·authz negative·DB transaction, (c) 배포 환경 병렬 race·stale-confirm smoke 테스트의 누락을 최종 점검합니다.
- **기록에는 app commit뿐 아니라 Gate 0 item 8의 backend repository/commit, deployment 식별자, schema migration version, 실행 환경·seed/reset과 cleanup 결과를 포함합니다.**
- P0.2 이월 실기기 gate L51–56 실행·기록: Calendar 권한 4-state와 변경 notification, System Calendar editor, local/external 경계, Data Protection, snapshot backup 포함 여부. VoiceOver·Dynamic Type·appearance·Product UX L57–69는 P0.4 D 기록을 참조하고 P1 신규 화면만 추가 audit.
- 전체 회귀(package/unit/UI)와 actual `main` Xcode Gate `full`. 원격 실행 불가 기간에는 동일 사양 local full을 `local-preverified`로 기록할 수 있지만 P1 완료 판정을 대체하지 않습니다.
- A에서 도입한 activation manifest·두 V3 envelope golden fixture와 V2 migration fixture 최종 확인.
- 문서 정합: README(제품 상태·known limitations), DESIGN_DECISIONS supersede 기록 정리, CONTRIBUTING milestone 참조, P1.x 후보 목록.

## P1 명시적 제외 (P1.x 이후)

- **Membership 이탈(leave/kick/role-transfer)과 그 cascade** — tombstone·history·마지막 organizer 규칙을 갖춘 전면 설계와 함께(필요 시 V4). P1은 가입만 지원.
- **Universal link 초대** — code flow로 검증 충분. global router 부재 결정의 해제도 이때.
- **Push notification과 `NotificationService`**, **local reminder** — backend event 발신 hook 포함.
- **Managed Apple Calendar export** — durable linkage가 필요하므로 heuristic으로 우회하지 않고 P1.x에서 정공 처리. P1 동안 현행 one-way export 유지.
- **MeetingSeries/반복 모임** — C·D의 실사용 조율 데이터로 승격 여부 재판단.
- **시간표 image/OCR import** — 수동 입력+sync로 검증 충분.
- 동일 account의 다중 기기 Schedule authoring·device handoff·merge — P1은 account당 authoring device 1대만 지원.
- 실시간 sync/WebSocket, 서버측 추천 순위 계산, busy revision/read-set의 durable 보존, Apple Calendar busy의 durable cache, general offline mutation queue(C의 single-writer derived busy repair는 예외), 다른 구성원의 조율 화면 참여(availability 제출 UI·투표).
- RSVP·초대 응답 status의 participation 재결합 금지(기존 결정 유지). P0.1의 "Substitute/대타는 P1" 약속은 open participation 모델에서 **obsolete로 판정**하며, 필요해지면 별도 개념으로 재설계합니다.

## 이 계획이 supersede하는 기존 결정 (합의·기록 대상)

| 기존 결정 | 대체 | 시점 |
|---|---|---|
| production durable state는 app snapshot 하나가 authoritative (§8·§10) | server projection cache와 account-scoped device store는 독립 durable envelope이고, `AppDomainSnapshot`은 둘을 검증해 합성한 runtime view | Gate 0 기록, A~D 구현 |
| Schedule 원문과 공유 cache가 같은 root 교체·corruption 단위 | cache replace·purge·corruption recovery는 device store를 쓰지 않으며, Schedule 원문은 account-scoped device authority로 격리 보존하고 서버에는 derived busy만 publish | Gate 0-3, A·C |
| 필수 email을 담은 단일 `UserProfile`과 V2의 전체 email 저장 | private account profile / public member summary 분리, member API에서 email·Apple subject 금지 (V3) | Gate 0-4, A~B |
| 외부 dependency 없음 (§4) | Gate 0-1에서 SDK 도입 결정 시에만 supersede | Gate 0 |
| Simulator 기준 signing team 미고정·임시 Bundle ID (§4) | Developer Program·SIWA capability·Bundle ID 확정 | Gate 0-2 |
| verified mock current user 전제 (§13) | 서버 provisioning 기반 실제 계정, `isVerified`=서버 인증 완료 | A |
| 권한 검증은 local product rule (§10) | 서버측 membership 기반 검증 ("실제 권한 검증은 P1 backend" 예약의 이행) | B·D |
| participation 전이 계약 (P0.3 C) | **의미 불변** — 동일 계약을 server command로 승격 (`capacityFull` 무변경, 명시적 `joinWaitlist` 유지) | D2 |
| Apple Calendar busy는 client hard-feasibility 입력 (P0.2) | 정상 client 의미는 유지하되 device-only privacy 때문에 server-enforced hard guard는 published Schedule busy로 한정; forged-client Calendar conflict 비강제는 P1 known trust-boundary | Gate 0-4, C·D2 |

Substitute/대타 obsolete 판정도 DESIGN_DECISIONS에 함께 기록합니다.

## 위험과 완화

- **P1 core 전체가 backend 결합**: 좁은 endpoint 계약 + (a)층 deterministic fake로 서버/iOS 병렬 진행, 한 명의 backend 연속 소유를 역할 분담으로 합의. fake가 (b)·(c)층을 대체하지 못한다는 한계를 F의 audit이 점검.
- **confirm transaction의 서버 구현 복잡도**: required set 파생·busy 충돌·revision 비교·원자 확정이 한 transaction에 모입니다. Gate 0-1의 stack 선택에서 이 transaction 표현력을 필수 기준으로 삼습니다.
- **Backend drift·운영 공백**: Gate 0 item 8에서 source·migration·ephemeral DB·secret·clock·CI/deploy provenance를 고정하고, client/server가 같은 canonical scheduling fixture를 실행합니다.
- **B~D 전환기 gating 누락 위험**: gating이 빠지면 서버 그룹 위에 local-only Event가 쌓여 D 전환 시 정합이 깨집니다. B acceptance에 gating 검증 포함.
- **탈퇴 요구의 scope 압력**: P1이 가입만 지원하므로 실사용 중 탈퇴 요구가 나올 수 있습니다. 그 경우에도 P1 내 즉흥 도입은 금지하고 P1.x 설계로 대응.
- **actor isolation**: 선제 refactor 금지, 실측 후 분리. 재검토 결론은 B에서 기록.
- **TestFlight를 P1 중간에 시작하는 경우**: A에서 도입한 V3를 그 시점에 조기 release 고정해야 합니다.
- **UI test 부담**: auth·network가 새 테스트 차원을 추가합니다. 각 A~E 묶음이 도입한 계약을 같은 묶음에서 (a)(b)(c) 해당 층에 배치·실행하고, F는 누락 audit과 최종 실행 기록만 소유합니다. PR 자동 gate는 Linux Quick Gate뿐이므로 merge 전 Xcode Gate `unit` + provenance 기록 규율의 준수가 전제입니다.
- **Actions 사용량**: macOS runner는 10× 과금이라 full gate 1회(약 28분 실행)가 약 280 과금분을 소모합니다. `full`은 milestone 판정에 한정하고 평시에는 `unit`을 사용합니다. 소진 기간 운영은 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다. spending limit 상향, repo 공개 전환(Actions 무료), self-hosted runner는 Gate 0 전에 팀이 결정할 운영 선택지입니다.

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). CI는 두 workflow로 운영합니다: 모든 PR에서 자동 실행되는 **PR Quick Gate**(Ubuntu container의 diff hygiene + SchedulingEngine test)와 수동 dispatch **Xcode Gate**(`unit`: build + MoyeobaTests, `full`: 전체 test plan). 코드 PR은 merge 전 `pr_number`를 지정한 Xcode Gate `unit` 통과와 run URL 기록이 규율입니다([WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"). Actions를 실행할 수 없는 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 local 대체 검증을 적용합니다. 각 묶음은 다음을 추가합니다.

- A~E: Gate 0 item 7의 (a)층 client fixture test(네트워크 없이 Xcode Gate `unit`에서 실행)와 (b)층 backend test를 묶음 안에 배치하고, Gate 0 item 8의 실제 command·환경 provenance를 남깁니다. 실제 backend 대상 수동 E2E는 run·기기·backend deployment 기록으로 남깁니다.
- D: (b)층 동시성·negative test와 (c)층 실환경 race·stale-confirm smoke.
- F: 실계정 2개·실기기 2대 수동 E2E 체크리스트, 검증 3층 누락 audit, P0.2 실기기 gate, actual `main` Xcode Gate `full` 전체 통과. 원격 실행 불가 기간의 동일 사양 local full은 `local-preverified` 잠정 판정만 허용하며 P1 완료를 대체하지 않습니다.

실행하지 않은 검증을 성공으로 기록하지 않습니다.
