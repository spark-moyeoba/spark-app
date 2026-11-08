# Account API V1 — 최소 계정 계약

> 2026-11-08 개정. 배포된 API의 작업 기준이다. 실제 mapper는 `Moyeoba/LiveAPI.swift`, RPC는 `supabase/migrations/20261108000100_accounts.sql`에 있다. [P1-1 실행 상세](../../docs/P1_A1_IMPLEMENTATION_PREP.md)를 따른다. 구 entitlement·strict scalar corpus와 독립 Python 검사기는 현재 consumer가 없어 제거했다. 원본은 commit `9f954b3`에서 복원할 수 있다.

## 필요한 shape

Reconcile request는 다음 두 optional seed만 허용한다. producer는 null을 명시하고 server는 optional key 누락도 nil로 처리한다.

```json
{"initial_display_name":"모여바","initial_email_address":null}
```

Completion request:

```json
{"display_name":"모여바"}
```

Reconcile 결과는 두 가지다. Completion 성공은 ready만 반환한다.

```json
{"contract_version":1,"state":"requires_display_name","account_id":"00000000-0000-0000-0000-000000000001"}
```

```json
{"contract_version":1,"state":"ready","profile":{"member":{"account_id":"00000000-0000-0000-0000-000000000001","display_name":"모여바"},"email_address":null}}
```

MemberSummary는 `account_id`와 `display_name`만 공개한다. private profile의 email은 optional이며 ready에 entitlement/campaign/subscription field를 요구하지 않는다.

## 의미 검증

- request는 허용 seed/name 외 actor·account·role·token·time 등의 추가 field를 거부한다. authenticated actor는 session에서 유도한다.
- producer는 version 1을 정수로 출력한다. consumer는 숫자 값이 정확히 1인 `1`, `1.0`, `1e0`을 같은 의미로 취급한다. boolean·문자열·다른 version·잘못된 타입은 거부한다.
- UUID는 유효한 hyphen form을 파싱해 비교한다. producer는 lowercase를 쓰되 consumer가 대소문자만으로 계정 복구 화면을 열지 않는다.
- display name은 앞뒤 공백을 정리한 뒤 nonblank여야 한다. email은 nil 또는 nonblank이며 인증 증거로 사용하지 않는다. client/backend의 같은 입력 기대값을 실제 test에서 공유한다.
- required field·타입·state와 provider session AccountID 일치는 엄격히 검사한다. safe additive response field는 무시할 수 있다. 이를 위해 자체 JSON parser를 만들지 않는다.
- private 응답의 email 누락은 nil로 처리한다. 현재 계약에는 timestamp가 필요하지 않으므로 expiry 표기를 선적재하지 않는다.
- 개인정보 금지 field는 서버 response test에서 확인한다. member에 email/provider/token/entitlement/StoreKit/`isVerified`가 노출되면 실패다. private에서도 token·Apple subject·raw grant는 금지한다.

## RPC와 오류

Reconcile은 account/profile을 원자 find-or-provision하고 nil retry로 기존 값을 지우지 않는다. provider-managed email이 우선이다. completion은 최초 저장, 같은 값 retry 성공, 다른 값 conflict 후 reconcile이다. 이름은 정규화한 값으로 replay를 비교한다.

401은 signed-out, 입력 오류는 입력 보완, 다른 이름 conflict는 reconcile, transport/timeout/retryable 5xx는 연결 재시도, 잘못된 state/version/계정 일치는 recovery로 처리한다. backend 원문 message나 response body를 UI·로그에 내보내지 않는다. timeout은 서버 commit 여부가 불명확하므로 fresh reconcile로 확인한다.

기존 stable code 의미는 유지할 수 있다: MV001 invalid display name, MV002 invalid initial email, MV003 name conflict, MV004 configuration, MV005 invariant. 실제 RPC 도입 시 응답과 mapper가 함께 이 의미를 검증한다.

## 실제 구현 때 추가할 증거

Swift mapper가 소비하는 두 정상 결과와 wrong type/state/version/account, blank, optional nil, safe additive field 사례를 만든다. DB/HTTP test는 unauthenticated/cross-account/forged actor, duplicate provision, same/different-value completion replay와 rollback을 실행한다.

같은 JSON fixture를 사용하는 것을 우선하되 production 없이 fixture끼리만 판정하는 별도 검사기나 사용하지 않는 90개 corpus를 먼저 복원하지 않는다. 문서의 예시는 실구현 통과 증거가 아니다.
