# Moyeoba backend

앱의 공유 상태를 관리하는 PostgreSQL migration과 실제 HTTP 통합 테스트입니다. Supabase Auth를 신뢰 경계로 사용하고 `auth.uid()`에서 actor를 구합니다. `private`의 모든 테이블은 RLS와 명시적 권한 제한을 적용합니다. Data API에는 `api` schema만 노출하며 인증된 사용자는 허용된 RPC만 실행합니다.

## 로컬 실행

Docker와 Supabase CLI가 필요합니다. 이 변경은 CLI 2.116.0으로 검증했습니다.

```sh
supabase start
supabase/run-tests.sh
# 다른 경로의 CLI 사용:
SUPABASE_BIN=/path/to/supabase supabase/run-tests.sh
```

테스트는 localhost:54321만 허용합니다. 로컬 관리자 API로 임시 비밀번호 계정을 만들고 실제 JWT를 발급해 요청합니다. 앱 로그인은 Apple을 사용합니다. 로그에 토큰·키·초대 코드를 출력하지 않습니다. 테스트 계정은 로컬 DB에만 남습니다. 완전히 빈 로컬 DB로 migration을 재현하려면 `supabase db reset --local`을 실행합니다. 이 명령은 로컬 테스트 데이터도 지웁니다.

## 기존 서버에 배포

```sh
supabase link --project-ref YOUR_PROJECT_REF
supabase db push --linked --dry-run
supabase db push --linked
```

`config.toml`은 로컬 개발 설정입니다. 이를 `config push`로 production에 덮어쓰지 않습니다. 기존 서버의 Apple provider와 등록 Bundle ID를 유지합니다. 앱에 공개 키만 설정하고 DB 비밀번호나 관리 키를 앱·Git에 넣지 않습니다.

2026-11-08 기존 Moyeoba-backend에 001~007 migration을 적용했습니다. 006은 기존 schema 설정을 보존해 연결하고, 007은 최종 계약대로 API 노출을 `api`로 제한합니다. 배포된 migration을 수정하지 않고 이후 변경은 새 migration으로 추가합니다.

## 데이터 경계

- accounts와 private profile의 이메일을 분리합니다. 그룹·활동 응답은 이름·내부 ID만 포함합니다.
- 초대 코드: 그룹당 하나, 7일 TTL, 재발급·폐기, 15분당 20회 입력 제한.
- 활동 생성은 operation key로 재시도하고 creator를 참석자로 기록합니다. 중복 참여는 하나로 수렴합니다.
- 서버에는 개인 일정의 제목 없이 합쳐진 busy만 저장합니다. missing과 explicit empty를 구분합니다.
- availability 게시와 조율 확정은 같은 account row lock으로 직렬화합니다. 그룹 변경은 group lock, 여러 account는 UUID 순서로 잠급니다.
- 확정은 session·membership·attendance·busy revision과 필수 참가자의 충돌을 함께 검사합니다. Event와 session 종결·재시도 결과를 원자 저장합니다.
- Event 취소는 관련 재조율도 취소합니다. 그룹 탈퇴는 현재 권한·미래 참여를 없애고 종료된 이력을 남깁니다.

## 검증 범위

`tests/integration.py`는 HTTP 계정/권한, 초대·역할, 중복 생성·동시 참여, busy 정규화·작성 기기 변경, freshness 거부·확정 원자성·재시도, owner override·세 policy·취소 cascade를 검증합니다. `supabase db lint --local --level error`로 함수 타입 오류도 확인할 수 있습니다. 두 실제 Apple 계정의 앱 관찰과는 별개입니다.

## 계정 삭제 (TestFlight 베타)

`delete-account` Edge Function은 Auth `/user`로 요청자를 확인하고 Apple authorization code를 검증·교환한 뒤 토큰을 철회한다. 이후 Auth admin hard delete를 실행한다. `20261108000800_account_deletion.sql`의 `auth.users` BEFORE DELETE trigger가 앱 데이터 정리를 같은 DB transaction에 포함한다. 다른 사용자를 지정하는 body 필드와 일반 사용자의 admin 호출은 거부된다.

서버 secret: `APPLE_CLIENT_ID`, `APPLE_TEAM_ID`, `APPLE_KEY_ID`, `APPLE_PRIVATE_KEY`. private key는 `Config/Secrets/`에 보관하고 Git이나 앱 bundle에 넣지 않는다. 환경 파일은 CLI `secrets set --env-file`에만 전달하고 사용 후 지운다. `SUPABASE_SERVICE_ROLE_KEY`는 Edge Runtime 제공 값만 사용한다. `supabase config push`로 운영 Apple provider 설정을 덮어쓰지 않는다.

필요한 로컬 검증:

```sh
supabase functions serve delete-account
SUPABASE_BIN=supabase python3 supabase/tests/account_deletion.py
python3 supabase/tests/deletion_concurrency.py
```

테스트는 localhost만 허용하고 임시 계정을 정리한다. 실제 Apple 연결 해제의 종단 검증은 데이터 삭제에 동의한 테스트 계정에서만 진행한다. 기존 실제 사용자 계정을 자동 테스트 대상으로 지우지 않는다.

## 자체 아이디 계정 (2026-11-09)

`username-signup` Edge Function은 `{username,password}`만 받고 정해진 내부 식별자 `username@accounts.moyeoba.invalid`의 Auth 계정을 생성한다. 실제 이메일 주소, role, metadata, 임의 대상 ID는 받지 않는다. 기존 이메일 확인과 Apple 설정을 바꾸거나 `config push`하지 않는다. 로그인·세션·비밀번호 해시는 Supabase Auth가 담당하고 앱은 일반 password grant로 로그인한다. 이메일 인증·SMTP·비밀번호 자동 복구는 현재 범위에 없다.

서버 전용 `api.claim_username_signup()`는 전체 소규모 베타의 시간당 생성 시도를 30건으로 제한한다. 원문 IP를 수집하지 않으며 한도 기록은 요청 시 1일 이전 자료를 정리한다. `service_role`만 함수를 호출할 수 있다. 계정 삭제 함수는 서버에서 확인한 Apple identity가 있으면 Apple 철회를 유지하고, 자체 계정은 일반 Auth 삭제와 기존 trigger로 정리한다.

집중 검사: `deno test --allow-env --no-lock supabase/functions/username-signup/handler_test.ts supabase/functions/delete-account/handler_test.ts`. HTTP를 대체한 함수 경계 검사이며 실제 Auth·DB 검증은 배포 기록과 구분한다. 심사 계정 암호와 API 키는 source·로그·앱 bundle에 넣지 않는다.


2026-11-09 사용성 추가: `20261109000200_beta_feedback.sql`은 운영자 가입 승인, 이름 변경, 정기 활동 묶음 생성·취소를 제공한다. 기존 그룹은 바로 가입을 유지하며 승인 옵션은 운영자만 바꾼다. `tests/beta_feedback.sql`은 해당 migration 뒤 `BEGIN ... ROLLBACK` 안에서 실행하는 검사이며 임시 Auth 계정도 transaction 안에서 제거된다. 새 API는 authenticated만 실행할 수 있고 실제 권한은 기존 actor·membership 검사로 제한한다.
