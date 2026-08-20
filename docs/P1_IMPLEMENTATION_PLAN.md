# Moyeoba P1 구현 계획 — 실제 multi-user 제품 검증 (제안)

> **상태: 세 core member 합의 전 제안 초안입니다.** P1 범위는 [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §11에 따라 UI/UX Polish와 실제 사용자 검증 후 확정하며, 이 문서는 그 논의의 기준안입니다. 합의 시 이 안내를 제거하고 확정 계획으로 전환합니다.

이 문서는 P0.3 이후 P1의 목표, 실행 순서와 완료 기준을 정의합니다. P1은 기능을 넓게 추가하는 단계가 아니라 **"서로 다른 실제 사용자가 같은 그룹에서 시간을 공유하고 자동으로 일정을 조율할 수 있는가"**라는 핵심 가설을 가장 얇은 수직 경로로 검증하는 단계입니다.

- 제품 방향과 판단 기준: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md)
- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 완료된 P0.3 baseline: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md)
- P0.3 잔여 sign-off: [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

이 계획은 구체적인 Swift 파일 수나 type 배치를 고정하지 않습니다. 필요한 abstraction은 실제 사용처가 생기는 묶음에서 도입합니다.

> 개정 이력: 2026-08-20 초안 작성. 코드베이스 전수 감사(domain·persistence·repository·composition·scheduling·Calendar·UI/CI), 세 가지 순서 대안(backend-first / local-value-first / thin-vertical-slice) 비교, 계약 정합성·완결성 검증 2회와 팀 리뷰 2회를 반영해 작성. 같은 날 CI 2-workflow 개편(PR Quick Gate / Xcode Gate)과 `637f3e1` 대상 Xcode Gate `full` 결과를 검증·선행 조건 문구에 반영. 2026-08-21 Actions 사용량 소진에 따른 임시 운영 규율(merge-less queue·local 대체 검증·복구 시 일괄 검증)을 추가 — 사용량 복구 시 해당 절은 삭제.

## P1 완료 판정 (한 문장)

> **서로 다른 두 실제 계정이 같은 그룹에 가입하고, 각자의 busy 정보를 공유한 뒤, 같은 추천 결과를 바탕으로 일정을 확정하며, 양쪽 기기에서 동일한 활동과 participation 상태를 확인할 수 있다.**

이 문장이 실기기 두 대·실계정 두 개에서 성립하면 P1은 성공입니다. Universal link, push, Calendar 고도화, 정기 모임, OCR은 이 가설 검증에 필수적이지 않으므로 P1.x로 미룹니다.

## 시작 전 선행 단계 (P1 밖)

1. **P0.3 잔여 sign-off** ([P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md) "남은 최종 gate"): 원래 기준은 최신 `main`의 Xcode Gate(`level: full`) 전체 통과와 실제 VoiceOver 수동 확인입니다. `637f3e1` 대상 full run(2026-08-20)의 UI test 2건 실패는 test 준비 상태 판정 결함으로 확정되어 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 수정합니다(진단·실험 기록은 release gate 문서 소유). Actions 사용량 소진으로 원격 재검증이 불가능하므로 아래 "임시 운영 규율"의 대체 판정을 적용하고, 원격 full run 재실행과 VoiceOver 수동 확인은 보류 항목으로 이월합니다.
2. **UI/UX Polish + 사용자 검증**: 홈 3-섹션(내 그룹/예정된 활동/일정 조율 중) 재편과 화면 수 축소. Polish 착수 전 `EventBrowsingTabs.swift`(약 103KB)의 scheduling 생성 flow view·홈/모임 tab root를 동작 무변경 `refactor/` PR로 분리합니다(기존 UI 테스트 green이 acceptance). UI 테스트 20개의 identifier·navigation 재작성 비용과 P0.2 gate의 미체크 UX·접근성 항목 승계는 Polish에 편성합니다. Polish 빌드로 실제 사용자 검증을 실행·기록하고, 그 결과로 이 문서의 A~F 범위를 재확정합니다.

## 임시 운영 규율 — GitHub Actions 사용량 소진 기간

> **이 절은 임시 규율입니다. GitHub Actions 사용량이 복구되어 정상 CI 운영이 재개되면 아래 "복구 시 일괄 검증"을 수행한 뒤 이 절 전체를 삭제합니다.**

2026-08-20 macOS full gate 실행으로 Actions 사용량이 소진되어 required check인 Quick Gate를 포함한 모든 workflow가 실행되지 않습니다(job이 runner 배정 전에 거부됨). WORKFLOW의 "유료 plan을 필수 조건으로 만들지 않습니다" 원칙에 따라 다음으로 운영합니다.

- **Merge-less queue**: 이 기간에는 `main`에 merge하지 않습니다. local 전용 integration branch(`integration/pre-verified`, `origin/main`에서 시작, push하지 않음)에 review가 끝난 branch를 순서대로 local squash로 쌓고, 의존 작업은 그 tip에서 시작합니다. stacked PR 기본 금지에 대한 명시적 임시 예외이며 Issue에 한 줄로 기록합니다.
- **Queue 순서**: [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)(UI gate sheet 전환 대기) → Polish 선행 `refactor/` 분리 → Polish 이후 작업. #16이 UI test 파일을 선점하므로 순서를 바꾸지 않습니다.
- **Local 대체 검증**: Quick Gate 대체는 `git diff --check` + SchedulingEngine `swift test`, unit 대체는 `-only-testing:MoyeobaTests` 실행이며, 각 PR 본문에 실행 명령·결과·환경을 기록합니다. PR은 평소대로 올려 review만 진행하고 check 실패 상태로 둡니다(본문에 "CI 소진으로 dispatch 보류" 명시).
- **P0.3 sign-off 대체**: 원격 full gate 대신 최신 통합 상태에 대한 동일 사양(macOS 26.5·Xcode 26.6·iPhone 17 Pro/iOS 26.5) local full clean gate 실행·xcresult 기록을 판정 근거로 사용합니다(release gate 문서의 판정 문구 개정은 팀 합의 필요). 실제 VoiceOver 수동 확인은 보류 항목으로 유지합니다.
- **복구 시 일괄 검증**: queue의 PR을 순서대로 최신 `main`에 rebase → Quick Gate(자동, Linux 1×) → merge를 반복하고, Xcode Gate는 queue 마지막 PR에서 `unit` 1회 + 전체 merge 후 최종 `main`에서 `full` 1회로 한정합니다. **이 `full` 1회가 PR #16 수정의 유일한 원격 실검증이므로 복구 직후 최우선으로 수행합니다.**

## 계획 전제와 원칙

- **V3는 P1 시작 시점이 아니라 실제 durable shape 변경이 처음 생기는 PR에서 도입합니다.** P0.2의 원칙("실제 필요한 시점에만 explicit migration")을 그대로 적용합니다. V2에는 이미 `currentUserID`·users·groups·schedules·participantBusyIntervals·events·sessions가 있으므로, 서버에서 받은 실제 데이터를 V2 shape의 cache projection으로 저장하는 한 schema version을 올릴 이유가 없습니다. 현재 계획대로면 P1에서 V3가 아예 생기지 않을 수 있습니다. V3가 생긴다면 migration은 bootstrap이 아니라 **codec decode 경계**에서 수행합니다(version==2 payload를 보존된 V2 DTO 경유로 migrate해 `.loaded` 반환, V1 이하는 기존 `unsupportedVersion` 유지). → [AGENTS.md](../AGENTS.md) wire 경계 계약
- **Local persistence schema(V2/V3)와 backend API wire 계약은 별개입니다.** V2 canonical encode는 byte-강제 로컬 계약이며 network 전송 계약으로 재사용하지 않습니다. API DTO는 별도로 정의합니다.
- **Authority 전환**: 공유 상태(users, groups, membership, events, participation, sessions, 타인 busy interval)는 **server authoritative**, 기기 상태(auth credential, UI state, Calendar 권한, local cache, offline 표시)는 device 소관입니다. 로컬 `AppDomainSnapshot`은 source of truth에서 **offline/cache representation**으로 역할이 바뀝니다. 이는 기존 "production durable state는 하나의 app snapshot이 authoritative" 결정([DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §8·§10, [AGENTS.md](../AGENTS.md))의 명시적 supersede이며 Gate 0 합의 대상입니다.
- **서버측 SchedulingEngine은 만들지 않습니다.** 추천 계산은 클라이언트 engine이 계속 수행하고, hard constraint 보호는 D의 stale-availability guard(busy revision 검증)로 해결합니다.
- **snapshot blob LWW sync는 만들지 않습니다.** 임시 sync 계층을 만들었다가 걷어내는 이중 구현을 피하고, 첫 multi-user 쓰기부터 데이터 특성에 맞는 경계를 사용합니다: membership·participation·session 전이는 server command, 참가자별 busy interval은 단일 작성자 record + revision.
- Identity는 **Apple subject → 서버 mapping → 내부 UUID**로 유지합니다. Apple identifier를 domain identity로 만들지 않으므로 `GroupMember.userID`, `Event.creatorID`, participation 등 기존 UUID 계약은 변하지 않습니다.
- placeholder 금지, 미래 필드 선적재 금지, 필요 전 abstraction 금지 원칙은 P0과 동일하게 적용합니다. → [WORKFLOW.md](WORKFLOW.md)

## Gate 0 — A 착수 전 필수 결정 (세 core member 합의)

A 자체가 서버를 요구하므로 다음이 결정되기 전에는 A를 시작하지 않습니다.

1. **Backend stack**: 관리형 BaaS vs CloudKit vs 자체 서버. 기준: 3인 팀 운영 부담, Sign in with Apple 통합, D의 per-operation command(동시 참여 중재) 표현력, 서버측 권한 검증 가능성, **클라이언트 SDK 도입 여부**(도입 시 "외부 dependency 없음" 결정의 supersede 기록 필요).
2. **Auth/session 방식**: SIWA 단독 vs 병행. **Apple Developer Program 등록, signing team, SIWA capability, Bundle ID 최종 확정**(현행 "Simulator 기준 signing team 미고정"·임시 Bundle ID 결정의 해소)이 선행 조건.
3. **Authority supersede**: 위 "계획 전제" 절의 server/device authority 구분을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 supersede로 기록.
4. **API DTO 기본 계약과 cache consistency envelope**: cache에 포함하는 그룹은 "그룹 + 전체 membership + member profile"을 하나의 일관성 단위로 받고, 로컬 `users`는 내가 속한 그룹들의 member 합집합으로 구성합니다. `AppDomainSnapshot`의 closed-world invariant(참조 ID가 파일 안에 모두 존재)는 완화하지 않고 유지합니다.
5. **P0 demo snapshot 폐기 정책**: 실제 인증 최초 진입 시 기존 demo V2 snapshot은 실제 계정으로 승계하지 않고 폐기하며, 서버에서 provision된 현재 사용자로 빈 authenticated cache를 생성합니다(그룹 0개 상태는 현행 catalog 검증이 허용). demo root는 current user·schedule owner·membership·creator/participant가 얽힌 closed graph라 부분 치환이 불가능하고, 배포 전 prototype 데이터의 migration은 가치가 없습니다. 이 정책 덕분에 인증 도입에 V3도 migration도 필요하지 않습니다. **적용 범위는 production 최초 로그인 경로에 한정**하며, UI test harness(`MOYEOBA_SCENARIO` 등)와 unit test의 demo fixture는 그대로 유지합니다.
6. **`isVerified` 의미론**: P1에서 `isVerified`는 "서버 인증(provisioning) 완료"를 뜻하고, 학교 소속 인증은 명시적으로 범위 밖입니다. 현행 catalog invariant(currentUser는 verified)와 provisioning이 충돌하지 않도록 이 재정의를 기록합니다.

## 묶음 구조와 hard dependency

```text
[P0.3 sign-off] → [UI/UX Polish + 사용자 검증] → [Gate 0]
→ A Authentication + Account Bootstrap
→ B Group Backend Vertical Slice
→ C Multi-user Availability
→ D Server-authoritative Activity / Scheduling
→ E Invite-code UX
→ F P1 Release Gate
```

| 묶음 | 권장 branch | 핵심 책임 | Hard dependency |
|---|---|---|---|
| A | `feat/authentication` | SIWA + 서버 token 검증 + user provisioning + authenticated bootstrap | Gate 0 |
| B | `feat/group-backend` | 그룹 생성·code 가입·membership (server authoritative), consistency envelope cache | A |
| C | `feat/multi-user-availability` | 기본 시간표, busy publish/fetch, busy revision, engine 실데이터 입력 | B |
| D | `feat/server-activity-scheduling` | join/leave·waitlist·session·confirm의 server command 승격, stale guard, 동시성 test | C |
| E | `feat/invite-code-ux` | 초대 code 공유·입력 UX (+여유 시 local reminder) | B |
| F | `test/p1-release-gate` | 실계정 2개 E2E, P0.2 실기기 gate, 문서 정합, (도입 시) V3 고정 | A~E |

Backend 담당과 iOS 담당은 각 묶음에서 "실제 사용할 endpoint·DTO를 좁게 확정 → 서버는 실제 구현, iOS는 동일 계약의 deterministic fake response로 병렬 구현·테스트" 방식으로 진행할 수 있습니다. fake response는 즉시 test fixture로 사용되므로 placeholder가 아닙니다.

## 작업별 핵심 계약

### A — Authentication + Account Bootstrap (`feat/authentication`)

포함:

- Sign in with Apple → identity token → **서버 검증** → Moyeoba 계정 생성/조회 → app session 발급까지의 완결 flow. 클라이언트 credential 수령만으로 인증 완료로 간주하지 않습니다.
- 이름·이메일은 최초 authorization에만 제공되므로 provisioning 시 서버에 보존. session은 Keychain 소관이며 durable snapshot에 넣지 않습니다.
- Bootstrap 재정의: 현행 `.missing → 즉시 demo seed` 경로를 로그인/onboarding으로 대체. 로그인 성공 시 Gate 0-5 정책대로 demo snapshot을 폐기하고 provision된 사용자로 빈 authenticated cache 생성. 로그아웃·계정 전환 시 snapshot 처리 정책 포함.
- UI test 경로(in-memory·persistence fixture) 각각에 auth bypass 스위치 병행 추가.

제외: 그룹 기능 변경(B), 학교 인증, 소셜 로그인 추가.

Acceptance: 실기기에서 SIWA 로그인 → 서버 계정 생성 → 앱 재실행 시 session 유지 → 로그아웃 → 재로그인 완주. demo snapshot이 있던 기기에서 최초 로그인 시 폐기·재생성 경로 검증. 기존 테스트 회귀 green.

### B — Group Backend Vertical Slice (`feat/group-backend`)

포함:

- 서버 authoritative 그룹 생성(서버 발급 groupID), 초대 code 발급, code 입력 가입, membership·role 조회.
- Gate 0-4의 consistency envelope로 그룹 데이터를 fetch해 로컬 cache(V2 shape)에 반영. 반영은 기존 `LocalAppStore.transaction` 경유("server command 성공 → domain mapping → cache 1회 갱신").
- Repository actor isolation **재검토 수행·기록**: `@MainActor` async에서 `await`는 actor를 양보하므로 network I/O 자체는 문제가 아니며, CPU-heavy decode/mapping이 실측에서 문제가 될 때만 경계를 분리합니다. protocol 전면 annotation 제거 같은 선제 refactor는 하지 않습니다. → [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §P1 예약 항목의 이행
- 서버측 membership 기반 쓰기 권한 검증 시작("local product rule은 보안 경계가 아니다" 결정의 이행).

제외: availability sync(C), participation command(D), 탈퇴/강퇴 UI(cascade 의미론이 D의 server command와 함께 정의되기 전에는 노출하지 않음).

설계 항목(B 또는 D에서 확정): **membership 이탈 cascade** — 탈퇴·강퇴된 멤버가 creator인 active Event/coordinating session의 처리. 현행 domain에 정의가 없으므로 server command 도입 시 명시적으로 결정합니다.

Acceptance: 계정 2개로 생성 → code 가입 → 양쪽에서 같은 그룹·구성원·role 조회 E2E. cache 반영 후 `AppDomainSnapshot` invariant 전체 통과. deterministic fake 계약 테스트로 iOS 회귀 자동화.

### C — Multi-user Availability (`feat/multi-user-availability`)

포함:

- 내 기본 시간표(기존 Schedule CRUD)에서 파생한 **busy interval publish**와 그룹 구성원의 busy fetch. 타 구성원은 기존 `participantBusyIntervals` record로 수용하며 `invalidScheduleOwner` invariant는 유지합니다(개인 일정 원문은 본인만, 공유는 busy interval만 — P0.2 privacy 계약 유지). 본인 busy record의 sync round-trip은 ingest 필터로 처리.
- 참가자별 busy record에 **server revision** 부여 — D의 stale guard의 입력.
- SchedulingEngine 입력을 fixture가 아닌 실데이터로 전환. 세 policy(everyone/allOrganizers/maximizeAttendance)를 실데이터로 재검증.
- **Engine은 기본적으로 변경하지 않습니다.** 공유 데이터가 참가자별 busy interval인 한 현행 구조로 충분합니다. "수업이 있지만 이번엔 감", "비어 있지만 이번엔 안 됨" 같은 세션별 예외 의미가 사용자 검증에서 실제로 필요해질 때만 다중 override 일반화를 결정합니다(C의 decision gate). P0.3이 미룬 engine rename도 그 시점에 함께 처리합니다.

제외: 투표(vote) domain 개념 — 제품 방향은 저장된 시간표의 자동 비교이지 매 일정 재투표가 아니므로([PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §5·§9), 사용자 검증에서 필요성이 확인될 때 별도 검토. 타 구성원 시간표 원문 공유.

Acceptance: 계정 2개가 각자 시간표 입력 → 한쪽의 추천 결과에 상대 busy가 반영됨을 E2E로 확인. busy 외 원문이 wire에 실리지 않음을 계약 테스트로 고정. engine package 테스트 무변경 통과.

### D — Server-authoritative Activity / Scheduling (`feat/server-activity-scheduling`)

포함:

- `join`/`leave`, waitlist(신청·승인·offer·만료·승급), scheduling session 생성·재개·취소, confirm을 server command로 승격. 현행 `EventRepository.snapshot()`의 read-that-writes(조회 시 offer 만료·승급)와 device clock 규칙(offer 만료 now+24h 등)을 서버로 이관.
- **Stale-availability guard**: 추천 계산 시 사용한 참가자별 busy revision을 기억하고, confirm 시 서버가 revision 불변을 확인합니다. 변경되었으면 typed `staleAvailability`로 거부 → busy refetch → 추천 재계산. 세부: (a) revision은 참가자별 busy record 단위(그룹 단위 revision은 무관한 멤버 수정에도 false stale 유발), (b) confirm 검증 대상은 조율 대상 ∩ policy 파생 required set으로 한정하고 `maximizeAttendance`(required set 공집합)는 advisory로 처리, (c) `rescheduleOf` 세션 확정에도 동일 적용. 더 엄격한 변형(서버가 candidate range와 required 참가자의 현재 busy overlap만 검증)은 선택 사항이며, Top-3 ranking의 서버 재계산은 하지 않습니다.
- 동시성 test: "정원 1석에 두 계정이 동시에 join하면 한 명은 attending, 한 명은 waitlisted"를 deterministic fake server 통합 테스트로 고정하고 실서버로 확인.
- confirm의 원자성(Event 생성/시간 변경 + 세션 종결)을 서버 연산으로 보존.

제외: 실시간 push 반영(P1.x), offline mutation queue(offline은 read-only cache + 명시적 실패로 유지).

Acceptance: 위 동시성 test, stale guard 왕복(수정 → 확정 거부 → 재계산 → 확정) E2E, 기존 waitlist lifecycle 회귀, offline 시 typed error와 cache 표시.

### E — Invite-code UX (`feat/invite-code-ux`)

포함: B의 초대 code를 사람이 쓸 수 있게 하는 최소 UX — code 공유(share sheet), code 입력 가입 화면, 실패(만료·잘못된 code) 처리. 여유 시 이 기기가 이미 fetch한 확정 활동의 local reminder(선택 사항 — P1 완료 판정과 무관하며 P1.x로 미뤄도 됨).

제외: universal link/deep link, push notification, `NotificationService`(push와 함께 P1.x로 이동 — [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) §5의 "push가 도입되는 시점에 생성" 예약과 정합).

Acceptance: 계정 A가 code 공유 → 계정 B가 입력 → 가입 완료 E2E. 신규 화면의 접근성 audit 포함.

### F — P1 Release Gate (`test/p1-release-gate`)

- **실계정 2개·실기기 2대 수동 E2E 체크리스트** 실행·기록: P1 완료 판정 한 문장의 전체 경로. SIWA 시스템 sheet는 XCUITest 자동화가 불가하므로 이 E2E는 수동 script이며, 자동화는 deterministic fake 계약 테스트까지로 한정합니다.
- P0.2 이월 실기기 gate 실행·기록: Calendar 권한 4-state, System Calendar editor, Data Protection, snapshot backup 포함 여부 문서화.
- 전체 회귀(package/unit/UI)와 Xcode Gate `full` 실행·기록. CI의 Quick/`unit`/`full` 층 구조는 P0.3 후 CI 개편으로 이미 도입됐으므로, F에서는 P1에서 추가된 테스트(fake server 계약·동시성·통합)를 어느 층에 배치할지만 결정·기록합니다.
- V3가 실제로 도입된 경우에만 golden fixture 최종 고정. 도입되지 않았으면 V2 golden 유지 확인.
- 문서 정합: README(제품 상태·known limitations), DESIGN_DECISIONS supersede 기록 정리, CONTRIBUTING milestone 참조, P1.x 후보 목록.

## P1 명시적 제외 (P1.x 이후)

- **Universal link 초대** — code flow로 P1 검증 충분. global router 부재 결정의 해제도 이때.
- **Push notification과 `NotificationService`** — backend event 발신 hook 포함.
- **Managed Apple Calendar export** — export copy의 갱신·삭제에는 Event↔EKEvent identifier durable linkage가 필요하므로("식별자 미저장" 결정의 supersede + durable 변경) heuristic 매칭으로 우회하지 않고 P1.x에서 정공으로 처리. P1 동안 현행 one-way export 유지.
- **MeetingSeries/반복 모임** — C·D의 실사용 조율 데이터로 승격 여부 재판단.
- **시간표 image/OCR import** — 수동 입력+sync로 검증 충분.
- 실시간 sync/WebSocket, 서버측 SchedulingEngine, durable busy cache, offline mutation queue.
- RSVP·초대 응답 status의 participation 재결합 금지(기존 결정 유지). P0.1의 "Substitute/대타는 P1" 약속은 open participation 모델(미참여=record 부재)에서 **obsolete로 판정**하며, 필요해지면 별도 개념으로 재설계합니다.

## 이 계획이 supersede하는 기존 결정 (합의·기록 대상)

| 기존 결정 | 대체 | 시점 |
|---|---|---|
| production durable state는 app snapshot 하나가 authoritative (§8·§10) | 공유 상태 server authoritative, snapshot은 cache/offline representation | Gate 0 기록, A~D 구현 |
| 외부 dependency 없음 (§4) | Gate 0-1에서 SDK 도입 결정 시에만 supersede | Gate 0 |
| Simulator 기준 signing team 미고정·임시 Bundle ID (§4) | Developer Program·SIWA capability·Bundle ID 확정 | Gate 0-2 |
| verified mock current user 전제 (§13) | 서버 provisioning 기반 실제 계정, `isVerified`=서버 인증 완료 | A |
| 권한 검증은 local product rule (§10) | 서버측 membership 기반 검증 ("실제 권한 검증은 P1 backend" 예약의 이행) | B·D |
| `pending`/재투표 없는 단일 기기 participation 전이 | 동일 계약을 server command로 승격 (의미 불변) | D |

Substitute/대타 obsolete 판정도 DESIGN_DECISIONS에 함께 기록합니다.

## 위험과 완화

- **P1 core 전체가 backend 결합**: Calendar·sync engine이 빠지면서 backend-free 병렬 트랙이 줄었습니다. 완화 — 좁은 endpoint 계약 + deterministic fake로 서버/iOS 병렬 진행, 한 명의 backend 연속 소유를 역할 분담으로 합의.
- **stale guard 설계 오류**: revision 단위·검증 대상 한정을 D 계약에 고정했으며, 잘못 설계하면 false stale로 확정이 계속 거부되는 UX가 됩니다. D acceptance에 stale 왕복 E2E 포함.
- **membership 이탈 cascade 미정의**: B/D 설계 항목으로 명시. 정의 전에는 탈퇴 UI를 노출하지 않습니다.
- **actor isolation**: 선제 refactor 금지, 실측 후 분리. 재검토 결론은 B에서 기록.
- **TestFlight를 P1 중간에 시작하는 경우**: 그 시점에 durable schema(V2 또는 도입된 V3)를 조기 고정해야 합니다(배포 전 진화 전제의 소멸).
- **UI test 부담**: auth·network가 새 테스트 차원을 추가합니다. fake 계약 테스트로 하한을 지키고, P1 신규 테스트의 gate 층 배치를 F에서 결정합니다. PR 자동 gate는 Linux Quick Gate뿐이므로 merge 전 Xcode Gate `unit` + provenance 기록 규율의 준수가 전제입니다.
- **Actions 사용량**: macOS runner는 10× 과금이라 full gate 1회(약 28분 실행)가 약 280 과금분을 소모해 사용량을 빠르게 소진합니다. `full`은 milestone 판정에 한정하고 평시에는 `unit`을 사용하며, 소진 시 위 임시 운영 규율로 전환합니다. spending limit 상향, repo 공개 전환(Actions 무료), self-hosted runner는 Gate 0 전에 팀이 결정할 운영 선택지입니다.

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). CI는 P0.3 완료 국면의 개편으로 두 workflow로 나뉩니다: 모든 PR에서 자동 실행되는 **PR Quick Gate**(Ubuntu container의 diff hygiene + SchedulingEngine test)와 수동 dispatch **Xcode Gate**(`unit`: build + MoyeobaTests, `full`: 전체 test plan). 코드 PR은 merge 전 `pr_number`를 지정한 Xcode Gate `unit` 통과와 run URL 기록이 규율입니다([WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"). Actions를 실행할 수 없는 기간에는 위 "임시 운영 규율" 절의 local 대체 검증을 적용합니다. 각 묶음은 다음을 추가합니다.

- A~E: deterministic fake server 기반 계약·통합 테스트 — MoyeobaTests에 속하므로 자동 실행 지점은 Xcode Gate `unit`이며 네트워크 없이 실행 가능해야 합니다. 실제 backend 대상 수동 E2E는 run·기기 기록으로 남깁니다.
- D: 동시성 test(정원 race, stale confirm)와 서버 authoritative 전이의 회귀.
- F: 실계정 2개·실기기 2대 수동 E2E 체크리스트, P0.2 실기기 gate, Xcode Gate `full` 전체 통과(원격 실행이 불가능한 기간에는 동일 사양 local full 기록으로 대체).

실행하지 않은 검증을 성공으로 기록하지 않습니다.
