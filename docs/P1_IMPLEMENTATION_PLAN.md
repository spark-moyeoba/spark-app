# Moyeoba P1 구현 계획 — 실제 multi-user 제품 검증 (제안)

> **상태: 세 core member 합의 전 제안 초안입니다.** 2026-08-25 사용자 결정으로 P0.4 E external participant validation은 생략됐습니다. 이 계획은 P0.4 internal pre-validation observation과 외부 근거 부재 위험을 함께 입력으로 사용하며, 미검증 가설을 검증 결과로 간주하지 않습니다. 2026-08-21 승인 보류 리뷰의 blocking finding 11건을 반영해 개정했습니다. 합의 시 이 안내를 제거하고 확정 계획으로 전환합니다.

이 문서는 P0.4 이후 P1의 목표, 실행 순서와 완료 기준을 정의합니다. P1은 기능을 넓게 추가하는 단계가 아니라 **"서로 다른 실제 사용자가 같은 그룹에서 시간을 공유하고 자동으로 일정을 조율할 수 있는가"**라는 핵심 가설을 가장 얇은 수직 경로로 검증하는 단계입니다. 여기서 **얇음은 기능 surface와 provider-specific 구현 기제를 최소화한다는 뜻**이며, 포함한 경로의 authz·privacy·freshness·isolation·atomicity 결과 계약을 완화한다는 뜻이 아닙니다.

- 제품 방향과 판단 기준: [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md)
- 공통 작업·파일 구성·agent 규칙: [WORKFLOW.md](WORKFLOW.md)
- 제품·architecture·domain 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)
- 완료된 P0.3 baseline: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md)
- P0.3 잔여 sign-off: [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md)
- 선행 단계 P0.4 계획: [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)
- CI 사용량 소진 기간 임시 운영: [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md) (복구 시 폐기)
- 기여자가 먼저 읽을 요약: [../CONTRIBUTING.md](../CONTRIBUTING.md)

이 계획은 구체적인 Swift 파일 수나 type 배치를 고정하지 않습니다. 필요한 abstraction은 실제 사용처가 생기는 묶음에서 도입합니다.

> 개정 이력: 2026-08-20 초안 작성(코드베이스 전수 감사, 세 순서 대안 비교, 계약·완결성 검증 2회, 팀 리뷰 2회 반영). 같은 날 CI 2-workflow 개편과 `637f3e1` full run 결과 반영. 2026-08-21 임시 CI 운영 규율 추가 후, 승인 보류 리뷰(blocking 11건)을 세 차례 반영 — Event 전체 command와 D1/D2 gating, 동시 join 의미 유지, confirm hard-constraint, private/public profile과 A의 V3, fail-closed auth/cache 상태표, live catalog, busy freshness·publish repair, membership 이탈 제외, backend 검증 3층·운영 provenance를 확정. 후속 scope 리뷰에 따라 P1을 **thin but correct**로 재정렬하고, V2 demo identity의 실제 account silent migration과 cross-store activation manifest를 제거했으며, provider-independent 결과 계약과 Gate 0에서 정할 구현 기제를 분리했습니다. UI/UX Polish는 P0.4로 분리하고 임시 CI 규율은 CI_OUTAGE_LEDGER로 이관했으며 문서 merge 순서는 ledger → P0.4 → P1입니다(PR #16 merge와 P0.3 actual sign-off는 별도 선행 gate). 2026-08-25 external P0.4 E 생략 결정과 E 전 internal observation 10건을 handoff 표로 반영하고, 근거가 없는 Schedule import는 P1에서 제외했습니다. 같은 날 다관점 review의 확정 finding을 반영해 `updateDetails` capacity/waitlist 계약, takeover 시 busy 보존, confirm coverage guard, invite 원문 lifecycle, 묶음별 session fencing, B/E UI 소유권, 계정 삭제 distribution gate와 V2→V3 default-discard supersede를 명시했습니다.

## P1 완료 판정 (한 문장)

> **서로 다른 두 실제 계정이 같은 그룹에 가입하고 각자의 busy 정보를 공유한 뒤, session owner가 계산한 추천으로 일정을 확정하면, 양쪽 기기에서 동일한 확정 Event와 participation 상태를 확인할 수 있다.**

추천 계산은 session owner(creator)의 기기에서 수행됩니다 — 이는 현행 owner-only 세션 계약과 일치하며, 다른 구성원의 조율 화면 참여는 P1 범위가 아닙니다. Universal link, push, Calendar 고도화, 정기 모임, OCR은 이 가설 검증에 필수적이지 않으므로 P1.x로 미룹니다.

## 시작 전 선행 단계 (P1 밖)

1. **P0.3 잔여 sign-off**: 현재 `main`의 [P0_3_RELEASE_GATE.md](P0_3_RELEASE_GATE.md) "남은 최종 gate"는 아직 원격 full 통과와 실제 VoiceOver 확인을 요구합니다. `637f3e1` 대상 full run의 UI test 2건 진단과 수정 기록은 아직 [PR #16](https://github.com/spark-moyeoba/spark-app/pull/16)이 소유하므로, **PR #16 merge 뒤 최신 `main`의 release-gate 기록을 기준으로 P1 문서를 rebase한 후에만 P1을 merge**합니다. 첫 실패는 test 준비 상태 판정 결함으로 확정됐고 둘째는 동일 계열로 추정되며, 두 자리 모두 PR #16이 수정합니다. Actions 사용량 소진 기간의 동일 사양 local full clean gate 기록은 **sign-off 완료가 아니라 잠정 계속(provisional continuation) 판정**이며, 원격 Xcode Gate `full` 재실행 전까지 P0.3 완료를 선언하지 않습니다. 실제 VoiceOver 수동 확인은 Actions 소진과 무관한 별도 보류 항목입니다. 이 기간의 운영 규율과 검증 provenance는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다.
2. **P0.4 — UI/UX Polish + external E 예외 종결**: 범위·순서·원래 완료 기준은 [P0_4_IMPLEMENTATION_PLAN.md](P0_4_IMPLEMENTATION_PLAN.md)가 소유합니다. 2026-08-25 사용자 결정으로 최소 3명 external validation은 실행하지 않고, E 전 internal observation·UI-only 수정과 **외부 근거 없음**을 아래 handoff 표에 함께 전달합니다. Schedule 재입력 부담은 미측정이므로 Gate 0 item 5는 optional import를 열지 않고 default discard로 고정합니다.

P1 Gate 0의 조사·결정안 작성은 즉시 시작할 수 있습니다. 다만 A production code 착수 전에는 P0.3 actual sign-off, P0.4 code queue의 원격 gate 복구 계획과 아래 handoff에 대한 세 core member 합의를 기록해야 합니다. External E는 다시 필수 선행조건으로 취급하지 않되, 실행하지 않은 사용자 검증을 성공으로 기록하지 않습니다.

## P0.4 internal pre-validation handoff

| # | E 전 observation | 판정·P0.4 처리 | P1 반영 위치 |
|---|---|---|---|
| 1 | 홈 `내 그룹` 진입을 버튼으로 인지하기 어려움 | 실제 discoverability 문제로 판정해 group label·chevron·전체 tappable row와 접근성 assertion으로 수정 | A의 인증 bootstrap·B의 live catalog 이후에도 같은 진입 단서를 유지하고 F 회귀에서 확인 |
| 2 | 장소를 지도·길찾기와 연결 | 구조화 location과 외부 연동이 필요한 새 기능 | **P1.x** location/map vertical slice 후보. P1 core Event wire에 사용하지 않는 미래 필드를 선적재하지 않음 |
| 3 | Galaxy 사용자의 공유 flow 참여가 어려움 | backend/auth가 전제되는 companion client 요구 | P1 core API 결과 계약을 iOS UI에 불필요하게 결합하지 않되 **Web/Android client 자체는 P1.x** |
| 4 | 활동 시작 전 알림 설정 필요 | permission·scheduling·backend event hook이 필요한 기능 | **P1.x** push/local reminder와 `NotificationService` 후보 유지 |
| 5 | 가능 시간을 한 칸씩 바꾸기 번거로움 | 일정별 automatic/직접 가능/직접 불가능 override는 존재하며 적용 범위 copy를 수정. drag/range 필요성은 미검증 | C·D2에서 `이 일정에만 적용` 의미와 기존 override 순서를 보존. **Drag/range·다중 cell 편집은 P1.x** 후보 |
| 6 | 정기 모임 생성 기능을 찾지 못함 | 현 domain에 없는 recurring Event 요구 | **P1.x** `MeetingSeries`/반복 모임 후보 유지 |
| 7 | 별도 주최자 영역의 가치가 낮음 | 주최자 identity는 유지하되 활동 정보 안의 compact metadata로 수정 | D1·D2 서버 전환 뒤에도 creator/role 의미와 compact hierarchy를 유지하고 F에서 회귀 확인 |
| 8 | 참가자 명단보다 참여 CTA가 과도하게 강조됨 | 상태별 CTA 우선은 유지하고 중복 문구 제거, 현재 사용자 우선 정렬·role·checkmark를 추가 | D2 participation 전환 뒤에도 현재 사용자·`운영진/구성원`·참여 의미를 유지. 미참여는 record 부재이므로 빨강/초록 불참 status를 추가하지 않음 |
| 9 | 그룹 만들기·참여하기 CTA가 없음 | P0.4에는 실제 command가 없어 의도적으로 제외 | **P1 core B**에서 group create/join command와 최소 group-create CTA, **E**에서 invite-code 입력·공유 UX로 완결 |
| 10 | 시간표가 반복 입력과 전체 파악에 불리함 | 재입력 시간·오입력·도움 필요 여부를 external E에서 측정하지 않아 미검증 | C는 기존 Schedule CRUD의 account 격리·busy sync만 소유. 다중 요일·반복 입력 UX·OCR은 **P1.x**이며 legacy V2 import 근거로 사용하지 않음 |

이 표의 1·7·8은 이미 반영한 UI의 회귀 조건이고 9는 P1 core 범위입니다. 나머지는 기록된 요구이지만 external 반복성·우선순위를 검증하지 않았으므로 P1 core 완료 판정을 넓히지 않습니다.

## 계획 전제와 원칙

- **V3는 A umbrella의 persistence sub-bundle에서 두 독립 envelope로 도입합니다.** `DeviceAccountStoreV3`(account-keyed Schedule과 필요한 device recovery metadata, legacy V2가 존재하면 device-global discard disposition)와 `ServerProjectionCacheV3`(private account projection + shared users/groups/events 등)는 물리적으로 분리해 독립 decode·atomic replace·corruption domain을 가집니다. Cache purge/corruption은 device store bytes에 닿지 않고, device store corruption은 Schedule을 자동 삭제하지 않는 recovery로 갑니다. **Legacy V2는 demo identity에 묶인 prototype root이므로 silent/automatic/explicit data-migration source로 사용하지 않습니다.** V2 decoder·canonical golden은 legacy 인식과 회귀 fixture로만 보존합니다. 기본 경로는 인증된 내부 account UUID로 빈 `DeviceAccountStoreV3`와 legacy digest의 discard disposition을 원자적으로 만들고, `ServerProjectionCacheV3`는 서버의 complete projection으로 독립 bootstrap한 뒤 두 envelope의 composition invariant가 통과한 runtime root만 공개합니다. Cross-store staging generation·activation manifest·V2/V3 혼합 복구는 만들지 않습니다. 각 V3 envelope의 canonical encode·golden은 실제 shape를 도입하는 sub-bundle에서 고정합니다. 이 default-discard는 P0.3 E의 "V3는 migration 또는 typed unsupported" 결정을 P1의 미배포 demo V2에 한해 대체하는 계약이므로 Gate 0과 아래 supersede 표에 명시적으로 기록합니다. → [AGENTS.md](../AGENTS.md) wire 경계 계약
- **Local persistence schema(V2/V3)와 backend API wire 계약은 별개입니다.** V2/V3 canonical encode는 byte-강제 로컬 계약이며 network 전송 계약으로 재사용하지 않습니다. API DTO는 별도로 정의합니다.
- **Authority 전환**: 공유 상태(users, groups, membership, events, participation, sessions, 타인 busy interval)는 **server authoritative**, 기기 상태(auth credential, UI state, Calendar 권한, local cache, offline 표시)는 device 소관입니다. 개인 Schedule **원문은 device-only**로 유지하고 서버에는 파생 busy projection만 보냅니다(P0.2 privacy 계약 유지). 실제 인증 뒤 새로 작성한 V3 Schedule만 account별로 격리 보존하고 signed-out·다른 account에서는 절대 노출하지 않습니다. P1 core에는 계정 삭제 command/UI가 없으므로 이 Schedule을 제거하는 production 경로도 만들지 않으며, Gate 0 item 9의 distribution gate를 지킵니다. 이 보존 규칙은 legacy V2 demo Schedule에 적용하지 않습니다. P1은 account당 active authoring device 1개만 허용해 동시 Schedule authoring을 막고, 새 device 로그인 뒤 이전 session의 read/write authority가 즉시 효력을 잃어야 합니다. Raw Schedule transfer·merge는 P1.x로 제외합니다. 이는 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) "P0.2 — 지속 가능한 로컬 제품"과 [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md) "Persisted schema 전략"의 single-root authority를 명시적으로 supersede하며 Gate 0에 기록합니다.
- **서버측 SchedulingEngine(추천 순위 계산)은 만들지 않습니다.** Top-3 ranking은 클라이언트 engine이 계속 수행합니다. 단, **confirm 시점의 hard constraint 검증은 서버의 필수 책임입니다**: 서버가 세션과 role에서 required set을 직접 파생해 candidate와 해당 참가자들의 현재 busy 충돌을 검사합니다(D 참조). 이는 순위 재계산이 아니라 확정 invariant 검증입니다.
- **snapshot blob LWW sync는 만들지 않습니다.** membership·participation·session·Event 전이는 server command, 참가자별 busy interval은 단일 작성자 record + revision입니다.
- Identity는 **Apple subject → 서버 mapping → 내부 UUID**로 유지합니다. Apple identifier를 domain identity로 만들지 않으므로 `GroupMember.userID`, `Event.creatorID`, participation 등 기존 UUID 계약은 변하지 않습니다. Apple subject는 서버 내부 값이며 group/member API 응답에 노출하지 않습니다.
- placeholder 금지, 미래 필드 선적재 금지, 필요 전 abstraction 금지 원칙은 P0과 동일하게 적용합니다. → [WORKFLOW.md](WORKFLOW.md)

## Gate 0 — A 착수 전 필수 결정 (세 core member 합의)

A 자체가 서버를 요구하므로 다음이 결정되기 전에는 A를 시작하지 않습니다.

1. **Backend stack과 capability mapping**: 관리형 BaaS, CloudKit + 필요한 trusted compute, 자체 서버를 후보로 비교합니다. 아래 auth/session·transaction·authz 항목은 모든 후보가 만족해야 할 **observable capability gate**이지 custom backend 구현을 미리 선택한 것이 아닙니다. Gate 0은 각 결과를 provider-native primitive와 Moyeoba application layer 중 어디서 보장하는지, 실제 negative·retry·transaction test를 어디서 실행하는지 표로 고정합니다. 충족하지 못하는 후보는 제외하고, 클라이언트 SDK를 도입하면 "외부 dependency 없음" 결정의 supersede를 기록합니다.
2. **Identity/auth-session 계약과 provider realization**: **Apple Developer Program 등록, signing team, SIWA capability, Bundle ID 최종 확정**이 선행 조건입니다. 고정 결과는 다음과 같습니다: trusted backend가 Apple identity token의 JWK rotation 대응 서명과 `iss/aud/exp/nonce/sub` 및 login-attempt nonce replay를 검증하고, Apple `sub`를 서버 내부 account UUID에 idempotently mapping하며, actor는 매 authenticated request에서 credential/provider mapping으로 서버가 직접 유도합니다. P1은 account당 active authoring session 1개를 유지하고 새 device 로그인은 이전 session의 일반 read/write를 credential 만료 전이라도 typed `sessionRevoked`로 거부합니다. Credential은 ThisDeviceOnly protected storage에 두고 expiry·renewal·revoke가 bounded되며, logout은 local fail-closed와 remote revoke가 response loss·offline·process kill 뒤에도 cache를 다시 열지 않고 수렴해야 합니다. **Access/renewal credential의 형식·TTL, rotation/reuse detection, active-session fencing, logout retry/status proof와 durable cleanup state의 정확한 구현은 선택 provider에 맞춰 Gate 0에서 확정**합니다. 최초 authorization의 name/email payload는 identity 증거로 신뢰하지 않고, response loss·nil 재시도에서도 같은 `sub` provisioning을 재개하며 nil이 기존 값을 덮어쓰지 않습니다. 저장된 display name이 없으면 onboarding에서 보완하고 private email은 V3에서 optional로 허용합니다. 위 고정 결과와 선택한 realization을 claim·lifecycle·takeover·Keychain failure negative/retry test로 각각 고정합니다.
3. **Authority supersede**: 위 "계획 전제" 절의 server/device authority, 두 V3 corruption domain과 account-scoped Schedule 보존 규칙을 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 기록. Logout cache purge와 cache corruption cleanup은 device store를 열거나 쓰지 않습니다. Server projection replace는 composition 검증에 필요한 matching device-store revision을 **읽을 수는 있지만 device store bytes를 쓰거나 삭제하지 않으며**, account mismatch에서는 해당 Schedule을 잠근 채 올바른 account session에서만 다시 엽니다. Device store corruption은 cache refetch로 성공 처리하지 않고 별도 recovery를 표시합니다.
4. **API·profile 계약**:
   - **Profile privacy 분리**: private authenticated account profile(본인 optional email 등)과 public member summary(표시 이름·role 수준)를 분리하고, **group/member API 응답에 email과 Apple subject를 금지**합니다. 현행 `UserProfile`은 email이 필수이고 V2가 모든 사용자의 email을 저장하므로, member summary 기반 cache shape는 A의 **V3 도입 사유**입니다.
   - 로컬 `users` 구성: **`{currentUser} ∪ 소속 그룹 전체 member 합집합`**. currentUser를 항상 포함해야 그룹 0개 로그인 직후에도 catalog invariant(currentUser ∈ users)가 성립합니다.
   - **Mutation 최소 계약**: **wire에는 `actingUserID`를 두지 않습니다** — actor는 서버가 session에서만 유도하며, 현행 repository의 actingUserID 인자는 network 경계에서 소멸합니다. 모든 typed reject는 domain mutation 0회입니다. 응답 유실이 중복 resource를 만들 수 있는 create와 confirm은 authenticated operation scope에서 successful result가 멱등해야 하며, same successful key/same payload는 같은 resource를 반환하고 same key/different payload는 typed conflict입니다. Group join은 membership unique constraint와 semantic replay, busy publish는 선택 provider의 ordered replace/CAS로 각각 해결합니다. 그 밖의 command에 필요한 idempotency 범위·retention·storage는 실제 endpoint와 provider를 고른 뒤 Gate 0에서 최소화합니다. 모든 reject를 장기간 terminal replay하는 공통 journal은 P1 요구가 아닙니다. Commit 여부가 불명확한 success는 재전송으로 단정하지 않고 authoritative read/status로 reconcile합니다.
   - **Projection/cache 결과 계약**: account-scoped server projection은 complete envelope와 **old/equal/new 상태를 안전하게 판정할 수 있는 provider freshness proof**를 가져야 합니다. 구체 형식은 monotonic revision, provider change token + request generation, 또는 동등한 CAS가 될 수 있으며 opaque ETag만으로 순서를 추정하지 않습니다. Partial command response는 cache에 직접 적용하지 않고 complete projection fetch를 유도하며, 알려진 older response가 newer cache를 덮어쓰면 안 됩니다. Newer projection은 mapping·검증한 뒤 serialized composition coordinator에서 matching device-store revision을 잡아 `AppDomainSnapshot` candidate를 구성·전체 invariant 검증하고, 성공한 candidate에 한해서만 **server cache envelope를** 1회 atomic replace합니다. Replace 완료 뒤 device-store revision이 같으면 candidate를 UI에 한 번 publish하고, 달라졌으면 최신 Schedule로 다시 compose·검증한 root만 publish합니다. Server mapping·projection invariant·cache disk replace 실패는 memory/root/local revision을 바꾸지 않고 `remoteCommitted/cacheStale`로 분류합니다. Cache replace 전후의 device-store read/decode·Schedule composition 실패는 runtime root를 publish하지 않고 `deviceStoreRecovery`로 분류하며, 이미 교체된 server cache는 그대로 둘 수 있지만 authoritative refetch를 Schedule 복구로 사용하지 않습니다. Response 전 timeout·cancel은 commit 여부를 단정하지 않고 authoritative status/refetch로 수렴합니다. Projection proof, restart reconciliation, 필요한 operation metadata의 정확한 shape는 Gate 0에서 provider와 endpoint별로 확정하며 미래 필드를 V3에 선적재하지 않습니다. A에서 실제 사용하지 않는 durable state가 필요해지면 해당 묶음은 명시적 새 schema version과 migration을 소유합니다.
   - **Consistency envelope**: cache에 포함하는 그룹은 "그룹 + 전체 membership + member summary"를 하나의 일관성 단위로 받습니다. `AppDomainSnapshot`의 closed-world invariant는 완화하지 않습니다.
   - **Apple Calendar trust boundary**: Apple Calendar busy는 P0.2처럼 device-side candidate **hard feasibility와 ranking**에 반영하고 availability override도 같은 engine 의미를 유지합니다. 다만 Calendar busy는 서버에 전송·저장하지 않으므로 server confirm이 보안상 강제하는 hard constraint는 published Schedule busy에 한정합니다. 조작 client의 Calendar conflict를 서버가 독립 검증하지 못하는 점은 P1의 의도된 privacy/trust-boundary 제한이며 Gate 0과 README known limitation에 기록합니다. 이를 허용하지 않기로 합의하면 C 착수 전에 별도 동의·coverage·revision을 갖춘 Calendar busy publish로 범위를 명시적으로 확장해야 합니다.
5. **P0 demo snapshot disposition — default discard 확정**: External E를 생략해 Schedule 재입력 부담을 측정하지 않았으므로 explicit import를 P1에 추가할 근거가 없습니다. 실제 인증 최초 진입에서 legacy V2 전체를 화면에 한 frame도 공개하지 않고, 인증 account의 **빈 Schedule + fresh server projection**으로 시작합니다. Demo root는 demo UUID에 닫힌 users/groups/events/participation/session graph이므로 실제 Apple account UUID로 remapping하지 않습니다. `DeviceAccountStoreV3`의 첫 atomic replace에 빈 authenticated Schedule과 device-global `discarded(sourceV2Digest)` disposition을 함께 commit하고, 그 뒤 V2 삭제는 best effort로 수행합니다. Cleanup 실패가 재노출로 이어지면 안 되며 users/groups/events/participation/sessions/busy/cache도 import하지 않습니다. UI/unit test의 demo fixture와 frozen V2 decoder·golden은 유지합니다. 이후 import 요구를 재검토하려면 실제 근거, 사용자 consent, 별도 schema·migration 결정을 새로 고정해야 합니다.
6. **Profile verification 제거**: `isVerified`는 V3 private account profile과 public member summary에 싣지 않고 domain에서도 제거합니다. Provisioning·로그인 여부는 auth/bootstrap state가 소유하며 profile boolean으로 중복 표현하지 않습니다. Frozen V2 DTO는 기존 `isVerified` key와 golden bytes를 decode 대상으로만 보존합니다. 현행 `DemoCatalog.currentUserNotVerified` guard와 ProfileTab의 학교 이메일 인증 badge는 A의 bootstrap/persistence sub-bundle에서 제거합니다. 학교 인증이 필요해지면 별도의 명시적 `schoolVerificationStatus`로 설계합니다.
7. **테스트 전략 3층 확정**: (a) client transport/DTO/error fixture test(결정적, 네트워크 없음), (b) backend provider·authz negative·DB transaction test, (c) 배포 환경에서의 실제 병렬 race·stale-confirm smoke test. 각 층의 실행 위치와 기록 방식을 stack 선택과 함께 확정합니다.
8. **Backend 운영·검증 provenance와 연속 소유**: backend source repository와 primary owner/backup, schema migration 도구·version·rollback 책임, ephemeral local/CI DB 또는 emulator의 seed/reset, deterministic clock, secret·JWK test fixture 관리, 실제 test command·CI workflow, deploy environment와 deployment identifier를 Gate 0 산출물로 고정합니다. 순차 hard dependency인 A sub-bundle~D2의 묶음별 기간 추정, primary owner 부재 시 handoff 조건과 backend review 가능 시간을 함께 기록해 단일 담당 공백으로 전체 경로가 멈추지 않게 합니다. 실제 credential·invite code·email은 source, fixture와 log에 남기지 않습니다.
9. **계정 삭제와 distribution gate**: P1 core는 membership 이탈·former-member/tombstone/history 재설계를 제외하므로 계정 삭제 command/UI도 포함하지 않습니다. 현재 [App Review Guideline 5.1.1(v)](https://developer.apple.com/app-store/review/guidelines/#data-collection-and-storage)는 account creation을 지원하는 앱에 in-app account deletion을 요구하고 [Guideline 2.2](https://developer.apple.com/app-store/review/guidelines/#beta-testing)는 TestFlight build도 App Review Guidelines 준수를 전제로 하므로, **P1은 local development/Ad Hoc 검증으로 한정하고 TestFlight·App Store 배포를 시작하지 않습니다.** 외부 beta 배포를 P1 중간에 시작하려면 그 전에 계정·SIWA token·device Schedule·busy/profile/membership/Event/session history의 삭제 또는 법적 보존 결과, 마지막 organizer와 closed-world invariant를 함께 설계한 별도 blocking scope를 합의·구현·검증해야 합니다. 단순 membership leave나 account disable을 삭제로 간주하지 않습니다.
10. **A executable decomposition**: A는 하나의 branch/PR이 아니라 umbrella입니다. Gate 0은 선택한 provider와 item 5 정책에 맞춰 **2~3개의 executable sub-bundle**로 실제 branch, 책임, production 사용 지점, acceptance·recovery test와 merge 순서를 확정합니다. 권장 책임 경계는 (a) identity/provisioning/session, (b) 두 V3 store·legacy disposition, (c) bootstrap/logout/cache composition이며 provider에 따라 인접 경계를 합칠 수 있습니다. 각 sub-bundle은 placeholder 없이 안전한 실행 상태로 끝나야 하고, B는 마지막 A sub-bundle merge 뒤에만 시작합니다.

## 묶음 구조와 hard dependency

```text
[P0.3 provisional continuation]
├→ [P0.4 Polish + internal observation / external E 생략] ─┐
└→ [P0.3 실제 sign-off] ────────────────────────────────────┴→ [Gate 0]
→ A umbrella: Gate 0에서 2~3 executable sub-bundle로 분해
→ B Group Backend Vertical Slice
→ C Multi-user Availability
→ D Server-authoritative Events & Scheduling (D1 → D2)
→ E Invite-code UX
→ F P1 Release Gate
```

| 묶음 | 권장 branch | 핵심 책임 | Hard dependency |
|---|---|---|---|
| A (umbrella) | Gate 0에서 2~3개 확정 | identity/session, V3 authority, authenticated bootstrap/logout을 executable sub-bundle로 분리 | Gate 0 |
| B | `feat/group-backend` | 그룹 생성·code 가입·membership(server authoritative), live catalog·refresh 계약 | 마지막 A sub-bundle |
| C | `feat/multi-user-availability` | 기본 시간표, busy publish/fetch, busy read-set(coverage+revision), engine 실데이터 입력 | B |
| D1 | `feat/server-events` | Event 조회·public create/updateDetails/cancel 서버 전환 + internal reschedule primitive | C |
| D2 | `feat/server-scheduling` | participation·waitlist·session·confirm 서버 전환과 stale guard | D1 |
| E | `feat/invite-code-ux` | 초대 code 공유·입력 UX | B |
| F | `test/p1-release-gate` | 실계정 2개 E2E, 검증 3층 누락 audit, P0.2 실기기 gate, active durable schema 최종 확인 | 모든 A sub-bundle~E |

Backend 담당과 iOS 담당은 각 묶음에서 "실제 사용할 endpoint·DTO를 좁게 확정 → 서버는 실제 구현, iOS는 동일 계약의 deterministic fake response로 병렬 구현·테스트" 방식으로 진행할 수 있습니다. Fake response는 즉시 test fixture로 사용되므로 placeholder가 아닙니다. 단 fake는 Gate 0 item 7의 (a)층일 뿐이며 (b)·(c)층을 대체하지 않습니다.

## 작업별 핵심 계약

### A — Authentication + Account Bootstrap (umbrella)

A는 단일 `feat/authentication` mega-PR이 아닙니다. Gate 0 item 10에서 2~3개의 실제 branch로 나누며, 아래 항목은 그 sub-bundle들이 함께 완성할 umbrella 계약입니다. 기본 분리 후보는 **identity/provisioning/session → V3 authority/legacy disposition → bootstrap/logout/cache composition**이고, 선택 provider가 자연스럽게 제공하는 경계에 따라 인접 둘을 합칠 수는 있지만 A 전체를 하나로 합치지는 않습니다. 각 sub-bundle은 다음 bundle이 실제 production path에서 소비할 수 있는 안전 상태와 자기 acceptance test를 함께 남깁니다.

포함:

- Sign in with Apple → identity token → **trusted backend 검증** → Moyeoba 계정 생성/조회 → 선택 provider의 app session 수립까지의 완결 flow. 클라이언트 credential 수령만으로 인증 완료로 간주하지 않습니다. 이름·email은 최초 authorization에만 제공되므로 provisioning 시 서버에 보존하고, active credential은 protected storage 소관입니다.
- **인증·cache 상태표를 다음과 같이 고정하고 구현합니다** (현행 bootstrap은 인증 확인 없이 snapshot을 먼저 공개하며 persistence에 purge 계약이 없음):
  - credential 없음 → cache를 화면에 노출하지 않는 signed-out 상태
  - 유효한 active session authority + server-cache account 일치 → cache 표시 후 refresh. Offline이면 **matching cache만 read-only**로 허용하고 모든 mutation을 명시적으로 거부
  - active authority 만료 → renewable authority가 있어도 offline에서는 cache를 열지 않음(no offline grace). Online renewal 성공 뒤에만 matching cache 공개
  - legacy V2 demo snapshot 또는 다른 account의 V3 cache → 화면에 한 frame도 공개하지 않음. V2는 Gate 0-5 disposition 전까지 quarantine하고, 다른 account의 shared projection은 격리·전체 교체. 보존 대상 Schedule은 authenticated V3 account의 것에 한정
  - revoked/invalid session → 즉시 fail-closed UI, credential 제거 시도, shared cache quarantine·purge. 삭제 실패가 있어도 cache UI를 다시 열지 않고 다음 bootstrap에서 재시도
  - logout → UI를 먼저 fail-closed로 잠그고 active credential을 일반 read/write에서 즉시 사용할 수 없게 하며 shared cache를 quarantine·purge. Remote revoke 결과가 불명확하거나 offline·kill이 발생해도 signed-out UI를 되돌리거나 cache를 다시 열지 않고, 선택 provider의 Gate 0 cleanup/status 계약으로 terminal 상태에 수렴. Credential/cleanup 실패는 locked recovery에서 재시도
  - device-only Schedule → logout·shared-cache purge 후에도 **authenticated V3 account**의 protected storage에 보존하고 signed-out/다른 account에서 미노출. P1에는 제거 command/UI가 없으며 외부 배포는 Gate 0 item 9로 차단
- Bootstrap 재정의: `.missing → 즉시 demo seed` 경로를 로그인/onboarding으로 대체. 인증 account의 빈 device store와 fresh server projection을 독립 생성·복구하고, Persistence에 server-cache purge/quarantine, account-scoped Schedule load/atomic replace와 두 store composition 계약을 추가합니다.
- Private account/public member projection, `DeviceAccountStoreV3`·`ServerProjectionCacheV3` 분리, legacy V2 detection/quarantine/default discard와 두 envelope canonical golden을 담당 sub-bundle에서 구현합니다. Legacy Schedule extraction·owner 재귀속·import UI는 만들지 않으며 shared graph도 import하지 않습니다.
- V3/domain에서 `isVerified`를 제거하고 학교 이메일 인증 badge를 삭제합니다. 로그인 표시는 필요하면 auth/bootstrap state에서 유도하며 profile field로 복원하지 않습니다. V2 codec·golden의 legacy key는 그대로 보존합니다.
- UI test 경로(in-memory·persistence fixture) 각각에 auth bypass 스위치 병행 추가. Bypass는 `#if DEBUG` test composition root와 explicit launch argument에서 fake session/transport로만 동작하고 Release build와 production Keychain/backend에서는 무시됩니다.

제외: 그룹 기능 변경(B), 학교 인증, 소셜 로그인 추가.

Acceptance: Gate 0에서 확정한 각 A sub-bundle이 자기 production 사용 지점과 acceptance를 갖고 순서대로 merge 가능함. 전체 A 기준으로 상태표의 각 상태와 logout partial-failure·account switch·kill/relaunch 전이가 test로 고정됩니다. Invalid signature/audience/expiry/nonce/replay, 선택한 renewal/revoke 구현, duplicate provisioning·response loss·nil profile, concurrent second-login에서 active authoring session 하나만 남는지, second-device login 뒤 **아직 만료되지 않은 이전 credential이 A가 실제 도입한 authenticated account/bootstrap endpoint에서 `sessionRevoked`로 거부되는지**를 backend negative/retry test로 검증합니다. B·C·D1·D2가 도입하는 endpoint별 fencing은 각 묶음 acceptance가 소유합니다. Logout request 미도달·commit 후 response loss·offline·cleanup 경계 kill/relaunch에서도 UI는 계속 signed-out이고 cleanup용 authority가 일반 read/renewal에 사용되지 않으며 provider 계약의 terminal revoke/expiry로 수렴합니다. 실기기에서 로그인 → 재실행 session 유지 → offline read-only → 로그아웃 → 재로그인을 완주합니다. Default discard에서는 legacy V2가 노출·상속되지 않고 실제 account의 empty Schedule/fresh projection으로 시작합니다. 빈 authenticated Schedule과 `discarded(sourceV2Digest)` atomic replace 직전/직후, V2 cleanup 직전/직후 crash를 주입하고 재실행에서도 V2가 재노출되지 않음을 검증합니다. 최초 bootstrap은 (a) device-store write/readback 성공 뒤 cache fetch/write 실패, (b) cache write/readback 성공 뒤 device-store create/readback 실패, (c) 두 store 성공 뒤 composition/publish 전 crash를 각각 주입합니다. 성공한 store는 rollback·삭제하지 않고 실패한 쪽만 재시도하며, V2 fallback·혼합 공개 없이 두 최신 envelope의 composition 검증 전 runtime root publish는 0회입니다. 다른 account cache 미노출, authenticated V3 Schedule 격리 보존, Release auth bypass 무효화를 확인합니다. **Server cache 파일 corruption·purge 뒤 device Schedule bytes가 동일하게 남고 refetch로 복구되며, device store corruption은 Schedule을 자동 삭제하지 않고 recovery에 도달**하는 integration test를 통과합니다. Frozen V2 decoder/golden bytes와 두 V3 envelope golden을 보존하고 V3 private/public profile·group/member API forbidden-key test에서 `isVerified`가 없음을 고정합니다.

### B — Group Backend Vertical Slice (`feat/group-backend`)

포함:

- 서버 authoritative 그룹 생성(서버 발급 groupID), 초대 code 발급, code 입력 **가입**, membership·role 조회. Gate 0-4의 mutation·projection 계약(idempotency·revision·응답 역전·cache failure, wire `actingUserID` 금지) 적용. B는 기존 `내 그룹` 진입점 안에 그룹 이름을 입력해 `createGroup`을 호출하는 최소 create CTA/form까지 소유하고, invite code 입력·공유 UI는 E가 소유합니다.
- **Create/join 예외와 권한 계약**: `createGroup`은 authenticated actor에게 허용하고 group과 actor의 organizer membership을 한 transaction에서 생성합니다. `joinByCode`는 authenticated nonmember가 valid code로 호출할 수 있으며 member membership을 원자 upsert합니다. 동일 actor의 재가입·응답 유실 재시도는 기존 membership을 반환합니다. 이 두 command를 제외한 group-scoped read/write는 session actor의 membership을 요구하고, invite 발급·rotation·revoke는 organizer-only입니다. Role은 서버가 부여하며 클라이언트가 지정하지 않습니다.
- **Invite code lifecycle**: group마다 **7일 TTL의 active reusable code는 최대 1개**입니다. Rotation·revoke 시 이전 code는 즉시 무효화하고, TTL 이후 `expired`, 명시적 폐기 후 `revoked`, 형식·값 오류는 `invalid`, 제한 초과는 `rateLimited(retryAfter)` typed error를 반환합니다. 입력은 ASCII uppercase로 canonicalize하고 공백·hyphen을 제거합니다. 서버는 CSPRNG로 최소 64-bit entropy를 가진 code를 생성하고 server secret 기반 HMAC만 저장하며 source·log·analytics에는 원문을 남기지 않습니다. **발급/rotation 응답에서만 원문을 한 번 반환하고 projection·read endpoint·device/server cache에는 저장하지 않습니다. E의 share action은 organizer-only rotation을 매번 실행해 새 원문을 받은 뒤 share sheet를 열며, 이전 code는 즉시 `revoked`가 됩니다.** Rotation commit 뒤 response loss가 나면 원문 재조회는 불가능하고, authoritative status로 active code metadata만 확인한 뒤 다시 rotation합니다. Account+IP 기준 10분 동안 invalid 시도 5회 뒤 rate-limit하고, 동일 code 동시 join과 already-member replay를 DB/idempotency test로 고정합니다. E의 code 입력 UX는 이 normalization과 typed error를 그대로 소비합니다.
- **Live catalog**: 현행 `AppEnvironment.catalog`는 생성 시점의 불변 복사본이라 cache 교체가 화면에 반영되지 않습니다. B에서 (a) AppEnvironment와 repository가 동일한 committed catalog source를 읽도록 재구성, (b) cache commit 시 관찰 가능한 catalog revision 발행, (c) detail 화면은 캡처한 `Group` 값이 아니라 `groupID`로 최신 값을 재해석, (d) server refresh 시점 계약: bootstrap, foreground 진입, 화면 재진입, command 성공 직후, 명시적 retry. Push가 없는 P1에서 두 기기가 수렴하는 시점은 이 refresh 계약이 정의합니다.
- Cache 반영은 "server command 성공 → complete projection mapping·검증 → serialized coordinator가 device-store revision을 잡고 compose·전체 invariant 검증 → `ServerProjectionCacheV3` 1회 atomic replace → device revision 재확인·필요 시 최신 Schedule로 재compose → `LocalAppStore`에 완성된 root 1회 publish" 순서입니다. Server-cache replace가 실패하면 device store를 쓰지 않고 `remoteCommitted/cacheStale`로 authoritative refetch에 수렴합니다. Device-store read/compose 실패는 cache replace 전이면 cache를 교체하지 않고, replace 뒤 재확인에서 발생하면 최신 cache를 유지한 채 `deviceStoreRecovery`로 전환합니다.
- Repository actor isolation **재검토 수행·기록**: `await`는 actor를 양보하므로 network I/O 자체는 문제가 아니며, CPU-heavy decode/mapping이 실측에서 문제가 될 때만 경계를 분리합니다. 선제 protocol annotation 제거는 하지 않습니다.
- 서버측 create/join 예외와 그 밖의 membership 기반 read/write 권한 검증을 함께 완결.
- **B~D 전환기 gating**: 실제(서버) 그룹에 대해 **D1 완료 전까지 Event 쓰기, D2 완료 전까지 participation·waitlist·SchedulingSession 쓰기**를 인증 사용자에게 노출하지 않습니다. D1 기간에는 서버 그룹의 세션 생성이 여전히 gated이므로 D1의 Event 취소가 연동 종결할 coordinating 세션이 존재하지 않고, cancel↔세션 종결 cascade는 D2에서 서버 transaction으로 완결됩니다.

제외:

- **Membership 이탈(leave/kick/role-transfer) 전체 — P1 제외.** 현행 root invariant는 과거·취소 Event의 creator/participant와 confirmed/cancelled 세션 target까지 현재 group member일 것을 요구하고 마지막 organizer 이탈은 Group invariant를 깨뜨리므로, 이탈은 former-member/tombstone·history·waitlist·busy/profile 제거·마지막 organizer 규칙을 갖춘 전면 설계(필요 시 V4)와 함께 P1.x에서 도입합니다. P1은 가입만 지원합니다.

Acceptance: 계정 A가 B의 create CTA로 그룹을 만들고, 계정 B의 가입은 (b)층 backend/integration harness가 raw issuance response의 code를 사용하며, 양쪽 app이 refresh 계약 시점에 같은 그룹·구성원·role을 조회하는 E2E를 통과합니다. **B 시점에는 아직 code 입력 화면이 없으므로 이 검증을 수동 UI code-join E2E로 기록하지 않으며, 최초 수동 2계정 code flow는 E가 소유합니다.** Cache 반영 후 `AppDomainSnapshot` invariant 전체 통과. Create/join exception, organizer-only invite 관리, nonmember/cross-group read/write, forged actor/role, invalid/expired/revoked/rate-limited code와 canonicalization·HMAC forbidden-log를 (b)층 negative/contract test로 고정. Share/rotation마다 이전 code가 즉시 revoked되고 raw code가 발급 응답 밖의 read/projection/cache/log에 없으며 response loss 뒤 재조회되지 않음을 검증. Second-device login 뒤 아직 만료되지 않은 이전 credential의 group read/write와 invite rotation은 `sessionRevoked`로 거부되고 mutation 0회임을 확인합니다. Same key/same payload replay, same key/different payload conflict, concurrent duplicate, timeout·cancel·relaunch after remote commit, older/equal/newer projection response, mapping·invariant·cache disk failure와 forced refetch를 (a)·(b)층에서 검증. Cache replace 전·직후 device read failure와 compose 중 Schedule revision 변경은 runtime root를 잘못 publish하거나 refetch loop로 숨기지 않고 각각 recovery 또는 최신 Schedule 재compose로 수렴함. 서버 그룹에서 Event/SchedulingSession 쓰기 진입점이 노출되지 않음을 확인(B~D 전환기 gating).

### C — Multi-user Availability (`feat/multi-user-availability`)

포함:

- 내 기본 시간표(기존 Schedule CRUD)에서 파생한 **busy interval publish**와 그룹 구성원의 busy fetch. `invalidScheduleOwner` invariant는 유지합니다(개인 일정 원문은 본인만, 공유는 busy interval만 — P0.2 privacy 계약 유지). 본인 busy record의 sync round-trip은 ingest 필터로 처리.
- **Remote busy의 저장 경계 확정**: 타 구성원 busy는 availability read의 transient 응답으로만 소비하며 `ServerProjectionCacheV3`나 `DeviceAccountStoreV3`에 저장하지 않습니다. P1에는 offline remote-busy 표시 consumer가 없고 stale record는 추천에도 사용할 수 없으므로 V3에 사용처 없는 durable state를 선적재하지 않습니다. Fresh 응답을 기존 adapter가 요구하는 in-memory `participantBusyIntervals` shape로 매핑하되 persisted cache를 부분 patch하지 않습니다. 추천 계산은 exact requested coverage에 대해 모든 target이 fresh response의 explicit-empty 또는 intervals로 존재하고 그 requested coverage가 각 record coverage에 완전히 포함될 때만 시작하며 missing·coverage gap은 typed `availabilityIncomplete`로 거부합니다.
- **Publish 실패·재실행 복구 결과**: 각 Schedule commit은 **빈 Schedule을 포함한 현재 coverage 전체**의 busy projection을 만들고, 최신 local intent가 response loss·offline·process kill 뒤에도 authoritative self-read와 비교되어 필요하면 repair되어야 합니다. 서버는 선택 provider의 ordered replace/change token/CAS로 알려진 이전 intent와 takeover 전 session의 publish가 최신 projection을 덮지 못하게 합니다. Bootstrap·foreground에서는 unresolved publish journal 자체의 존재가 아니라 **현재 local projection과 authoritative self record의 mismatch/missing**을 repair trigger로 사용합니다. 이미 일치하면 새 mutation을 만들지 않고, 빈 projection은 missing이 아니라 explicit-empty record입니다. 현재 local projection과 server freshness proof가 일치하기 전에는 추천·confirm을 막습니다. Exact operation/generation/journal shape는 Gate 0에서 provider와 함께 정하고, A가 실제로 사용하지 않아 V3에 넣지 않은 durable state가 필요하면 C가 명시적 새 schema version과 migration을 소유합니다. 이는 general offline mutation queue가 아니라 single-writer derived projection repair입니다.
- **새 device takeover 결과**: active session takeover 뒤 이 기기에 해당 account의 V3 Schedule이 없고 server self busy record는 존재하면, 기존 server busy를 자동으로 explicit-empty로 덮지 않습니다. 서버 record는 그대로 유지하고 앱은 `scheduleTakeoverRequired`로 추천·confirm을 차단합니다. 사용자가 "이 기기에서 시간표 다시 시작"을 명시적으로 선택해 이전 busy를 대체한다는 안내를 확인하고 local Schedule을 commit하면 그 projection의 full replace가 성공한 뒤에만 차단을 해제합니다. 그 전까지 이전 device credential의 publish는 `sessionRevoked`로 거부됩니다. 최초 account처럼 local Schedule과 server record가 모두 없는 경우에만 initial empty full replace를 자동 생성합니다.
- **Availability API authz·shape 계약**: publish actor는 session에서만 유도하고 wire의 `publisherID`·`actingUserID`를 금지합니다. Read는 requester가 속한 group 하나와 그 group의 현재 member subset만 허용하며 nonmember·cross-group·arbitrary participantID를 거부합니다. 응답은 top-level `requestedCoverage`와 참가자별 `participantID + recordCoverage + explicit-empty와 missing의 구분 + revision/freshness proof + requestedCoverage로 잘린 intervals`를 구분해 반환하고, requester 자신의 record에는 현재 local projection과 대조 가능한 fingerprint 또는 provider freshness proof를 함께 돌려줍니다. "조회 요청 구간"과 "server record가 실제로 보장하는 구간"을 하나의 coverage 필드로 합치지 않습니다. "빈 시간표"와 "아직 publish 안 함"을 구분하지 못하면 추천이 침묵 속에서 왜곡됩니다.
- **Busy freshness는 추천과 결합할 transient read-set입니다**: fresh API response의 참가자별 `requestedCoverage + observedRecordCoverage + revision/freshness proof` map만 adapter 입력으로 넘기고 durable snapshot에 저장하지 않습니다. Current user는 unresolved mismatch가 없고 현재 Schedule에서 계산한 projection과 fresh self proof가 일치할 때만 해당 self revision을 사용합니다. 하나라도 불일치하면 typed `busyPublishPending`으로 추천·confirm을 막고 status reconciliation 또는 publish 완료 후 다시 fetch합니다. Persisted cache record로 self freshness를 복원하지 않습니다. 세션 재개 시 exact coverage refetch·추천 재계산하는 실제 flow는 session server 전환과 함께 D2에서 엽니다.
- SchedulingEngine adapter 입력을 fixture가 아닌 fresh API data로 연결하고 세 policy를 contract/integration test에서 재검증합니다. **C에서는 서버 그룹의 SchedulingSession 생성·갱신·조회·재개와 추천 UI를 열지 않습니다.**
- **Engine은 기본적으로 변경하지 않습니다.** P0.4 internal observation은 한 칸 순환의 조작 비용만 제기했고 external 반복성은 검증하지 않았습니다. P1 core는 일정별 기존 override 의미와 `이 일정에만 적용` copy를 보존하며, drag/range·다중 cell 편집이나 engine 일반화는 P1.x의 새 decision으로 미룹니다.

제외: 투표(vote) domain 개념(제품 방향은 자동 비교 — [PRODUCT_DIRECTION.md](PRODUCT_DIRECTION.md) §5·§9), 타 구성원 시간표 원문 공유, busy revision/read-set의 durable 보존, 서버 그룹의 실제 추천·session resume UI(D2).

Acceptance: 계정 2개가 각자 시간표 입력·publish → 상대 account가 exact requested coverage busy를 fetch하고 adapter/engine contract test에서 상대 busy가 입력에 반영됨. 이때 서버 그룹의 SchedulingSession repository call·추천/resume CTA는 계속 0회/미노출입니다. Default-discard **최초 account**의 empty Schedule도 edit 없이 initial full replace를 생성해 remote read에서 missing이 아닌 explicit-empty가 됩니다. Unchanged relaunch는 authoritative self-read가 matching임을 확인하면 publish를 늘리지 않고, offline relaunch도 mutation을 만들지 않습니다. Remote busy가 두 V3 envelope에 저장되지 않음, fresh availability 응답의 cache 부분 patch 금지, requestedCoverage와 recordCoverage 분리, exact coverage·coverage gap, explicit-empty·missing을 (a)층 fixture/forbidden-key test로 고정합니다. Current Schedule publish mismatch가 unresolved이거나 fresh self proof와 current projection이 다르면 `busyPublishPending`으로 adapter 진입을 거부하고 matching 상태에서만 허용합니다. Schedule commit 뒤 publish 실패·timeout·kill/relaunch가 authoritative self-read와 repair로 수렴하고, 알려진 older response·과거 authenticated session·낮은 ordering token이 current projection을 덮어쓰지 않음을 (a)·(b)층에서 검증합니다. 다른 device takeover는 기존 server busy를 자동 wipe하지 않고 `scheduleTakeoverRequired`에 머물며, 명시적 takeover+새 Schedule full replace 뒤에만 추천을 허용합니다. 그 사이 원 device와 이전 credential의 busy publish/read는 `sessionRevoked`로 거부되고 mutation 0회이며, 원 device 복귀도 새 active-session fencing과 같은 takeover 규칙을 따릅니다. Forged publisher, nonmember·cross-group read, 다른 group/arbitrary participantID를 (b)층 negative test로 거부합니다. C 전후 적용 schema의 golden byte와 forbidden keys가 유지되고, busy 외 Schedule 원문이 wire에 실리지 않습니다. Engine package 테스트는 무변경 통과합니다.

### D — Server-authoritative Events & Scheduling

D1·D2는 **별도 branch·별도 acceptance의 순차 PR**입니다(`feat/server-events` → `feat/server-scheduling`). D1이 열어도 되는 표면과 D2까지 gated로 남는 표면을 아래에 명시합니다.

**D1 — Event read model과 public mutation의 서버 전환** (`feat/server-events`)

- Event **조회**와 public repository mutation — `create`(활동 직접 생성), `updateDetails`, `cancel` — 을 server command로 전환합니다. `updateDetails`는 details-only command로 축소하지 않고 현행 P0.3 C 계약 전체를 D1이 소유합니다: waitlist expiry/seat reconcile 뒤 capacity가 `reservedSeatCount`보다 작아지는 축소는 `eventCapacityExceeded` 무변경으로 거부하고, capacity를 제거하면 모든 `.waitlisted` record를 `.attending`으로 승격하며 waitlist/offer를 비웁니다. 이 전이는 Event detail·participants·waitlist를 한 transaction에서 commit합니다. Low-level `reschedule`은 server-internal transaction primitive로만 이관하고 HTTP/SDK/iOS repository route에는 노출하지 않으며 D2 confirm만 호출합니다. Direct client 호출은 route 부재 또는 typed `notFound`로 거부합니다. Participation만 옮기고 생성·수정을 local에 남기는 부분 전환은 하지 않습니다.
- B gating 중 Event read·직접 create·details edit·cancel만 UI에 엽니다. **현재 reschedule 화면은 후보 계산 전에 SchedulingSession을 생성·갱신하므로 reschedule CTA는 D2까지 gated**로 유지하고, D1의 internal primitive는 backend contract test에서만 검증합니다. Participation(join/leave)·waitlist·session 생성·재개 CTA도 D2까지 gated입니다.
- D1 기간 server group에는 coordinating session 생성 경로가 없으므로 Event cancel의 연동 session 집합은 공집합입니다. D2에서 session을 열 때 cancel command를 `0 or 1 coordinating session` 종결과 같은 server transaction으로 승격해 현행 cascade를 완결합니다.
- D1 acceptance: 서버 그룹에서 Event read·직접 create·updateDetails·cancel이 서버 경유로 완주하고 internal reschedule primitive의 backend contract가 통과함. Seeded waitlist/offer state를 사용한 (b)층 backend test에서 capacity 축소의 `reservedSeatCount` guard와 무변경, capacity 제거의 대기자 전원 승격·queue/offer 제거·단일 commit을 고정합니다. Client transport/repository에 reschedule route가 없고 조작한 direct request도 Event를 바꾸지 않음. Second-device login 뒤 이전 credential의 Event read/public mutation은 `sessionRevoked`로 거부되고 mutation 0회임을 확인합니다. Reschedule·participation·waitlist·session CTA가 노출되지 않고 직접 생성 Event의 participants=[creator] 규칙이 유지됨.

**D2 — Participation·waitlist·session·confirm** (`feat/server-scheduling`)

- `join`/`leave`, waitlist(신청·승인·offer·만료·승급), session 생성·재개·취소, **reschedule UI**, confirm을 server command로 전환. 현행 `snapshot()`의 read-that-writes(조회 시 offer 만료·승급)와 device clock 규칙(offer 만료 등)을 서버로 이관. Event cancel은 관련 coordinating session 0개 또는 1개를 같은 transaction에서 종결.
- **Reschedule target 계약**: reschedule session의 create/update/refresh에서 client가 보낸 targetParticipantIDs를 신뢰하지 않고 서버가 target Event의 current `.attending` set을 직접 파생해 session target에 저장합니다. Recommendation 준비 응답은 이때의 `targetParticipationRevision`을 transient guard로 반환하며 local V3에는 저장하지 않습니다. 새 Event session의 사용자 선택 target은 별도 membership validation을 유지합니다.
- **동시 join 계약 — P0.3 C participation 계약을 그대로 유지합니다**: 정원 1석에 두 사용자가 동시에 join하면 서버가 한 명만 `joined`로 중재하고, 다른 한 명은 **상태 무변경의 typed `capacityFull` 결과**를 받습니다(participant record 부재). 이후 그 사용자가 **명시적으로 `joinWaitlist`를 실행해야** `.waitlisted`가 됩니다. 자동 waitlist 전환은 도입하지 않습니다(도입하려면 P0.3 C의 명시적 supersede가 선행 조건).
- **Transaction/isolation 결과 계약**: D2의 participation·waitlist·session·Event mutation은 concurrent command가 같은 logical state를 기준으로 중재되어 좌석 이중 배정·lost update·부분 confirm을 만들지 않아야 합니다. Gate 0에서 선택 provider의 serializable transaction, row lock, revision CAS 또는 동등 primitive 중 최소 구현을 고정합니다. Confirm은 operation scope, session, group membership/role, target Event와 participation revision, 모든 target busy version을 하나의 isolation boundary에서 읽고 **successful idempotency result를 Event/session과 같은 commit**에 기록합니다. Successful replay는 actor와 operation scope를 인증한 뒤 mutable session lifecycle 검사보다 먼저 같은 Event를 반환합니다. Waitlist expiry·offer·seat reconcile도 같은 결과 경계에서 read-that-writes와 join/leave/offer response가 좌석을 이중 배정하지 않게 합니다.
- **Confirm은 하나의 서버 transaction으로 다음을 모두 수행합니다**:
  1. Authenticated actor와 operation scope를 확인하고 same key/same digest의 **successful** result가 있으면 session state를 다시 검사하지 않고 같은 Event를 반환
  2. Actor가 session owner이고 session이 coordinating인지, group membership·role이 유효한지, reschedule target Event가 존재하며 같은 group의 active·upcoming Event인지 서버 상태에서 검증
  3. Candidate의 finite/order, Asia/Seoul same-day, exact duration, 30분 정렬, scheduling scope 포함 여부와 absolute deadline을 검증. 이어 모든 target에 대해 candidate가 제출된 `availabilityReadSet.requestedCoverage`와 `observedRecordCoverage` 양쪽에 완전히 포함되는지 검증
  4. Reschedule이면 recommendation 때 받은 `targetParticipationRevision`을 비교하고 current `Event.attending` set과 session target set의 equality를 확인합니다. 불일치하면 busy 검증 전에 거부하고, owner의 명시적 session refresh command가 current attending set을 서버에서 다시 파생해 target set을 갱신한 뒤 busy refetch·추천 재계산
  5. Busy·session·membership revision 확인 — 추천 계산 시 사용한 **모든 target의 availabilityReadSet**(`requestedCoverage + observedRecordCoverage + revision/freshness proof`) 중 observed record coverage와 revision을 현재 server busy record의 coverage와 revision에 비교해 추천 신선도를 보호. `requestedCoverage`는 server record와 equality 비교하지 않고 candidate containment와 recommendation 당시 coverage completeness를 증명하는 조회 구간으로 사용
  6. 세션 policy와 group role에서 **required set을 서버가 직접 파생**하고(클라이언트 required set/feasible flag 불신), read-set이 일치할 때만 required 참가자의 current busy hard conflict를 검증. Session owner의 validated `availabilityOverrides`는 P0.2와 같은 순서인 busy merge·buffer 뒤 30분 cell mask로 owner의 **서버에 publish된 Schedule busy**에만 적용합니다. Apple Calendar busy는 정상 client의 device-side hard feasibility/override에는 계속 포함하지만 server hard constraint/read-set에는 포함하거나 전송하지 않습니다. Required set이 비는 `maximizeAttendance`에서는 non-required target busy 충돌을 허용
  7. Event 생성(또는 internal reschedule primitive를 통한 시간 변경), session 종결, successful idempotency result를 원자적으로 commit
- **Confirm error taxonomy와 우선순위**: actor가 존재를 볼 수 없는 random ID·다른 group의 session/Event는 항상 `notFound`, 같은 visible group에서 owner/role만 부족하면 `permissionDenied`이며 이 검사를 통과한 뒤에만 lifecycle 오류를 반환합니다. Lifecycle 위반은 `sessionNotCoordinating`, deadline은 기존 `sessionDeadlineExpired`, reschedule target은 기존 `rescheduleEventNotFound`·`rescheduleEventMismatch`·`rescheduleEventNotActive`·`rescheduleEventNotUpcoming` 의미를 보존합니다. Candidate는 `invalidConfirmationInterval`·`confirmationCrossesSeoulDate`·`confirmationDurationMismatch`·`confirmationOutsideSchedulingScope`(30분 grid 포함)와 submitted requested/observed coverage 밖의 `confirmationOutsideAvailabilityCoverage`를 구분합니다. Reschedule participation revision/attending-set 불일치는 current busy version 비교보다 먼저 `staleParticipation`, current record coverage/revision과 observed read-set 불일치는 required-busy conflict보다 먼저 `staleAvailability`, read-set이 일치한 상태의 current required-busy 충돌은 `requiredParticipantUnavailable`입니다. Deadline은 명시적 refresh/cancel, target unavailable은 세션 cancel/활동 복귀, stale participation은 session target refresh 후 busy refetch·추천 재계산, stale availability는 busy refetch·추천 재계산으로 복구합니다. 모든 거부 경로는 Event/session mutation 0회이며 현재 authoritative state를 기준으로 평가합니다. Reject의 durable replay는 P1 공통 요구가 아니고, payload 수정·재계산 뒤 client는 새 operation key를 사용합니다.

제외: 실시간 push 반영(P1.x), offline mutation queue(offline은 read-only cache + 명시적 실패).

D2 acceptance: 계정 2개의 fresh busy가 실제 추천 UI에 반영되고, session 생성 → 종료 전 이탈 → 재개 시 exact coverage refetch·추천 재계산 → confirm과 reschedule/cancel cascade가 서버 경유로 완주. 조작 client가 reschedule create/update에서 attending organizer를 빼거나 non-attending member를 넣어도 서버가 current attending set으로 정규화함. 동시 join 중재가 (b)층 DB transaction test와 (c)층 실환경 race smoke로 고정("1명 joined, 1명 capacityFull 무변경"). Stale confirm 왕복(수정 → typed 거부 → 새 key로 재계산·확정) E2E. Random ID, 다른 group의 실제 ID, same-group nonowner/role 부족의 error precedence와 무변경을 negative test로 고정. Owner/state/target/scope/deadline/grid/same-day/duration/required-busy와 submitted requested/observed coverage 밖 candidate를 보낸 조작 client가 보존된 typed error로 거부되고 각 오류에서 Event/session mutation 0회임을 검증. Candidate는 모든 target의 두 coverage에 포함되어야 하며, recommendation 뒤 current record coverage가 축소·확대되거나 revision이 바뀌면 `staleAvailability`로 거부합니다. Reschedule 추천 뒤 participant join/leave 양쪽에서 `staleParticipation`이 busy 오류보다 먼저 나고, session target refresh·busy refetch 뒤 current attending 전체를 검증해 확정함. Deadline refresh/cancel과 target-unavailable cancel/복귀 UX를 구분하고, read-set stale와 required-busy conflict가 동시에 존재하면 `staleAvailability`가 우선함. Matching revision의 owner Schedule override candidate는 허용하고 같은 raw busy를 override하지 않은 required participant에게는 거부하며, client/server shared fixture가 merge·buffer→cell-mask 순서를 고정함. 정상 client는 required owner의 Apple Calendar busy 후보를 override 없이는 추천하지 않고, Calendar busy/metadata forbidden-wire fixture는 유지하며, server confirm이 published Schedule busy만 독립 검증한다는 의도된 한계를 backend test와 README에 기록함. `maximizeAttendance`의 non-required busy는 허용하되 stale all-target revision은 거부됨. Exact **successful** confirm replay는 이미 confirmed인 session lifecycle 검사보다 먼저 같은 Event를 반환하고 same successful key/different payload는 conflict임. Second-device login 뒤 이전 credential의 confirm은 `sessionRevoked`로 거부되고 Event/session/idempotency mutation 0회임을 확인합니다. Confirm과 concurrent busy publish/session cancel/Event cancel·두 confirm·participant join/leave, **D1 `updateDetails` capacity 축소/제거와 concurrent join/leave/offer response**, waitlist reconcile과 concurrent join/leave/offer response race를 (b)층 provider isolation test와 (c)층 실환경 smoke로 검증. 기존 waitlist lifecycle과 P0.3 scheduling·reschedule 흐름 회귀 green.

### E — Invite-code UX (`feat/invite-code-ux`)

포함: B의 초대 code를 사람이 쓸 수 있게 하는 최소 UX — organizer가 공유할 때마다 B의 rotation command로 새 원문을 받아 여는 share sheet, B와 같은 canonical normalization을 적용한 code 입력 가입 화면, `invalid`·`expired`·`revoked`·`rateLimited` typed error별 복구 UX와 신규 화면 접근성 audit. 기존 code 원문을 cache나 read endpoint에서 재표시하는 경로는 만들지 않습니다.

제외: universal link/deep link, push, `NotificationService`, **local reminder(P1.x로 이동)** — reminder는 P1 완료 판정과 무관하며 push 없이는 "이 기기가 이미 fetch한 Event"에만 동작합니다.

Acceptance: 계정 A가 share action으로 code를 rotation·공유 → 계정 B가 공백·hyphen·대소문자가 섞인 표현을 입력 → canonical join 완료의 **최초 수동 2계정 UI E2E**. A가 다시 공유하면 이전 code는 즉시 `revoked`이고 새 code만 가입에 성공함. Rotation response loss는 원문 재조회 없이 재발급 안내로 복구함. Invalid·expired·revoked·rate-limited 상태가 서로 잘못 합쳐지지 않고 적절한 retry/재발급 안내를 제공함.

### F — P1 Release Gate (`test/p1-release-gate`)

- **실계정 2개·실기기 2대 수동 E2E 체크리스트** 실행·기록: P1 완료 판정 한 문장의 전체 경로. **수동으로 한정되는 것은 SIWA 시스템 sheet를 포함하는 실계정 E2E뿐입니다** — (a)(b)(c) 각 층의 자동 테스트는 모든 A sub-bundle과 B~E가 각각 배치하고, F는 누락 audit과 최종 실행 기록을 소유합니다.
- **검증 3층 누락 audit**: 모든 A sub-bundle과 B~E가 배치한 (a) client fixture, (b) backend provider·authz negative·DB transaction, (c) 배포 환경 병렬 race·stale-confirm smoke 테스트의 누락을 최종 점검합니다.
- **기록에는 app commit뿐 아니라 Gate 0 item 8의 backend repository/commit, deployment 식별자, schema migration version, 실행 환경·seed/reset과 cleanup 결과를 포함합니다.**
- P0.2 이월 실기기 gate L51–56 실행·기록: Calendar 권한 4-state와 변경 notification, System Calendar editor, local/external 경계, Data Protection, snapshot backup 포함 여부. VoiceOver·Dynamic Type·appearance·Product UX L57–69는 P0.4 D 기록을 참조하고 P1 신규 화면만 추가 audit.
- 전체 회귀(package/unit/UI)와 actual `main` Xcode Gate `full`. 원격 실행 불가 기간에는 동일 사양 local full을 `local-preverified`로 기록할 수 있지만 P1 완료 판정을 대체하지 않습니다.
- 두 V3 envelope golden과 frozen V2 decode/default-discard fixture를 최종 확인. Legacy Schedule import path가 production·wire·UI에 없음을 source scan과 forbidden-key fixture로 확인합니다. 이후 묶음이 명시적 새 schema version을 도입했다면 그 migration fixture와 active-version golden도 함께 확인합니다.
- P0.4 handoff #1의 `내 그룹` tappable row/진입 단서, #7의 compact creator/role metadata, #8의 현재 사용자 우선 participant 정렬·role·checkmark·참여 CTA hierarchy가 B·D 서버 전환 뒤에도 유지되는지 UI 회귀와 접근성 audit로 확인합니다.
- 문서 정합: README(제품 상태·known limitations), DESIGN_DECISIONS supersede 기록 정리, CONTRIBUTING milestone 참조, P1.x 후보 목록.

## P1 명시적 제외 (P1.x 이후 또는 별도 배포 prerequisite)

- **Membership 이탈(leave/kick/role-transfer)과 그 cascade** — tombstone·history·마지막 organizer 규칙을 갖춘 전면 설계와 함께(필요 시 V4). P1은 가입만 지원.
- **계정 삭제와 외부 beta/App Store 배포** — account disable이나 단순 membership leave로 우회하지 않고 SIWA revoke·개인/공유 데이터·history invariant를 함께 설계합니다. 이 범위를 구현하기 전 P1 build는 Gate 0 item 9에 따라 local development/Ad Hoc 검증으로 한정합니다.
- **Universal link 초대** — code flow로 검증 충분. global router 부재 결정의 해제도 이때.
- **Push notification과 `NotificationService`**, **local reminder** — backend event 발신 hook 포함.
- **구조화 location·지도·길찾기 연동** — 현재 free-text location을 provider-specific URL로 추정하지 않고 별도 Event location 계약과 함께 도입.
- **Web/Android companion client** — P1 core backend 계약을 불필요하게 iOS UI에 결합하지 않지만 별도 client 구현·배포는 P1.x에서 수행.
- **Managed Apple Calendar export** — durable linkage가 필요하므로 heuristic으로 우회하지 않고 P1.x에서 정공 처리. P1 동안 현행 one-way export 유지.
- **MeetingSeries/반복 모임** — C·D의 실사용 조율 데이터로 승격 여부 재판단.
- **시간표 image/OCR import** — 수동 입력+sync로 검증 충분.
- **Availability drag/range·다중 cell 편집, 다중 요일·반복 시간표 입력 UX** — internal observation은 기록하되 external 우선순위 근거가 없으므로 기존 Schedule CRUD와 일정별 3-state override를 P1 core에서 유지.
- 동일 account의 다중 기기 Schedule authoring·device handoff·merge — P1은 account당 authoring device 1대만 지원.
- 실시간 sync/WebSocket, 서버측 추천 순위 계산, busy revision/read-set의 durable 보존, Apple Calendar busy의 durable cache, general offline mutation queue(C의 single-writer derived busy repair는 예외), 다른 구성원의 조율 화면 참여(availability 제출 UI·투표).
- RSVP·초대 응답 status의 participation 재결합 금지(기존 결정 유지). P0.1의 "Substitute/대타는 P1" 약속은 open participation 모델에서 **obsolete로 판정**하며, 필요해지면 별도 개념으로 재설계합니다.

## 이 계획이 supersede하는 기존 결정 (합의·기록 대상)

| 기존 결정 | 대체 | 시점 |
|---|---|---|
| production durable state는 app snapshot 하나가 authoritative ([DESIGN_DECISIONS.md](DESIGN_DECISIONS.md) "P0.2 — 지속 가능한 로컬 제품", [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md) "Persisted schema 전략") | server projection cache와 account-scoped device store는 독립 durable envelope이고, `AppDomainSnapshot`은 둘을 검증해 합성한 runtime view | Gate 0 기록, A sub-bundles~D 구현 |
| Schedule 원문과 공유 cache가 같은 root 교체·corruption 단위 | cache replace·purge·corruption recovery는 device store를 쓰지 않으며, Schedule 원문은 account-scoped device authority로 격리 보존하고 서버에는 derived busy만 publish | Gate 0-3, A·C |
| P0.3 E 이후 V2가 아닌 durable shape는 명시적 migration 또는 typed unsupported 경로를 사용 | 미배포 demo identity의 V2만 legacy로 인식·quarantine하고, 실제 account의 빈 `DeviceAccountStoreV3`와 `discarded(sourceV2Digest)`를 원자 commit하는 default-discard disposition 사용. V2 domain data migration은 하지 않음 | Gate 0-3·5 기록, A persistence sub-bundle |
| 필수 email을 담은 단일 `UserProfile`과 V2의 전체 email 저장 | private account profile / public member summary 분리, member API에서 email·Apple subject 금지 (V3) | Gate 0-4, A persistence sub-bundle~B |
| 외부 dependency 없음 (§4) | Gate 0-1에서 SDK 도입 결정 시에만 supersede | Gate 0 |
| Simulator 기준 signing team 미고정·임시 Bundle ID (§4) | Developer Program·SIWA capability·Bundle ID 확정 | Gate 0-2 |
| verified mock current user 전제 (§13) | 실제 provisioned account와 별도 auth/bootstrap state. Legacy `isVerified`는 V2 decode/golden에만 남고 V3 profile/domain에는 승계하지 않음 | A sub-bundles |
| 권한 검증은 local product rule (§10) | 서버측 membership 기반 검증 ("실제 권한 검증은 P1 backend" 예약의 이행) | B·D |
| participation 전이 계약 (P0.3 C) | **의미 불변** — 동일 계약을 server command로 승격 (`capacityFull` 무변경, 명시적 `joinWaitlist` 유지) | D2 |
| Apple Calendar busy는 client hard-feasibility 입력 (P0.2) | 정상 client 의미는 유지하되 device-only privacy 때문에 server-enforced hard guard는 published Schedule busy로 한정; forged-client Calendar conflict 비강제는 P1 known trust-boundary | Gate 0-4, C·D2 |

Substitute/대타 obsolete 판정도 DESIGN_DECISIONS에 함께 기록합니다.

## 위험과 완화

- **P1 core 전체가 backend 결합**: 좁은 endpoint 계약 + (a)층 deterministic fake로 서버/iOS 병렬 진행. Gate 0 item 8에서 primary/backup, 묶음별 기간 추정과 handoff 조건을 합의하고, fake가 (b)·(c)층을 대체하지 못한다는 한계를 F의 audit이 점검.
- **confirm transaction의 서버 구현 복잡도**: required set 파생·busy 충돌·revision 비교·원자 확정이 한 transaction에 모입니다. Gate 0-1의 stack 선택에서 이 transaction 표현력을 필수 기준으로 삼습니다.
- **Backend drift·운영 공백**: Gate 0 item 8에서 source·migration·ephemeral DB·secret·clock·CI/deploy provenance를 고정하고, client/server가 같은 canonical scheduling fixture를 실행합니다.
- **B~D 전환기 gating 누락 위험**: gating이 빠지면 서버 그룹 위에 local-only Event가 쌓여 D 전환 시 정합이 깨집니다. B acceptance에 gating 검증 포함.
- **탈퇴 요구의 scope 압력**: P1이 가입만 지원하므로 실사용 중 탈퇴 요구가 나올 수 있습니다. 그 경우에도 P1 내 즉흥 도입은 금지하고 P1.x 설계로 대응.
- **actor isolation**: 선제 refactor 금지, 실측 후 분리. 재검토 결론은 B에서 기록.
- **외부 배포 요청**: P1 중간 TestFlight·App Store 배포는 Gate 0 item 9의 계정 삭제 blocker를 먼저 해소해야 합니다. 그 범위를 추가해 배포하기로 합의하면 A persistence sub-bundle에서 도입한 V3도 해당 시점에 조기 release 고정합니다.
- **UI test 부담**: auth·network가 새 테스트 차원을 추가합니다. 모든 A sub-bundle과 B~E가 도입한 계약을 같은 묶음에서 (a)(b)(c) 해당 층에 배치·실행하고, F는 누락 audit과 최종 실행 기록만 소유합니다. PR 자동 gate는 Linux Quick Gate뿐이므로 merge 전 Xcode Gate `unit` + provenance 기록 규율의 준수가 전제입니다.
- **Actions 사용량**: macOS runner는 10× 과금이라 full gate 1회(약 28분 실행)가 약 280 과금분을 소모합니다. `full`은 milestone 판정에 한정하고 평시에는 `unit`을 사용합니다. 소진 기간 운영은 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)가 소유합니다. spending limit 상향, repo 공개 전환(Actions 무료), self-hosted runner는 Gate 0 전에 팀이 결정할 운영 선택지입니다.

## 검증 기준

로컬 기본 명령은 P0.3과 동일합니다([README.md](../README.md) 검증 절). CI는 두 workflow로 운영합니다: 모든 PR에서 자동 실행되는 **PR Quick Gate**(Ubuntu container의 diff hygiene + SchedulingEngine test)와 수동 dispatch **Xcode Gate**(`unit`: build + MoyeobaTests, `full`: 전체 test plan). 코드 PR은 merge 전 `pr_number`를 지정한 Xcode Gate `unit` 통과와 run URL 기록이 규율입니다([WORKFLOW.md](WORKFLOW.md) "Main 보호와 CI"). Actions를 실행할 수 없는 기간에는 [CI_OUTAGE_LEDGER.md](CI_OUTAGE_LEDGER.md)의 local 대체 검증을 적용합니다. 각 묶음은 다음을 추가합니다.

- 모든 A sub-bundle과 B~E: Gate 0 item 7의 (a)층 client fixture test(네트워크 없이 Xcode Gate `unit`에서 실행)와 (b)층 backend test를 묶음 안에 배치하고, Gate 0 item 8의 실제 command·환경 provenance를 남깁니다. 실제 backend 대상 수동 E2E는 run·기기·backend deployment 기록으로 남깁니다.
- D: (b)층 동시성·negative test와 (c)층 실환경 race·stale-confirm smoke.
- F: 실계정 2개·실기기 2대 수동 E2E 체크리스트, 검증 3층 누락 audit, P0.2 실기기 gate, actual `main` Xcode Gate `full` 전체 통과. 원격 실행 불가 기간의 동일 사양 local full은 `local-preverified` 잠정 판정만 허용하며 P1 완료를 대체하지 않습니다.

실행하지 않은 검증을 성공으로 기록하지 않습니다.
