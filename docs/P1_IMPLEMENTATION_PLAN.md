# P1 실행 계획 — 두 사람이 실제로 활동에 참여하는 앱

> **현재 기준: 2026-11-08 종합 점검 반영 및 P1-0~5 구현·서버 배포.** 실제 Apple 로그인·네 탭 진입은 한 대의 iPhone에서 확인했다. 두 실제 계정의 참여·조율 관찰은 미실행이다. 사용자가 전부 진행하므로 팀 승인·담당자 인계·묶음별 PR 대기는 요구하지 않는다. 이 계획은 이전 A1→A2→A3→B→C→D1→D2a 순서, Pro 기반 선행, 전체 projection 선행 조건을 대체한다. 기술 선택·과거 증거는 [Gate 0 기록](P1_GATE_0_DRAFT.md), 변경 이유는 [최신 설계 결정](DESIGN_DECISIONS.md#2026-11-08--참여-우선과-단독-개발)을 참고한다.

## 한눈에 보는 실행 순서

**최소 로그인 → 그룹 생성·가입 → 활동 생성·참여·취소 → 첫 실제 사용자 관찰 → 개인 시간표·busy → 자동 추천·확정**

| 단계 | 사용자가 확인할 결과 | 필수 선행 | 상태 |
|---|---|---|---|
| P1-0 안전성 보정 | 저장 후 복원 가능, 기존 약속을 반영한 추천·확정 | 없음; P1-1과 독립 진행 가능 | 구현·회귀 검증 완료 |
| P1-1 최소 계정 | 실제 Apple 로그인, 이름 보완, 복원·로그아웃 | 없음; 기존 S1–S4 증거 재사용 | 구현·배포, 실기기 로그인 확인; [상세](P1_A1_IMPLEMENTATION_PREP.md) |
| P1-2 그룹 | A가 그룹을 만들고 B가 코드로 가입 | P1-1 | 구현·배포, local HTTP 검증 |
| **P1-3 활동 참여** | **A 활동 생성 → B 참여 → 양쪽 같은 명단 → B 취소** | P1-2; 시간표·추천 불필요 | 구현·배포, local 다계정 HTTP 검증; 실제 두 계정 관찰 대기 |
| P1-4 개인 시간표 | 계정별 기기 저장, 정기 입력, busy publish·복구 | P1-3 | 구현·배포, 저장·동기화 복구 검증 |
| P1-5 일정 조율 | B의 busy가 추천을 바꾸고 양쪽에 같은 확정 활동 표시 | P1-4 + P1-0 추천/확정 보정 | 구현·배포, stale·policy·취소·중복 확정 HTTP 검증; 실제 두 계정 관찰 대기 |

순서는 사용자 결과의 선행 관계이며 branch·PR 개수를 뜻하지 않는다. 계약이 정해진 독립 작업은 앞 작업의 merge를 기다리지 않는다. 현재 branch에서 실행 가능한 작은 변경으로 이어갈 수 있다.

**다음 사용자 확인:** 두 번째 Apple 계정·기기가 준비되면 가입 → 활동 참여·취소 → 서로 다른 시간표로 조율 → 오래된 후보 재계산을 실제 앱에서 수행한다. 기능 구현을 다시 gate별로 나누거나 이전 검증을 반복하지 않는다. [구현 결과와 실행 증거](P1_IMPLEMENTATION_REPORT.md)를 참고한다.

## 완료 판단과 검증

- **첫 실사용 완료(P1-3):** 서로 다른 실제 계정 두 개로 그룹 가입, 활동 생성, 참여·취소를 앱에서 수행하고 refresh 후 양쪽 명단이 일치한다. fake나 backend harness만으로 완료 처리하지 않는다.
- **조율 완료(P1-5):** A/B가 서로 다른 busy를 가지고 B의 일정 추가가 추천을 실제로 바꾼다. 확정 후 양쪽 Event가 같고, 오래된 후보 확정은 무변경 거부 후 재계산으로 복구한다.
- 첫 실사용 흐름 직후 도움 없이 가입·참여를 찾는지, 오해·막힘·입력 부담이 무엇인지 관찰한다. 기존 external 검증 생략을 성공 기록으로 바꾸지 않는다.
- domain/DTO는 관련 unit·contract test, backend 권한·원자성은 실제 local DB/HTTP test, 새로운 로그인·두 계정 흐름은 hosted/기기 smoke로 확인한다. 같은 hosted 공격 시나리오를 매 변경마다 반복하지 않는다.
- local 검증으로 개발을 계속할 수 있다. 실제 hosted 흐름을 확인하기 전에는 실계정 기능 완료라고 표시하지 않는다. 원격 CI URL은 별도 착수·문서 merge 조건이 아니다.

## P1-0 — 재현된 문제의 국소 보정

| 작업 | 변경 경계 | 완료 증거 |
|---|---|---|
| 저장·읽기 크기 대칭 | encode 후 같은 32 MiB 상한 검사, commit 전 거부 | 초과 시 기존 파일·snapshot·revision 유지; 허용된 저장은 load 성공 |
| 참석 Event를 busy에 포함 | 현재 참가자의 active·attending Event를 Schedule busy와 함께 파생 | 겹친 후보 제외; 취소/참여 취소 후 해제 |
| 확정 전 재검증 | 최신 availability 또는 해당 revision으로 required-busy 검사 | 추천 뒤 Schedule 변경 시 Event/session 모두 무변경; 재계산 후 확정 |
| 주간 시간표 표시 | 하루 전체 대신 겹치는 일정 묶음별 lane 수 | 오전 겹침이 단독 오후 일정 폭을 줄이지 않음 |

Event busy는 별도 Schedule 복사본으로 저장하지 않는다. waitlisted/cancelled는 제외하고 재조율에서는 대상 Event 자신을 제외한다. owner의 명시적 availability override는 기존 의미대로 해당 조율에만 적용한다. 다른 활동과 겹친다는 이유로 일반 join을 자동 거부하지 않는다.

대표 stale 사례는 repository 경계에서 검증한다. 현재 단일 기기 UI에서 모든 순서를 만들 수 있다고 가정하지 않는다. V2 wire나 범용 idempotency protocol을 추가하지 않는다.

## P1-1 — 최소 로그인과 계정

상세는 [기존 A1 파일을 축소한 실행 계약](P1_A1_IMPLEMENTATION_PREP.md)이 소유한다.

- native Sign in with Apple + Supabase Auth, 기존 Bundle ID와 SDK exact pin을 유지한다.
- account find-or-provision, optional private email, 이름 보완, protected restore, current-session logout만 구현한다.
- private/member profile을 분리하고 account mismatch·logout 뒤 늦은 async 결과를 차단한다. provider token/crypto protocol을 재구현하지 않는다.
- 첫 production migration과 실제 DB runner를 실제 사용 흐름에서 도입한다. backend와 client를 반드시 한 PR로 묶지 않는다.
- 계정 화면부터 열고 P1-2/3에서 실제 endpoint와 함께 그룹·활동 화면을 순차 활성화한다. demo root에 실제 계정을 주입하지 않는다.
- campaign, entitlement, Free/Pro 표시, 구독 schema, V3 개인 시간표와 전체 shared root 합성은 요구하지 않는다.

## P1-2 — 그룹 생성·코드 가입과 membership

- 그룹 생성, 코드 표시·공유·입력, 가입, 멤버 조회를 한 사용자 흐름으로 제공한다. 이전 B/E 분리를 없앤다.
- actor는 session에서 유도한다. create는 organizer membership과 원자 저장, join은 member로 idempotent upsert한다. body의 actor/role 위조를 거부한다.
- 그룹별 active reusable code는 최대 하나, TTL 7일을 유지한다. 명시적 재발급·폐기, authenticated invalid 시도 제한을 두고 code를 로그에 남기지 않는다. 별도 암호화 framework를 만들지 않는다.
- organizer/member 변경과 마지막 organizer 보호를 구현한다. 권한은 현재 membership에만 의존한다.
- **과거 이력과 현재 membership을 분리한다.** Event/session의 과거 actor 참조는 최소 history identity로 보존한다. 이력용 식별자는 새 권한을 주지 않고 private profile을 노출하지 않는다.
- 최소 그룹 나가기를 제공한다. 마지막 organizer는 다른 organizer 지정 전 나가기를 거부한다. P1-3부터 진행 중 소유 자원이 있으면 정리 후 나가도록 안내한다. 추방·계정 삭제는 별도다.
- 과거 기록에 등장한다는 이유로 현재 read/write 권한을 주지 않는다. 같은 lifecycle 정책을 P1-3/5에서도 적용한다.

완료: A 코드 공유 → B 앱 가입 → 양쪽 동일 그룹·멤버. nonmember/cross-group 접근 거부, duplicate join, 나가기 후 권한 해제와 이력 보존을 검증한다.

## P1-3 — 시간이 정해진 활동의 완결

- 직접 생성·조회·제목/장소 수정·취소·join/leave를 함께 서버로 전환한다. 추천·session·busy publish는 선행 조건이 아니다.
- P1 Event는 `capacity=nil`, `waitlist=[]`인 open participation이다. 미참여·취소는 participant record 부재이며 RSVP status를 추가하지 않는다.
- create는 authenticated creator를 참석자로 기록한다. member는 자기 participation만 변경하고 활동 수정·취소는 현재 권한이 있는 creator가 수행한다.
- duplicate join은 한 record, absent leave도 성공으로 수렴한다. create의 response-loss retry는 같은 operation key로 중복 Event를 만들지 않는다.
- 서버 성공 후 화면에 필요한 일관된 projection을 refetch한다. account/generation/revision으로 오래된 응답의 덮어쓰기를 막는다.
- production read model은 현재 membership과 과거 identity를 구분한다. legacy `AppDomainSnapshot`의 전체 closed-world invariant를 모든 서버 화면의 진입 조건으로 재사용하지 않는다. feature read의 참조·권한·일관성 검증은 유지한다.
- bootstrap, foreground, 화면 재진입, mutation 성공, 명시적 retry에서 refresh한다. push·shared disk cache는 도입하지 않는다.
- 그룹 나가기는 진행 중 소유 Event가 있으면 취소/종료 뒤 가능하다. 그 밖의 미래 participation은 나가기와 함께 정리하고, 종료된 활동의 과거 참여는 이력으로 남긴다.

완료: 두 계정 첫 실사용 조건을 완주하고 관찰된 막힘을 먼저 수정한다. 기존 네 탭과 최소 디자인을 유지하되 미연결 기능의 CTA는 숨긴다.

## P1-4 — 계정별 개인 시간표와 busy

- `DeviceAccountStoreV3`에는 account-keyed Schedule, authoring installation identity와 필요한 legacy discard disposition만 저장한다. shared group/Event/private profile은 넣지 않는다.
- 미배포 demo V2는 실제 계정으로 import하지 않는다. P1-1~3은 그 파일을 열지 않으며 이 단계에서 빈 account Schedule과 `discarded(sourceV2Digest)`를 첫 atomic replace로 기록한다. 이후 V2 삭제는 best effort이며 재노출하지 않는다. V2 codec/golden은 회귀로 보존한다.
- 정기 시간표는 기간·요일을 날짜별 Schedule로 전개해 한 batch로 저장한다. 무기한 recurrence·전체 회차 수정은 추가하지 않는다.
- raw Schedule은 기기에만 두고 derived busy만 publish한다. account당 작성 기기 하나와 online edit는 P1의 임시 제한이다. 다른 기기의 그룹·활동 접근까지 막지 않는다.
- **local 검증/write 실패:** 기존 Schedule·revision 무변경. **local commit 뒤 publish 실패:** 새 Schedule 보존·`sync pending`; self-read로 확인하거나 full replace 재시도. pending을 저장 실패나 동기화 완료로 표시하지 않는다.
- pending인 내 busy로 추천·confirm하지 않는다. kill/relaunch 후 local projection과 server fingerprint/revision 비교로 복구하고 별도 durable journal은 만들지 않는다.
- takeover는 안내 후 holder 변경·busy replace를 서버에서 원자 commit한다. 이전 기기의 늦은 publish를 거부한다. raw Schedule transfer/merge는 제외한다.
- missing과 explicit-empty를 구분하고 membership 범위에서만 availability를 제공한다. 30분 buffer에 영향을 주는 경계 밖 busy를 누락하지 않도록 query padding·clipping 사례를 검증한다.

완료: 두 계정 busy 게시·조회, batch 일부 실패 무변경, publish pending/relaunch 복구, account 격리와 stale publish 거부. 서버 attending Event busy와 개인 Schedule busy는 원천을 구분해 파생한다.

## P1-5 — 자동 추천·재개·확정

- 기존 engine의 feasibility/ranking과 세 policy를 사용한다. session에는 사용자 입력만 저장하고 재개 시 최신 busy로 다시 계산한다.
- 개인 Schedule·참석 중인 active Event를 반영하고 재조율 대상 Event는 제외한다. Apple Calendar는 opt-in device-side 입력이다.
- 서버 confirm은 actor/owner/membership, session 상태, scope·same-day·duration·grid·deadline, reschedule target과 현재 attendance, 추천 freshness, required-busy를 같은 transaction에서 검사한다.
- 서버가 소유한 attending Event도 hard-busy 검증에 포함한다. Calendar 원문은 전송하지 않으며 서버가 Calendar conflict까지 독립 검증한다고 주장하지 않는다.
- owner override, busy merge·buffer·cell mask 순서와 self-exclusion은 client/server 공통 사례로 검증한다.
- Event 생성/재조율, session 종결, successful idempotency 결과를 원자 저장한다. Event 취소와 관련 coordinating session 취소도 같은 transaction이다.
- stale availability/participation은 재조회·재계산, expired deadline은 명시적 수정·취소, 권한 오류는 접근 중단으로 복구한다. 내부 오류명을 사용자 copy로 노출하지 않는다.
- 그룹 나가기 전에 소유한 coordinating session은 취소해야 한다. session target이 이탈하면 재개/확정 때 membership·attendance freshness로 거부하고 target 갱신·재계산으로 복구한다. 과거 종료 session의 identity는 보존한다.

완료: 두 계정 조율, 추천 후 Schedule/Event 참여 변경·취소·중복 확정의 대표 race를 검증한다. 가능한 모든 조합을 먼저 장문 명세로 확대하지 않는다.

## 다음 실행: 소규모 TestFlight 베타

사용자의 추가 승인으로 [TestFlight 베타 계획](TESTFLIGHT_BETA_PLAN.md)을 진행한다. 3장 튜토리얼·계정 삭제·공개 개인정보처리방침·문의 경로를 준비해 배포하고 실제 다계정 관찰을 베타에서 수행한다. 모델 개선용 수집·동의·A/B 테스트는 후속으로 분리한다.

## 뒤로 옮긴 일

| 항목 | 다시 시작할 조건 |
|---|---|
| Pro·launch promotion·StoreKit·grant schema | 실제 유료 혜택과 가격·출시 요구가 생길 때 |
| capacity/waitlist 서버 이관 | 실제 정원·대기 필요가 확인될 때; 기존 local 회귀는 유지 |
| 다중 기기 Schedule·offline 편집 | 단일 작성 기기의 제약이 실제 사용을 막을 때 |
| 추천·저장 성능 최적화 | 실제 규모에서 지연이 관찰될 때; 구간 필터·중복 계산부터 국소 개선 |
| managed Calendar export·반복 활동·OCR·지도·push·Web/Android | 첫 사용자 관찰에 따라 우선순위 결정 |
| 정식 App Store 출시·모델 개선용 수집·A/B 테스트 | 소규모 TestFlight 관찰 후 별도 판단; TestFlight와 계정 삭제는 현재 실행 범위 |

## 이전 계획과의 대응

| 이전 | 현재 |
|---|---|
| A1 account + entitlement | P1-1 account만; entitlement 연기 |
| A2 device V3 | P1-4; 첫 참여의 선행 조건 아님 |
| A3 전체 root 활성화 | P1-1~3의 실제 feature 연결·account cleanup; 빈 placeholder root 금지 |
| B 그룹 / E 코드 UX | P1-2 하나의 흐름 |
| D1 Event / D2a join·session | Event·join/leave는 P1-3, session·confirm은 P1-5 |
| C availability | P1-4 |
| F 최종 gate | P1-3 참여와 P1-5 조율 완료 때 각각 실제 검증 |

범위·상태는 이 파일, 단독 개발 방식·검증은 [WORKFLOW](WORKFLOW.md)가 소유한다. 완료 SHA·CI URL을 여러 문서에 반복 복사하지 않는다. 계획 수정은 기능 구현 완료가 아니다.
