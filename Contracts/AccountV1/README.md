# Account API V1 — A1-1 계약 fixture

[A1 준비 계약](../../docs/P1_A1_IMPLEMENTATION_PREP.md) §2·5·6의 언어 독립적인 검증 입력이다. `wire-fixtures.json`의 `json`은 실제 request/response body 문자열이며, backend와 iOS는 같은 문자열을 소비한다. 모든 UUID·이름·email은 합성 데이터다.

## 소비 방법

- `wire-fixtures.json`: `surface`는 `reconcile_request`, `complete_request`, `result`, `completion_result`, `member` 중 하나다. `accept`가 true인 항목은 golden이고 `expected`는 mapping 후 비교할 값이다. Request는 `expected`에서 encode한 body도 golden과 비교한다. False이면 strict mapping에서 거부해야 한다. Result의 `session_account_id`는 provider가 제공한 신뢰 context이며 request body에 넣지 않는다. JSON의 공백과 object key 순서는 비교 대상이 아니다. Null key의 존재, scalar 형식과 원문 문자열 보존은 비교 대상이다. `expected`의 timestamp는 Date 기대값을 표현하는 canonical UTC 문자열이다.
- `error-fixtures.json`: transport/provider failure와 PostgREST 응답을 구분하며 `expected`는 client가 노출할 typed 의미다. HTTP 401은 body보다 우선한다. 그 외에는 알려진 `MV001`–`MV005`를 HTTP 5xx fallback보다 먼저 처리한다. 알 수 없는 non-retryable 응답은 `contractFailure`로 recovery에 도달한다. `message/details/hint`는 분기나 사용자 표시·로그에 사용하지 않는다. 표의 0 mutation은 server rejection/rollback 계약이며 timeout은 commit 여부를 알 수 없다.
- `rpc-cases.json`: 각 case의 `given`, `when`, `then`과 wire fixture 참조를 A1-2의 pgTAP/JWT test와 A1-8 hosted smoke로 옮긴다. 동시성·권한·rollback은 실제 DB/HTTP 계층에서 검증한다. 이 파일의 존재나 아래 검사 통과는 서버 동작의 통과 증거가 아니다.

A1-5는 모든 wire/error case ID를 실제 Swift DTO/mapper·transport test로 실행하고, A1-2는 모든 RPC case ID를 backend test 이름 또는 mapping 표에 연결한다. Case를 복사하거나 기대값을 구현에 맞춰 재생성하지 않는다. `member`는 own private profile의 nested shape에 대한 계약이며 다른 사람을 조회하는 endpoint를 만들지 않는다. SQL 함수명과 HTTP 경로는 A1-2 migration review에서 확정한다.

## 고정한 경계

- `contract_version`은 JSON 정수 토큰 `1`이다. `true`, `1.0`, `1e0`은 거부한다. 모든 object는 정확한 key set을 가진다. Escape 해제 뒤 동일한 JSON key도 중복으로 거부한다.
- Nonblank는 Unicode White_Space 문자만으로 이루어지지 않은 문자열이다: U+0009–000D, U+0020, U+0085, U+00A0, U+1680, U+2000–200A, U+2028–2029, U+202F, U+205F, U+3000. 공백이 섞인 유효 문자열은 trim/normalize하지 않는다. U+200B·U+FEFF는 이 집합에 포함되지 않는다. Swift와 SQL은 같은 집합을 사용한다.
- UUID는 lowercase 8-4-4-4-12, timestamp는 유효한 Gregorian UTC 날짜와 정확히 여섯 소수 자리 및 `Z`를 요구한다. Leap second와 offset 표기는 거부한다. Client는 expiry를 현재 clock과 비교해 effective plan을 바꾸지 않는다.
- Reconcile은 `requires_display_name` 또는 `ready`, completion 성공은 `ready`만 허용한다. Result account UUID는 provider session과 일치해야 한다.
- `pro + null promotion`은 허용한다. `free + promotion`은 거부한다. Member의 email/entitlement와 private response의 raw grant·Apple subject·StoreKit 정보는 거부한다.
- `MV004`는 backend configuration, `MV005`는 backend invariant failure다. 그 외 기존 `MV001`/`MV002`/`MV003` 의미는 준비 계약을 따른다.

## 로컬 검사

```sh
python3 Contracts/AccountV1/verify.py
```

Python 표준 라이브러리만 사용한다. 이 검사는 fixture의 strict wire 판정, error 기대값과 RPC specification 참조·형식을 검사한다. Production mapper, provider auth, DB transaction과 hosted 호출을 실행하지 않는다. A1-3의 backend runner와 A1-5의 client unit test가 실제 구현 검증을 맡는다.
