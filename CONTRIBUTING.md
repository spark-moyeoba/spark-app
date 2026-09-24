# Contributing to Moyeoba

Spark는 프로젝트 및 팀 이름이고, Moyeoba는 iOS 앱의 제품명입니다. 세 core member는 동등한 공동 운영자이며, 역할은 권한 서열이 아니라 주된 책임 영역을 뜻합니다.

상세 기준은 다음 문서가 소유합니다.

- 작업 흐름, review, 파일·폴더 구성, coding agent 규칙: [docs/WORKFLOW.md](docs/WORKFLOW.md)
- 완료된 P0.1 통합 PR 범위와 작업 체크리스트: [docs/P0_1_IMPLEMENTATION_PLAN.md](docs/P0_1_IMPLEMENTATION_PLAN.md)
- 완료된 P0.2 통합 PR 범위와 완료 기준: [docs/P0_2_IMPLEMENTATION_PLAN.md](docs/P0_2_IMPLEMENTATION_PLAN.md)
- 완료된 P0.3 묶음 범위와 잔여 sign-off: [docs/P0_3_IMPLEMENTATION_PLAN.md](docs/P0_3_IMPLEMENTATION_PLAN.md), [docs/P0_3_RELEASE_GATE.md](docs/P0_3_RELEASE_GATE.md)
- P0.4 UI/UX Polish 범위와 완료 기준: [docs/P0_4_IMPLEMENTATION_PLAN.md](docs/P0_4_IMPLEMENTATION_PLAN.md)
- 확정된 P1 Gate 0 결정과 A1–A3 실행 순서: [docs/P1_GATE_0_DRAFT.md](docs/P1_GATE_0_DRAFT.md), [docs/P1_IMPLEMENTATION_PLAN.md](docs/P1_IMPLEMENTATION_PLAN.md)
- 제품·architecture·concurrency 결정과 보류 범위: [docs/DESIGN_DECISIONS.md](docs/DESIGN_DECISIONS.md)

## 기본 작업 흐름

장기 branch는 `main` 하나만 사용합니다. 모든 일반적인 `main` 변경은 최신 `main`에서 만든 짧은 작업 branch와 Pull Request를 통해 반영합니다.

권장 branch prefix는 다음과 같습니다.

```text
feat/<short-slug>
fix/<short-slug>
test/<short-slug>
docs/<short-slug>
refactor/<short-slug>
chore/<short-slug>
```

Issue 번호는 선택 사항입니다. 새로운 기능, domain·architecture 변경, 여러 파일에 걸친 작업, 선행 관계가 있는 작업, coding agent에 맡기는 큰 작업에는 Issue를 사용합니다. 오탈자, 작은 UI 조정, 명확한 bug fix, test·문서 보완 같은 작은 작업은 Issue 없이 진행할 수 있습니다.

### Commit과 PR 단위

P0.1–P0.4의 세부 책임과 순서는 완료 기록으로 유지합니다. P1은 A1→A2→A3를 안전한 실행 단위로 나누되 작업 항목을 GitHub PR과 기계적으로 1:1 대응시키지 않습니다. 독립적인 review 가치가 확인될 때만 묶음을 조정하며, 이미 완료한 묶음은 각 구현 계획의 현황을 따릅니다.

구현 과정은 되돌리거나 검토하기 쉬운 작은 local commit으로 남깁니다. 같은 수직 흐름의 구현과 test가 완료되면 한 번 push하고 하나의 PR을 만듭니다.

다음 변경은 같은 PR에 포함하는 편을 우선합니다.

- 같은 화면이나 사용자 흐름을 연속해서 수정하는 변경
- 앞 변경 없이는 실행하거나 검증할 수 없는 변경
- 구현과 test를 함께 봐야 의미가 있는 변경
- 독립적인 review 가치가 작고 같은 파일을 반복 수정하는 변경

독립적으로 build·검증할 수 있는 architecture 변경이나 서로 관련 없는 기능은 별도 PR로 분리합니다. P1 세부 묶음과 dependency는 [P1 구현 계획](docs/P1_IMPLEMENTATION_PLAN.md)을 따르며, A1 production 착수 전에는 [Gate 0 기록](docs/P1_GATE_0_DRAFT.md)의 별도 entry gate를 확인합니다.

## Pull Request

PR에는 최소한 다음을 기록합니다.

- 무엇을 변경했는지
- 왜 변경했는지
- 어떻게 확인했는지
- 알려진 제한이나 후속 작업이 있는지
- 화면이 바뀌었다면 screenshot

일반 PR은 필수 승인 수를 두지 않습니다. 변경이 크거나 불확실하거나 domain, architecture, concurrency, 개인정보 또는 권한에 영향을 주면 다른 core member에게 review를 요청합니다. `blocking:` comment는 해결하거나 reviewer와 합의한 뒤 merge합니다.

기본 merge 방식은 Squash and merge이며 merge 후 작업 branch를 삭제합니다. `main`에 대한 force push와 `main` branch 삭제는 허용하지 않습니다. P0.1에서는 CODEOWNERS를 사용하지 않습니다.

## Verification

변경 범위에 맞는 검증을 실제로 수행하고 결과를 기록합니다.

- UI: 직접 실행과 관련 화면 확인
- Domain 또는 feature model: 관련 unit test
- SchedulingEngine: package test
- Xcode 설정: clean build
- 문서만 변경: link, 구조와 내용 확인; build/test 생략 가능

실행하지 않은 build나 test를 성공했다고 기록하지 않습니다. Code PR은 `main`을 의도적으로 build 불가능한 상태로 만들지 않습니다.

## 파일과 구조

파일 수나 줄 수에 hard limit를 두지 않으며 type당 파일 하나를 강제하지 않습니다. 현재 PR에서 사용하지 않는 파일, 미래 placeholder, 빈 folder와 불필요한 abstraction을 만들지 않습니다.

- 기존 파일에 추가할 때는 책임이 같고 탐색성과 이해 가능성을 해치지 않는지 확인합니다.
- 여러 화면 상태를 관리하거나 repository 작업과 사용자 action을 조정하는 stateful feature에만 `@Observable` model을 사용합니다.
- 모든 View에 별도 ViewModel을 만들지 않습니다.
- 새 layer, repository, service, shared utility 또는 대규모 folder 재편은 합의 없이 도입하지 않습니다.
- 관련 없는 파일 이동, rename과 refactoring을 같은 PR에 섞지 않습니다.

구체적인 판단 기준은 [docs/WORKFLOW.md](docs/WORKFLOW.md#파일폴더-구성-원칙)를 따릅니다.

## 중요한 결정

다음 변경은 구현 또는 merge 전에 팀과 공유하고 Issue나 PR에 짧게 기록합니다.

- P0.1, P0.2, P0.3, P0.4, P1, P2 범위
- 주요 domain invariant
- Repository 책임과 architecture 경계
- SchedulingEngine public API와 동작 의미
- Concurrency와 actor isolation 기본 규칙
- 개인정보, 권한과 보안 정책
- Persistence, backend와 GitHub 운영 방향

역할 담당자의 의견은 중요한 판단 근거지만 단독 결정권을 의미하지 않습니다. 제품과 architecture에 큰 영향을 주는 결정은 세 core member가 합의합니다.

## Secret, 개인정보와 AI

Secret, credential, 실제 이메일과 학생 개인정보를 source, fixture, commit, Issue, PR, review, screenshot, build log 또는 AI prompt에 포함하지 않습니다.

AI가 생성한 코드도 PR 작성자가 이해하고 책임집니다. 한 번에 하나의 명확한 작업만 맡기고, 실제 diff를 읽고, 가능한 build/test를 수행하며, 이해할 수 없는 abstraction이나 관련 없는 변경을 merge하지 않습니다.
