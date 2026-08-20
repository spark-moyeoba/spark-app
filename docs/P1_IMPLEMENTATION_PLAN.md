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

> 개정 이력: 2026-08-20 초안 작성(코드베이스 전수 감사, 세 순서 대안 비교, 계약·완결성 검증 2회, 팀 리뷰 2회 반영). 같은 날 CI 2-workflow 개편과 `637f3e1` full run 결과 반영. 2026-08-21 임시 CI 운영 규율 추가 후, 승인 보류 리뷰(blocking 11건)를 반영해 재개정 — D의 Event 전체 command 포함, 동시 join의 P0.3 C 계약 유지, confirm의 서버 hard-constraint 검증 필수화, profile privacy 분리와 V3 시점 조정, A 인증 상태표, B live catalog·refresh 계약, mutation 공통 계약(idempotency·응답 역전), C busy read-set 계약, membership 이탈 P1 제외, 검증 3층, 완료 문장 축소. UI/UX Polish는 P0.4로 분리하고 임시 CI 규율은 CI_OUTAGE_LEDGER로 이관. 같은 날 2차 리뷰를 반영해 SIWA token·session·provisioning 보안 계약(Gate 0-2), wire actingUserID 금지, invite code TTL·권한 계약, D1/D2 별도 branch와 gating 경계, remote busy의 snapshot cache 저장 경계와 publish 실패 상태, UI 실패 원인 문구 완화(첫 건 확정·둘째 추정), 수동 검증 한정 문장 통일을 추가. 문서 merge 순서는 ledger → P0.4 → P1.

## P1 완료 판정 (한 문장)

> **서로 다른 두 실제 계정이 같은 그룹에 가입하고 각자의 busy 정보를 공유한 뒤, session owner가 계산한 추천으로 일정을 확정하면, 양쪽 기기에서 동일한 확정 Event와 participation 상태를 확인할 수 있다.**

추천 계산은 session owner(creator)의 기기에서 수행됩니다 — 이는 현행 owner-only 세션 계약과 일치하며, 다른 구성원의 조율 화면 참여는 P1 범위가 아닙니다. Universal link, push, Calendar 고도화, 정기 모임, OCR은 이 가설 검증에 필수적이지 않으므로 P1.x로 미룹니다.

## 시작 전 선행 단계 (P1 밖)

1. **P0.3 잔여 sign-off** ([P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md) "남은 최종 gate"): `637f3e1` 대상 full run의 UI test 2건 실패 중 **첫 건은 test 준비 상태 판정 결함으로 확정**되었고 **둘째 건은 동일 계열로 추정**됩니다(재발 시 확정할 진단 보강 포함). 두 자리 모두 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 수정합니다. Actions 사용량 소진 기간의 동일 사양 local full clean gate 기록은 **sign-off 완료가 아니라 잠정 계속(provisional continuation) 판정**이며, 원격 Xcode Gate `full` 재실행 전까지 P0.3 완료를 선언하지 않습니다. 실제 VoiceOver 수동 확인은 Actions 소진과 무관한 별도 보류 항목입니다. 이 기간의 운영 규율과 검증 provenance는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다.
2. **P0.4 — UI/UX Polish + 사용자 검증**: 범위·순서·완료 기준은 [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)가 소유합니다. P0.4의 실제 사용자 검증 결과가 이 문서의 A~F 범위를 재확정하는 입력입니다.

## 계획 전제와 원칙

- **V3는 실제 durable shape 변경이 처음 생기는 PR에서 도입합니다.** P0.2의 원칙("실제 필요한 시점에만 explicit migration")을 그대로 적용합니다. 다만 Gate 0-4의 profile privacy 분리(공개 member summary에서 email 제거)가 확정되면 cache shape가 V2의 `UserProfile`(email 필수) 계약과 어긋나므로, **V3 도입 시점은 Gate 0/A가 유력**합니다. V3 migration은 bootstrap이 아니라 **codec decode 경계**에서 수행합니다(version==2 payload를 보존된 V2 DTO 경유로 migrate해 `.loaded` 반환, V1 이하는 기존 `unsupportedVersion` 유지). → [AGENTS.md](../AGENTS.md) wire 경계 계약
- **Local persistence schema(V2/V3)와 backend API wire 계약은 별개입니다.** V2/V3 canonical encode는 byte-강제 로컬 계약이며 network 전송 계약으로 재사용하지 않습니다. API DTO는 별도로 정의합니다.
- **Authority 전환**: 공유 상태(users, groups, membership, events, participation, sessions, 타인 busy interval)는 **server authoritative**, 기기 상태(auth credential, UI state, Calendar 권한, local cache, offline 표시)는 device 소관입니다. 로컬 `AppDomainSnapshot`은 source of truth에서 **offline/cache representation**으로 역할이 바뀝니다. 이는 기존 "production durable state는 하나의 app snapshot이 authoritative" 결정([DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §8·§10, [AGENTS.md](../AGENTS.md))의 명시적 supersede이며 Gate 0 합의 대상입니다. 개인 Schedule **원문**의 authority(장치 전용 vs 서버 보관)는 별도 Gate 0 결정입니다 — 장치 전용이면 snapshot은 순수 cache가 아니게 되어 logout·corruption·다중 기기 충돌 정책이 함께 필요합니다.
- **서버측 SchedulingEngine(추천 순위 계산)은 만들지 않습니다.** Top-3 ranking은 클라이언트 engine이 계속 수행합니다. 단, **confirm 시점의 hard constraint 검증은 서버의 필수 책임입니다**: 서버가 세션과 role에서 required set을 직접 파생해 candidate와 해당 참가자들의 현재 busy 충돌을 검사합니다(D 참조). 이는 순위 재계산이 아니라 확정 invariant 검증입니다.
- **snapshot blob LWW sync는 만들지 않습니다.** membership·participation·session·Event 전이는 server command, 참가자별 busy interval은 단일 작성자 record + revision입니다.
- Identity는 **Apple subject → 서버 mapping → 내부 UUID**로 유지합니다. Apple identifier를 domain identity로 만들지 않으므로 `GroupMember.userID`, `Event.creatorID`, participation 등 기존 UUID 계약은 변하지 않습니다. Apple subject는 서버 내부 값이며 group/member API 응답에 노출하지 않습니다.
- placeholder 금지, 미래 필드 선적재 금지, 필요 전 abstraction 금지 원칙은 P0과 동일하게 적용합니다. → [WORKFLOW.md](WORKFLOW.md)

## Gate 0 — A 착수 전 필수 결정 (세 core member 합의)

A 자체가 서버를 요구하므로 다음이 결정되기 전에는 A를 시작하지 않습니다.

1. **Backend stack**: 관리형 BaaS vs CloudKit vs 자체 서버. 기준: 3인 팀 운영 부담, Sign in with Apple 통합, per-operation command(동시 참여 중재·confirm transaction) 표현력, 서버측 권한 검증 가능성, 아래 8의 검증 3층을 실행할 수 있는가, **클라이언트 SDK 도입 여부**(도입 시 "외부 dependency 없음" 결정의 supersede 기록 필요).
2. **Auth/session 방식**: SIWA 단독 vs 병행. **Apple Developer Program 등록, signing team, SIWA capability, Bundle ID 최종 확정**이 선행 조건. 인증 설계는 최소 다음을 계약으로 포함합니다 — Apple identity token의 서명 검증과 JWK rotation 대응, `iss/aud/exp/nonce/sub` 검증, nonce replay 방지, app session의 access/refresh 만료·rotation·revocation, Apple `sub` 기반 **idempotent provisioning**(재시도·중복 가입 방지), 최초 authorization의 name/email이 없거나 응답이 유실됐을 때의 재시도 정책, Keychain 접근성 등급과 저장·삭제 실패 처리, 그리고 각 항목의 negative/retry backend test.
3. **Authority supersede**: 위 "계획 전제" 절의 server/device authority 구분을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 supersede로 기록. **개인 Schedule 원문의 authority**(장치 전용 vs 서버 보관)를 함께 결정하고, 장치 전용이면 logout·corruption·다중 기기 정책을 명시.
4. **API·profile 계약**:
   - **Profile privacy 분리**: private authenticated account profile(본인 email 등)과 public member summary(표시 이름·role 수준)를 분리하고, **group/member API 응답에 email과 Apple subject를 금지**합니다. 현행 `UserProfile`은 email이 필수이고 V2가 모든 사용자의 email을 저장하므로, member summary 기반 cache shape는 **V3 도입 사유**입니다(Gate 0/A에서).
   - 로컬 `users` 구성: **`{currentUser} ∪ 소속 그룹 전체 member 합집합`**. currentUser를 항상 포함해야 그룹 0개 로그인 직후에도 catalog invariant(currentUser ∈ users)가 성립합니다.
   - **Mutation 공통 계약**: 모든 mutation에 idempotency key와 server projection revision(또는 ETag)을 두고, 오래된 응답의 cache 적용을 거부하며, `remoteCommitted/cacheStale`(서버 성공 후 로컬 반영 실패)을 일반 command 실패와 구분하고, cache 실패 후에는 authoritative refetch로 수렴하며, confirm 재시도는 같은 Event를 반환합니다. **wire에는 `actingUserID`를 두지 않습니다** — actor는 서버가 session에서만 유도하며, 현행 repository의 actingUserID 인자는 network 경계에서 소멸합니다.
   - **Consistency envelope**: cache에 포함하는 그룹은 "그룹 + 전체 membership + member summary"를 하나의 일관성 단위로 받습니다. `AppDomainSnapshot`의 closed-world invariant는 완화하지 않습니다.
5. **P0 demo snapshot 폐기 정책**: 실제 인증 최초 진입 시 기존 demo snapshot은 승계하지 않고 폐기하며, provision된 현재 사용자로 빈 authenticated cache를 생성합니다. demo root는 ID가 얽힌 closed graph라 부분 치환이 불가능하고 배포 전 prototype 데이터의 migration은 가치가 없습니다. **적용 범위는 production 최초 로그인 경로에 한정**하며, UI test harness와 unit test의 demo fixture는 유지합니다.
6. **`isVerified` 의미론**: P1에서 `isVerified`는 "서버 인증(provisioning) 완료"를 뜻하고 학교 소속 인증은 범위 밖입니다. 현행 "학교 이메일 인증됨" 표시 문구(ProfileTab)도 A에서 함께 수정합니다.
7. **테스트 전략 3층 확정**: (a) client transport/DTO/error fixture test(결정적, 네트워크 없음), (b) backend provider·authz negative·DB transaction test, (c) 배포 환경에서의 실제 병렬 race·stale-confirm smoke test. 각 층의 실행 위치와 기록 방식을 stack 선택과 함께 확정합니다.

## 묶음 구조와 hard dependency

```text
[P0.3 sign-off(잠정 계속)] → [P0.4 Polish + 사용자 검증] → [Gate 0]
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
| D1 | `feat/server-events` | Event 조회·전체 mutation(create/updateDetails/reschedule/cancel) 서버 전환 | C |
| D2 | `feat/server-scheduling` | participation·waitlist·session·confirm 서버 전환과 stale guard | D1 |
| E | `feat/invite-code-ux` | 초대 code 공유·입력 UX | B |
| F | `test/p1-release-gate` | 실계정 2개 E2E, 검증 3층 누락 audit, P0.2 실기기 gate, (도입 시) V3 고정 | A~E |

Backend 담당과 iOS 담당은 각 묶음에서 "실제 사용할 endpoint·DTO를 좁게 확정 → 서버는 실제 구현, iOS는 동일 계약의 deterministic fake response로 병렬 구현·테스트" 방식으로 진행할 수 있습니다. fake response는 즉시 test fixture로 사용되므로 placeholder가 아닙니다. 단 fake는 Gate 0-7의 (a)층일 뿐이며 (b)·(c)층을 대체하지 않습니다.

## 작업별 핵심 계약

### A — Authentication + Account Bootstrap (`feat/authentication`)

포함:

- Sign in with Apple → identity token → **서버 검증** → Moyeoba 계정 생성/조회 → app session 발급까지의 완결 flow. 클라이언트 credential 수령만으로 인증 완료로 간주하지 않습니다. 이름·email은 최초 authorization에만 제공되므로 provisioning 시 서버에 보존하고, session은 Keychain 소관입니다.
- **인증·cache 상태표를 A 착수 전에 고정하고 구현합니다** (현행 bootstrap은 인증 확인 없이 snapshot을 먼저 공개하며 persistence에 purge 계약이 없음):
  - credential 없음 → cache를 화면에 노출하지 않는 signed-out 상태
  - 유효 session + snapshot의 `currentUserID` 일치 → cache 표시 후 refresh
  - demo 또는 다른 계정의 cache → 전체 교체(Gate 0-5)
  - revoked session → UI 차단, credential 제거, cache purge
  - offline → 어떤 session 상태에서 matching cache 표시를 허용할지 명시
  - logout 중 remote revoke·Keychain 삭제·cache purge가 부분 실패할 때의 처리
- Bootstrap 재정의: `.missing → 즉시 demo seed` 경로를 로그인/onboarding으로 대체. persistence에 명시적 purge 계약 추가.
- `isVerified` 표시 재정의: "학교 이메일 인증됨" 문구를 서버 provisioning 의미로 교체.
- UI test 경로(in-memory·persistence fixture) 각각에 auth bypass 스위치 병행 추가.

제외: 그룹 기능 변경(B), 학교 인증, 소셜 로그인 추가.

Acceptance: 상태표의 각 상태 전이가 unit test로 고정됨. 실기기에서 로그인 → 재실행 session 유지 → 로그아웃 → 재로그인 완주. demo snapshot 기기의 최초 로그인 시 폐기·재생성. 기존 테스트 회귀 green.

### B — Group Backend Vertical Slice (`feat/group-backend`)

포함:

- 서버 authoritative 그룹 생성(서버 발급 groupID), 초대 code 발급, code 입력 **가입**, membership·role 조회. Gate 0-4의 mutation 공통 계약(idempotency·revision·응답 역전 거부, wire `actingUserID` 금지) 적용.
- **Invite code·권한 계약**: code는 TTL(만료)·rotation·revoke·rate limit을 갖고 서버 log에 원문을 남기지 않습니다(redaction). role은 서버가 부여하며 클라이언트가 지정하지 않습니다. 모든 group read/write는 session에서 유도한 actor의 membership 검증으로 cross-group 접근을 차단하고, 각 규칙의 negative test를 (b)층에 배치합니다. E의 만료 code UX는 이 TTL 계약을 소비합니다.
- **Live catalog**: 현행 `AppEnvironment.catalog`는 생성 시점의 불변 복사본이라 cache 교체가 화면에 반영되지 않습니다. B에서 (a) AppEnvironment와 repository가 동일한 committed catalog source를 읽도록 재구성, (b) cache commit 시 관찰 가능한 catalog revision 발행, (c) detail 화면은 캡처한 `Group` 값이 아니라 `groupID`로 최신 값을 재해석, (d) server refresh 시점 계약: bootstrap, foreground 진입, 화면 재진입, command 성공 직후, 명시적 retry. Push가 없는 P1에서 두 기기가 수렴하는 시점은 이 refresh 계약이 정의합니다.
- Cache 반영은 "server command 성공 → domain mapping → `LocalAppStore.transaction` 1회 갱신". `remoteCommitted/cacheStale` 시 authoritative refetch로 수렴.
- Repository actor isolation **재검토 수행·기록**: `await`는 actor를 양보하므로 network I/O 자체는 문제가 아니며, CPU-heavy decode/mapping이 실측에서 문제가 될 때만 경계를 분리합니다. 선제 protocol annotation 제거는 하지 않습니다.
- 서버측 membership 기반 쓰기 권한 검증 시작.
- **B~D 전환기 gating**: 실제(서버) 그룹에 대해 **D1 완료 전까지 Event 쓰기, D2 완료 전까지 participation·waitlist·SchedulingSession 쓰기**를 인증 사용자에게 노출하지 않습니다. D1 기간에는 서버 그룹의 세션 생성이 여전히 gated이므로 D1의 Event 취소가 연동 종결할 coordinating 세션이 존재하지 않고, cancel↔세션 종결 cascade는 D2에서 서버 transaction으로 완결됩니다.

제외:

- **Membership 이탈(leave/kick/role-transfer) 전체 — P1 제외.** 현행 root invariant는 과거·취소 Event의 creator/participant와 confirmed/cancelled 세션 target까지 현재 group member일 것을 요구하고 마지막 organizer 이탈은 Group invariant를 깨뜨리므로, 이탈은 former-member/tombstone·history·waitlist·busy/profile 제거·마지막 organizer 규칙을 갖춘 전면 설계(V3 후보)와 함께 P1.x에서 도입합니다. P1은 가입만 지원합니다.

Acceptance: 계정 2개로 생성 → code 가입 → 양쪽에서 같은 그룹·구성원·role 조회 E2E(수동, refresh 계약 시점 포함). cache 반영 후 `AppDomainSnapshot` invariant 전체 통과. 같은 mutation의 중복 전송이 idempotent함을 (a)·(b)층 테스트로 고정. 서버 그룹에서 Event/SchedulingSession 쓰기 진입점이 노출되지 않음을 확인(B~D 전환기 gating).

### C — Multi-user Availability (`feat/multi-user-availability`)

포함:

- 내 기본 시간표(기존 Schedule CRUD)에서 파생한 **busy interval publish**와 그룹 구성원의 busy fetch. `invalidScheduleOwner` invariant는 유지합니다(개인 일정 원문은 본인만, 공유는 busy interval만 — P0.2 privacy 계약 유지). 본인 busy record의 sync round-trip은 ingest 필터로 처리.
- **Remote busy의 저장 경계 확정**: fetch한 타 구성원 busy interval은 기존 `participantBusyIntervals` record로 **snapshot cache에 저장**합니다(offline 표시용 — authority 전환 원칙상 snapshot은 cache이므로 정합, V2 shape 재사용). 이때 **revision·coverage는 저장하지 않습니다**(transient read-set — 아래). P1.x 제외 목록의 "durable busy cache"는 이것이 아니라 Apple Calendar busy의 durable 보존과 revision/read-set의 durable 보존을 뜻합니다.
- **Publish 실패 상태**: local Schedule 저장이 성공했지만 busy publish가 실패하면 조용히 넘어가지 않고 "미발행 변경 있음" 상태와 명시적 재시도를 제공합니다.
- **Availability read API 계약**: 참가자별로 `participantID + coverage(조회 구간) + explicit-empty와 missing의 구분 + revision + intervals`를 반환합니다. "빈 시간표"와 "아직 publish 안 함"을 구분하지 못하면 추천이 침묵 속에서 왜곡됩니다.
- **Busy revision은 추천과 결합된 transient read-set입니다**: 추천 계산 시 사용한 참가자별 revision map을 세션 화면 상태로만 보유하고 durable snapshot에 저장하지 않습니다(현행 `ParticipantBusyIntervals`에는 revision 필드가 없고, durable 보존이 필요해지면 그 시점이 V3 사유). **세션 재개 시에는 반드시 busy를 refetch하고 추천을 재계산합니다.** current user의 revision은 publish acknowledgement에서 받습니다.
- SchedulingEngine 입력을 fixture가 아닌 실데이터로 전환하고 세 policy를 실데이터로 재검증.
- **Engine은 기본적으로 변경하지 않습니다.** 세션별 예외 의미("수업이 있지만 감")가 사용자 검증에서 필요해질 때만 다중 override 일반화를 결정합니다(C의 decision gate; 그 시점에 engine rename 부채 함께 처리).

제외: 투표(vote) domain 개념(제품 방향은 자동 비교 — [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §5·§9), 타 구성원 시간표 원문 공유, revision의 durable 보존.

Acceptance: 계정 2개가 각자 시간표 입력 → 한쪽 추천에 상대 busy 반영 E2E. explicit-empty vs missing 구분이 (a)층 fixture test로 고정. busy 외 원문이 wire에 실리지 않음을 계약 test로 고정. engine package 테스트 무변경 통과.

### D — Server-authoritative Events & Scheduling

D1·D2는 **별도 branch·별도 acceptance의 순차 PR**입니다(`feat/server-events` → `feat/server-scheduling`). D1이 열어도 되는 표면과 D2까지 gated로 남는 표면을 아래에 명시합니다.

**D1 — Event read model과 전체 mutation의 서버 전환** (`feat/server-events`)

- Event **조회**와 **모든 mutation** — `create`(활동 직접 생성), `updateDetails`, `reschedule`, `cancel` — 을 server command로 전환합니다. participation만 옮기고 생성·수정을 local에 남기는 부분 전환은 하지 않습니다.
- Event 취소가 해당 Event의 coordinating 재조율 세션 취소와 **한 transaction**이라는 현행 계약을 서버 transaction으로 보존합니다.
- B gating 중 **Event 부분만** 해제: 조회와 create/updateDetails/reschedule/cancel CTA가 열립니다. **participation(join/leave)·waitlist·session 생성·재개 CTA는 D2까지 gated 유지** — 따라서 D1의 cancel은 연동 종결할 서버 그룹 세션이 존재하지 않는 상태에서 동작하고, cancel↔세션 종결 cascade는 D2에서 서버 transaction으로 완결합니다.
- D1 acceptance: 서버 그룹에서 Event CRUD가 서버 경유로 완주하고, participation·session CTA가 여전히 노출되지 않음을 확인. 직접 생성 Event의 participants=[creator] 규칙 유지.

**D2 — Participation·waitlist·session·confirm** (`feat/server-scheduling`)

- `join`/`leave`, waitlist(신청·승인·offer·만료·승급), session 생성·재개·취소, confirm을 server command로 전환. 현행 `snapshot()`의 read-that-writes(조회 시 offer 만료·승급)와 device clock 규칙(offer 만료 등)을 서버로 이관.
- **동시 join 계약 — P0.3 C participation 계약을 그대로 유지합니다**: 정원 1석에 두 사용자가 동시에 join하면 서버가 한 명만 `joined`로 중재하고, 다른 한 명은 **상태 무변경의 typed `capacityFull` 결과**를 받습니다(participant record 부재). 이후 그 사용자가 **명시적으로 `joinWaitlist`를 실행해야** `.waitlisted`가 됩니다. 자동 waitlist 전환은 도입하지 않습니다(도입하려면 P0.3 C의 명시적 supersede가 선행 조건).
- **Confirm은 하나의 서버 transaction으로 다음을 모두 수행합니다**:
  1. 세션과 그룹 role에서 **required set을 서버가 직접 파생** (클라이언트가 보낸 required set을 신뢰하지 않음)
  2. 확정 candidate와 required 참가자들의 **현재 busy 충돌 검증 — 필수** (revision equality만으로는 조작된/잘못된 client의 confirm을 막을 수 없음)
  3. busy·session·membership revision 확인 — 추천 계산 시 사용한 **모든 target의 availabilityReadSet**(참가자별 busy revision map)을 비교해 추천 신선도를 보호. required set이 비는 `maximizeAttendance`에서도 이 read-set 비교는 동일하게 적용
  4. Event 생성(또는 재조율 시간 변경)과 세션 종결을 원자적으로 수행
  - 불일치 시 typed `staleAvailability`로 거부 → busy refetch → 추천 재계산 → 재confirm. confirm 재시도는 같은 Event를 반환(idempotency).

제외: 실시간 push 반영(P1.x), offline mutation queue(offline은 read-only cache + 명시적 실패).

Acceptance: 동시 join 중재가 (b)층 DB transaction test와 (c)층 실환경 race smoke로 고정("1명 joined, 1명 capacityFull 무변경"). stale confirm 왕복(수정 → 거부 → 재계산 → 확정) E2E. required 충돌 candidate를 보낸 조작 client가 서버에서 거부됨을 (b)층 negative test로 고정. 기존 waitlist lifecycle 회귀. D1·D2 각각에서 기존 P0.3 흐름이 서버 경유로 회귀 없이 완주.

### E — Invite-code UX (`feat/invite-code-ux`)

포함: B의 초대 code를 사람이 쓸 수 있게 하는 최소 UX — code 공유(share sheet), code 입력 가입 화면, 실패(만료·잘못된 code) 처리와 신규 화면 접근성 audit.

제외: universal link/deep link, push, `NotificationService`, **local reminder(P1.x로 이동)** — reminder는 P1 완료 판정과 무관하며 push 없이는 "이 기기가 이미 fetch한 Event"에만 동작합니다.

Acceptance: 계정 A가 code 공유 → 계정 B가 입력 → 가입 완료 E2E.

### F — P1 Release Gate (`test/p1-release-gate`)

- **실계정 2개·실기기 2대 수동 E2E 체크리스트** 실행·기록: P1 완료 판정 한 문장의 전체 경로. **수동으로 한정되는 것은 SIWA 시스템 sheet를 포함하는 실계정 E2E뿐입니다** — (a)(b)(c) 각 층의 자동 테스트는 A~E 각 묶음이 배치하고, F는 누락 audit과 최종 실행 기록을 소유합니다.
- **검증 3층 누락 audit**: A~E 각 묶음이 배치한 (a) client fixture, (b) backend provider·authz negative·DB transaction, (c) 배포 환경 병렬 race·stale-confirm smoke 테스트의 누락을 최종 점검합니다.
- **기록에는 app commit뿐 아니라 backend commit/deployment 식별자, schema migration version, 실행 환경과 cleanup 결과를 포함합니다.**
- P0.2 이월 실기기 gate 실행·기록: Calendar 권한 4-state, System Calendar editor, Data Protection, snapshot backup 포함 여부 문서화.
- 전체 회귀(package/unit/UI)와 Xcode Gate `full`(원격 실행이 불가능한 기간에는 동일 사양 local full 기록으로 대체하되 잠정 판정임을 명시).
- V3가 도입된 경우 golden fixture 최종 고정, 아니면 V2 golden 유지 확인.
- 문서 정합: README(제품 상태·known limitations), DESIGN_DECISIONS supersede 기록 정리, CONTRIBUTING milestone 참조, P1.x 후보 목록.

## P1 명시적 제외 (P1.x 이후)

- **Membership 이탈(leave/kick/role-transfer)과 그 cascade** — tombstone·history·마지막 organizer 규칙을 갖춘 전면 설계와 함께(V3 후보). P1은 가입만 지원.
- **Universal link 초대** — code flow로 검증 충분. global router 부재 결정의 해제도 이때.
- **Push notification과 `NotificationService`**, **local reminder** — backend event 발신 hook 포함.
- **Managed Apple Calendar export** — durable linkage가 필요하므로 heuristic으로 우회하지 않고 P1.x에서 정공 처리. P1 동안 현행 one-way export 유지.
- **MeetingSeries/반복 모임** — C·D의 실사용 조율 데이터로 승격 여부 재판단.
- **시간표 image/OCR import** — 수동 입력+sync로 검증 충분.
- 실시간 sync/WebSocket, 서버측 추천 순위 계산, busy revision/read-set의 durable 보존, Apple Calendar busy의 durable cache, offline mutation queue, 다른 구성원의 조율 화면 참여(availability 제출 UI·투표).
- RSVP·초대 응답 status의 participation 재결합 금지(기존 결정 유지). P0.1의 "Substitute/대타는 P1" 약속은 open participation 모델에서 **obsolete로 판정**하며, 필요해지면 별도 개념으로 재설계합니다.

## 이 계획이 supersede하는 기존 결정 (합의·기록 대상)

| 기존 결정 | 대체 | 시점 |
|---|---|---|
| production durable state는 app snapshot 하나가 authoritative (§8·§10) | 공유 상태 server authoritative, snapshot은 cache/offline representation | Gate 0 기록, A~D 구현 |
| 필수 email을 담은 단일 `UserProfile`과 V2의 전체 email 저장 | private account profile / public member summary 분리, member API에서 email·Apple subject 금지 (V3) | Gate 0-4, A~B |
| 외부 dependency 없음 (§4) | Gate 0-1에서 SDK 도입 결정 시에만 supersede | Gate 0 |
| Simulator 기준 signing team 미고정·임시 Bundle ID (§4) | Developer Program·SIWA capability·Bundle ID 확정 | Gate 0-2 |
| verified mock current user 전제 (§13) | 서버 provisioning 기반 실제 계정, `isVerified`=서버 인증 완료 | A |
| 권한 검증은 local product rule (§10) | 서버측 membership 기반 검증 ("실제 권한 검증은 P1 backend" 예약의 이행) | B·D |
| participation 전이 계약 (P0.3 C) | **의미 불변** — 동일 계약을 server command로 승격 (`capacityFull` 무변경, 명시적 `joinWaitlist` 유지) | D2 |

Substitute/대타 obsolete 판정도 DESIGN_DECISIONS에 함께 기록합니다.

## 위험과 완화

- **P1 core 전체가 backend 결합**: 좁은 endpoint 계약 + (a)층 deterministic fake로 서버/iOS 병렬 진행, 한 명의 backend 연속 소유를 역할 분담으로 합의. fake가 (b)·(c)층을 대체하지 못한다는 한계를 F의 audit이 점검.
- **confirm transaction의 서버 구현 복잡도**: required set 파생·busy 충돌·revision 비교·원자 확정이 한 transaction에 모입니다. Gate 0-1의 stack 선택에서 이 transaction 표현력을 필수 기준으로 삼습니다.
- **B~D 전환기 gating 누락 위험**: gating이 빠지면 서버 그룹 위에 local-only Event가 쌓여 D 전환 시 정합이 깨집니다. B acceptance에 gating 검증 포함.
- **탈퇴 요구의 scope 압력**: P1이 가입만 지원하므로 실사용 중 탈퇴 요구가 나올 수 있습니다. 그 경우에도 P1 내 즉흥 도입은 금지하고 P1.x 설계로 대응.
- **actor isolation**: 선제 refactor 금지, 실측 후 분리. 재검토 결론은 B에서 기록.
- **TestFlight를 P1 중간에 시작하는 경우**: 그 시점에 durable schema(V2 또는 도입된 V3)를 조기 고정해야 합니다.
- **UI test 부담**: auth·network가 새 테스트 차원을 추가합니다. (a)층 fixture test로 하한을 지키고, P1 신규 테스트의 gate 층 배치를 F에서 결정합니다. PR 자동 gate는 Linux Quick Gate뿐이므로 merge 전 Xcode Gate `unit` + provenance 기록 규율의 준수가 전제입니다.
- **Actions 사용량**: macOS runner는 10× 과금이라 full gate 1회(약 28분 실행)가 약 280 과금분을 소모합니다. `full`은 milestone 판정에 한정하고 평시에는 `unit`을 사용합니다. 소진 기간 운영은 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다. spending limit 상향, repo 공개 전환(Actions 무료), self-hosted runner는 Gate 0 전에 팀이 결정할 운영 선택지입니다.

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). CI는 두 workflow로 운영합니다: 모든 PR에서 자동 실행되는 **PR Quick Gate**(Ubuntu container의 diff hygiene + SchedulingEngine test)와 수동 dispatch **Xcode Gate**(`unit`: build + MoyeobaTests, `full`: 전체 test plan). 코드 PR은 merge 전 `pr_number`를 지정한 Xcode Gate `unit` 통과와 run URL 기록이 규율입니다([WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"). Actions를 실행할 수 없는 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 local 대체 검증을 적용합니다. 각 묶음은 다음을 추가합니다.

- A~E: Gate 0-7의 (a)층 client fixture test(네트워크 없이 Xcode Gate `unit`에서 실행)와 (b)층 backend test를 묶음 안에 배치. 실제 backend 대상 수동 E2E는 run·기기·backend deployment 기록으로 남깁니다.
- D: (b)층 동시성·negative test와 (c)층 실환경 race·stale-confirm smoke.
- F: 실계정 2개·실기기 2대 수동 E2E 체크리스트, 검증 3층 누락 audit, P0.2 실기기 gate, Xcode Gate `full` 전체 통과(원격 실행이 불가능한 기간에는 동일 사양 local full 기록으로 대체).

실행하지 않은 검증을 성공으로 기록하지 않습니다.
