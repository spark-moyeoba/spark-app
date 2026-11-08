# Moyeoba 단독 개발 workflow

> 2026-11-08 사용자 지시: 사용자가 전체 작업을 진행한다. 과거 세 core member 합의·담당자 인계·필수 Issue/PR·선행 merge 대기는 현재 절차가 아니다.

[AGENTS.md](../AGENTS.md)는 runtime contract, [P1 계획](P1_IMPLEMENTATION_PLAN.md)은 실행 범위·상태, [설계 결정](DESIGN_DECISIONS.md)은 제품·architecture 변경 이유를 소유한다.

## 작업 진행

1. 현재 계획과 관련 symbol/test를 읽는다.
2. 사용자 결과 하나를 완성하는 범위로 구현·정리한다.
3. 변경에 필요한 검증을 실행한다.
4. 결과, 미완료 사항과 다음 작업을 짧게 남긴다.

Issue, 별도 branch, PR, 다른 사람의 review는 선택이다. 현재 작업 branch를 계속 사용해도 된다. 새 branch가 필요하면 기본 `codex/<작업>`를 쓰되 사용자가 지정한 이름을 우선한다. 독립 작업은 선행 PR merge를 기다리지 않고, 실제 코드 의존성만 지킨다. stacked PR을 금지하지 않는다.

사용자가 맡긴 범위 안의 다음 단계는 별도 확인 없이 진행한다. 이 원칙은 요청하지 않은 전체 roadmap 구현, 원격 push·배포, destructive history 변경까지 자동 승인한다는 뜻은 아니다. agent가 PR을 만들거나 merge해야만 로컬 작업이 완료되는 것도 아니다.

## 변경과 검증

| 변경 | 필요한 검증 |
|---|---|
| 문서·계획 | 링크·현재 계약의 일관성·diff 확인 |
| Domain/feature model | 해당 동작·실패 경계의 unit test |
| API/schema/권한 | 실제 DTO 소비 test와 local DB/HTTP 권한·transaction test |
| UI | 바뀐 주요 흐름 실행; 관련 UI test만 선택 |
| Engine | package test, 계산 결과가 달라지는 대표 사례 |
| Xcode/toolchain | build; 설정 영향에 따라 clean build |
| 실제 인증·배포 연결 | configuration/provider smoke와 필요한 기기 확인 |

계정 격리·권한·persistence·async 상태 경계는 도입 시 집중 점검한다. 정해진 리뷰 횟수나 외부 승인 수는 없다. 같은 계약의 broad architecture review와 전체 UI suite를 모든 변경마다 반복하지 않는다.

실행하지 않은 검증을 성공으로 기록하지 않는다. fixture 명세 검사, fake client test, 실제 DB/hosted 동작은 구분한다. 새 실패가 없으면 이미 통과한 검사들을 형식적으로 반복하지 않는다.

## CI 운영

현재 실제 workflow는 다음과 같다.

- `.github/workflows/ci.yml`: PR Quick Gate. Linux에서 diff hygiene와 SchedulingEngine test를 자동 실행한다.
- `.github/workflows/xcode-gate.yml`: 수동 Xcode Gate. `unit`은 app build/unit, `full`은 clean build·unit/UI를 실행한다. PR 번호를 지정하면 synthetic merge commit을 확인한다.

로컬에서 필요한 검증이 통과하면 개발을 계속한다. 원격 gate URL을 문서 변경·다음 작업 착수의 필수 조건으로 두지 않는다. milestone·배포 후보에서 필요한 integration/기기 검증은 실제로 수행한다. 로컬 결과로 원격 성공을 주장하지 않는다.

GitHub에 이미 설정된 branch protection이나 required check는 이 문서 변경으로 바뀌지 않는다. remote PR을 사용할 때 실제 설정을 확인한다. CI 자동화 개선은 수작업이 반복될 때 작은 별도 변경으로 한다.

## 코드 구조의 자율성

- 지금 필요한 책임을 분리하고, 미래용 빈 layer·placeholder·범용 framework를 만들지 않는다.
- 관련 기능을 구현하는 데 필요한 repository/service/helper 추출은 범위 안에서 진행하고 이유를 기록한다. 명칭 때문에 작업을 중단하거나 새 승인을 요구하지 않는다.
- 파일·줄 수 hard limit, type별 파일, 모든 View의 ViewModel을 강제하지 않는다.
- 독립 변경·재사용·test의 이유가 있는 책임만 분리한다. 관련 없는 전면 재편은 피한다.
- Swift concurrency 검사를 약화하거나 임의 actor/queue 전환으로 오류를 숨기지 않는다.

## 결정과 기록

현재 사용자 지시가 과거 공동 작업 합의보다 우선한다. 제품 의미·schema·권한을 바꾸면 최신 설계 결정과 해당 계획의 관련 부분만 갱신한다. 같은 SHA·run URL·완료 상태를 여러 문서에 복제하지 않는다. 과거 gate는 증거이며 새 착수 승인 절차가 아니다.

완료 보고에는 바뀐 결과, 실제 검사와 한계, 남은 작업을 적는다. PR을 사용한 경우에만 PR 정보를 붙인다.

## 파일 정리

재생성 가능한 build/cache·OS metadata는 제거할 수 있다. worktree는 변경 유무와 commit 보존을 확인하고 Git 명령으로 정리한다. 미추적 사용자 산출물은 불필요함이 불확실하면 프로젝트 밖에 보관해 복구 가능하게 한다. tracked 과거 명세는 실제 소비 여부와 Git 이력 보존을 확인하고 제거한다.

Credential·token·실제 개인정보는 source, fixture, log, screenshot, commit이나 보고서에 넣지 않는다. 원격 리소스·DB·사용자 실데이터 삭제를 로컬 폴더 정리로 확대하지 않는다.
