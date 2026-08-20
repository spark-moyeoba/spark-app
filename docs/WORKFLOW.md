# Spark / Moyeoba 작업 Workflow

이 문서는 Moyeoba의 branch, PR, collaboration, verification process와 파일·폴더 구성 기준을 소유합니다. Coding agent가 구현·review 중 항상 적용할 runtime contract는 root [AGENTS.md](../AGENTS.md)가 유일하게 소유합니다.

- 빠른 참여 규범: [../CONTRIBUTING.md](../CONTRIBUTING.md)
- Coding agent working contract: [../AGENTS.md](../AGENTS.md)
- 완료된 P0.1 통합 PR과 baseline: [P0_1_IMPLEMENTATION_PLAN.md](P0_1_IMPLEMENTATION_PLAN.md)
- 완료된 P0.2 통합 PR과 baseline: [P0_2_IMPLEMENTATION_PLAN.md](P0_2_IMPLEMENTATION_PLAN.md)
- 현재 P0.3 작업 범위와 dependency: [P0_3_IMPLEMENTATION_PLAN.md](P0_3_IMPLEMENTATION_PLAN.md)
- 확정된 제품·기술 결정: [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)

## 운영 원칙

GitHub 규칙의 목적은 구성원을 통제하는 것이 아니라 다음 실수를 방지하는 것입니다.

- 실수로 `main`에 직접 push
- 검증하지 않은 변경 반영
- Force push로 인한 history 손실
- 관련 없는 큰 변경을 공유 없이 merge
- Secret, credential 또는 개인정보 포함

세 core member는 동등한 공동 운영자입니다. 역할은 주된 책임 영역이며 권한 서열이 아닙니다. GitHub 설정은 팀 채팅과 회의를 통한 의사소통을 대체하지 않습니다.

## 작업 흐름

논의나 범위 관리가 필요한 작업은 다음 흐름을 사용합니다.

```text
Issue → branch → implementation → verification → PR
→ 필요한 review 또는 사전 합의 확인 → merge
```

작은 작업은 Issue를 생략할 수 있습니다.

```text
branch → implementation → verification → PR → merge
```

### Issue가 필요한 작업

- 새로운 기능
- Domain rule 또는 architecture 변경
- 여러 파일에 걸친 작업
- 담당자나 선행 작업을 정해야 하는 작업
- Acceptance criteria를 남겨야 하는 작업
- Coding agent에 맡기는 비교적 큰 작업

오탈자, 작은 UI 조정, 명확한 bug fix, test·문서 보완과 dependency가 없는 소규모 refactoring은 Issue를 생략할 수 있습니다.

### Branch

장기 branch는 `main` 하나만 사용합니다. 작업 branch는 최신 `main`에서 생성합니다.

```text
feat/<short-slug>
fix/<short-slug>
test/<short-slug>
docs/<short-slug>
refactor/<short-slug>
chore/<short-slug>
```

Issue 번호는 선택적으로 포함합니다. Dependent 작업은 선행 PR이 `main`에 merge된 후 최신 `main`에서 새 branch를 만듭니다. Stacked PR은 기본적으로 사용하지 않습니다.

### Pull Request

모든 일반적인 `main` 변경은 PR을 통해 반영합니다. PR에는 다음을 간결하게 기록합니다.

- 변경 내용과 이유
- 실제 verification과 결과
- 알려진 문제와 후속 작업
- 화면 변경 screenshot

Draft PR은 선택 사항입니다. 일률적인 변경 줄 수나 파일 수 제한은 두지 않지만 서로 독립적인 기능과 관련 없는 refactoring은 분리합니다.

### Review

모든 PR에 review나 승인 수를 강제하지 않습니다. 다음 경우에는 review를 요청합니다.

- 작성자가 구현에 확신이 없음
- 다른 담당 영역에 영향을 줌
- 변경이 크거나 이해하기 어려움
- Domain, architecture 또는 concurrency 변경
- 개인정보 또는 권한 규칙에 영향
- AI 생성 코드 중 충분히 검증하지 못한 부분

Comment는 필요할 때 다음 prefix를 사용합니다.

- `blocking:` merge 전에 해결하거나 reviewer와 합의
- `suggestion:` 더 나은 대안
- `nit:` 선택적인 작은 개선
- `question:` 설명 요청

모든 일반 comment를 해결할 필요는 없지만 `blocking:` 항목은 남겨둔 채 merge하지 않습니다.

### Merge와 복구

기본 merge 방식은 Squash and merge입니다. Branch 내부의 WIP와 review 반영 commit은 허용합니다. Merge 후 작업 branch를 삭제합니다.

문제가 발생하면 다음 순서로 복구합니다.

1. 문제가 발생한 squash commit 확인
2. 필요한 경우 revert PR 생성
3. 원인을 별도 `fix/` branch에서 수정
4. 변경 범위에 맞게 재검증
5. 새 PR로 반영

P0.1에는 복잡한 production emergency 절차를 만들지 않습니다.

## Main 보호와 CI

가능한 GitHub 설정 범위에서 `main`에는 다음 최소 보호만 적용합니다.

- Pull Request를 통한 변경
- Force push 차단
- `main` branch 삭제 차단

P0.1에서는 필수 승인 인원, CODEOWNERS, stale approval 취소, 모든 conversation 해결, signed commit, merge queue와 path별 reviewer 규칙을 강제하지 않습니다. GitHub plan이나 repository visibility로 기술적 보호를 사용할 수 없더라도 같은 원칙을 팀 합의로 운영하며 유료 plan을 필수 조건으로 만들지 않습니다.

CI는 macOS runner 비용을 iteration loop에서 분리하기 위해 두 workflow로 운영합니다.

- **PR Quick Gate** (`.github/workflows/ci.yml`): 모든 `main` 대상 PR에서 자동 실행합니다. Ubuntu의 Swift 6.3.3 container에서 diff hygiene(`git diff --check`)과 SchedulingEngine package test를 실행합니다. Required check가 path filter 때문에 skip되면 pending으로 남아 merge를 막을 수 있으므로 path filter 없이 항상 실행하며, required check로는 Quick Gate만 지정합니다.
- **Xcode Gate** (`.github/workflows/xcode-gate.yml`): macOS 26 runner에서 `workflow_dispatch`로만 실행합니다. `pr_number`를 지정하면 GitHub API로 mergeability 재계산을 강제한 뒤 해당 PR의 synthetic merge commit(`refs/pull/<N>/merge`)을 checkout하고 `merge_commit_sha` 일치를 확인하므로, 자동 `pull_request` CI와 같은 의미의 merged result를 검사합니다. Conflict 상태 PR은 명시적으로 실패합니다. `pr_number`를 비우면 dispatch한 ref의 HEAD를 검사합니다. 두 level 모두 Darwin Foundation에서 SchedulingEngine package test를 함께 실행합니다.
  - `unit`: app build + unit test (`MoyeobaTests`)
  - `full`: clean build + 전체 test plan(unit + UI). 실패하면 `.xcresult` result bundle을 artifact로 업로드합니다(보존 7일).

Merge discipline은 다음과 같습니다.

- Code PR은 merge 전에 `pr_number`를 지정한 Xcode Gate `unit` 통과를 확인하고, 실행한 workflow run URL을 PR description이나 comment에 기록해 verification provenance를 남깁니다. 문서만 변경한 PR은 Xcode Gate를 생략할 수 있습니다.
- Milestone 완료와 release candidate에는 Xcode Gate `full`을 실행합니다.
- CI workflow 자체나 Xcode 환경(`DEVELOPER_DIR`, `DESTINATION` 등)을 바꾸는 PR은 main의 workflow가 아직 옛 버전이므로 해당 PR branch에서 dispatch합니다. `workflow_dispatch` workflow는 파일이 default branch에 merge된 뒤부터 수동 실행할 수 있습니다.

Dispatch run은 PR checks에 자동으로 붙지 않으므로 위 provenance 기록이 gate 통과 증거입니다. 모든 UI test나 전체 test plan을 매 PR마다 강제하지 않습니다.

## Verification과 Definition of Done

작성자는 변경 범위에 맞는 검증을 수행합니다.

- UI 변경: 직접 실행과 주요 화면 확인
- Domain 변경: 관련 unit test
- SchedulingEngine 변경: package test
- Xcode 설정 변경: clean build
- 문서 변경: link, 구조, 일관성 확인

실행하지 않은 검증을 성공했다고 기록하지 않습니다. 실행할 수 없다면 정확한 이유와 후속 검증 방법을 기록합니다. Code PR은 `main`을 의도적으로 build 불가능한 상태로 만들지 않습니다. 문서만 변경한 PR은 build와 test를 생략할 수 있습니다.

P0.1 전체 완료 조건은 [P0_1_IMPLEMENTATION_PLAN.md](P0_1_IMPLEMENTATION_PLAN.md#p01-완료-판정)에서 기능 범위와 분리해 판정합니다.

## 파일·폴더 구성 원칙

### 목표

파일 수를 줄이거나 늘리는 것 자체를 목표로 하지 않습니다.

- 현재 PR에서 실제로 사용하는 코드와 파일만 생성
- 미래 기능을 예상한 파일·folder·계층 금지
- 같은 책임의 작은 코드를 기계적으로 분산하지 않음
- 서로 다른 독립 책임을 하나의 거대한 파일에 몰아넣지 않음
- 이름과 위치를 보고 주요 책임을 찾을 수 있게 구성

> 필요한 책임은 명확히 분리하되, 미래를 예상해 파일과 계층을 만들지 않는다. 파일 수를 줄이기 위해 거대한 파일을 만들지도 않고, 형식을 맞추기 위해 작은 파일을 기계적으로 늘리지도 않는다.

### Hard limit 금지

다음 제한은 사용하지 않습니다.

- PR당 최대 파일 수
- 파일당 최대 줄 수
- Feature당 파일 하나
- Type당 파일 하나
- Protocol, enum 또는 extension별 개별 파일 강제

파일 수와 파일 크기는 review 신호일 수 있지만 acceptance criterion이나 기계적인 실패 조건이 아닙니다. 명세에 나열된 type 목록을 파일 목록으로 해석하지 않습니다.

### 기존 파일에 추가할 때

새 코드를 기존 파일에 넣기 전 다음을 확인합니다.

- 기존 코드와 책임이 같은가
- 탐색성과 이해 가능성을 해치지 않는가
- 독립적으로 변경되거나 test될 이유가 현재 존재하는가
- 기존 파일에 추가하는 편이 중복과 불필요한 추출을 줄이는가

책임이 다르거나 기존 파일의 이해 가능성이 크게 떨어진다면 별도 파일을 검토합니다.

### 새 파일 생성 기준

다음 중 하나 이상에 해당하면 별도 파일을 만들 수 있습니다.

- 독립된 domain 또는 feature 책임
- 여러 feature나 파일에서 실제 사용
- 독립적으로 test할 가치가 있는 business logic
- View, feature model, repository처럼 lifecycle과 책임이 명확히 다름
- 기존 파일에 포함하면 탐색성과 이해 가능성이 크게 떨어짐
- Xcode project, scheme, test plan, resource처럼 도구상 독립 파일이 필요함

Architecture가 있어 보이거나 나중에 필요할 수 있다는 이유만으로 만들지 않습니다.

### 같은 파일에 둘 수 있는 대상

작고 긴밀하게 결합됐다면 다음 코드를 같은 파일에 둘 수 있습니다.

- Feature 내부에서만 사용하는 작은 route enum
- 특정 View의 작은 UI state와 subview
- 특정 feature model에 종속된 private helper
- 하나의 domain 개념을 구성하는 작은 보조 value
- 짧고 한정적인 extension
- Preview 전용 sample
- 하나의 test suite에서만 사용하는 fixture와 helper

가능하면 `private` 또는 file-local access control을 사용합니다. 별도 이름과 위치가 탐색성, 재사용성 또는 독립 test 가능성을 실제로 높일 때만 추출합니다.

### 금지하는 구조

P0.1에서는 다음을 만들지 않습니다.

- 구현이 없는 빈 파일과 placeholder
- 미래 기능용 protocol, DTO, service, model
- 한 번만 호출되는 trivial wrapper
- 의미 없는 manager, coordinator, provider
- 실제 전략이 하나뿐인 strategy 계층
- 단순 변환용 mapper protocol과 mapper class
- 한두 상수만 담은 namespace 파일
- 작은 extension의 기계적인 type별 분리
- 파일이 거의 없는 중첩 folder
- 동일 helper의 feature별 중복
- 이후 PR에서 폐기할 임시 View나 mock layer

### Folder

Folder는 현재 존재하는 파일을 의미 있게 묶어 탐색성을 높일 때만 만듭니다. 미래 파일, 일반적인 Clean Architecture 예시, 파일 하나 보관 또는 Presentation/Domain/Data 형태를 맞추기 위해 만들지 않습니다.

기존의 얇은 feature 중심 architecture를 유지합니다. Feature 내부 책임이 실제로 복잡해지기 전에는 평평한 구조를 사용합니다.

### View와 feature model

모든 View에 별도 ViewModel이나 feature model을 만들지 않습니다.

- 일시적인 표시 상태는 View가 소유 가능
- 여러 화면 상태를 관리하거나 repository 작업과 사용자 action을 조정하는 stateful feature에만 `@Observable` model 사용
- Business rule과 repository mutation을 파일 수를 줄이기 위해 View에 넣지 않음
- 한 화면 전용 작은 subview는 같은 파일에 배치 가능
- 실제 반복 사용이나 독립 책임이 확인된 component만 추출

### Test

Production type마다 test 파일 하나를 만들지 않습니다. 동일 책임, behavior 집합, fixture, setup, repository invariant 또는 feature model 흐름을 기준으로 묶습니다.

Test helper는 여러 suite에서 같은 의미로 공유되고 이해 가능성을 높일 때만 추출합니다. 한 test file에서만 사용하는 작은 helper는 그 파일 안에 둘 수 있습니다. 반대로 관련 없는 behavior를 하나의 거대한 test 파일에 모으지 않습니다.

### 구조적 자율성

PR 명세는 책임 경계, 포함·제외 범위, domain invariant, acceptance criteria와 verification을 고정합니다. 구체적인 Swift 파일 이름과 type 배치는 고정하지 않습니다.

Agent는 다음 변경을 임의로 하지 않습니다.

- 새로운 architecture layer
- 새로운 repository 또는 service
- 여러 feature가 의존하는 global utility
- 새로운 공통 abstraction
- 기존 folder 구조의 대규모 재편
- PR 범위를 벗어난 파일 이동과 rename

필요하다고 판단하면 구현하지 않고 이유, 대안과 영향 범위를 완료 보고에 남깁니다.

### 구현 전·후 점검

작업 시작 전:

- 기존 파일에 자연스럽게 추가할 수 있는가
- 유사한 model이나 helper가 이미 있는가
- 새 파일이 현재 PR에서 실제 사용되는가
- 새 folder가 지금 필요한가

작업 완료 후:

- 사용되지 않는 파일과 type이 없는가
- 비슷한 helper가 중복되지 않았는가
- 작은 파일이 불필요하게 흩어져 있지 않은가
- 하나의 파일이 여러 독립 책임을 떠안지 않았는가
- 후속 PR을 위해 미리 만든 파일이 없는가
- 관련 없는 파일을 이동하거나 수정하지 않았는가

현재 PR에서 새로 만든 불필요한 구조는 정리합니다. 관련 없는 기존 구조까지 함께 refactoring하지 않습니다.

### 판단 순서

파일 분리가 애매하면 다음 순서로 판단합니다.

1. 현재 PR에서 실제로 필요한가
2. 기존 파일과 같은 책임인가
3. 별도 이름과 위치가 탐색성을 높이는가
4. 현재 독립적으로 변경되거나 test될 이유가 있는가
5. 추출이 실제 복잡도를 줄이는가

답이 불명확하면 단순한 구조로 구현합니다. 반복, 재사용 또는 복잡성이 실제로 확인된 뒤 별도 refactoring PR에서 추출합니다.

## Architecture와 Domain 결정

다음 변경은 구현 또는 merge 전에 팀과 공유하고 Issue나 PR에 짧게 기록합니다.

- Milestone 범위
- 주요 domain invariant
- Repository 책임과 architecture 경계
- SchedulingEngine public API와 의미
- Concurrency와 actor isolation 기본값
- 개인정보, 권한과 보안 정책
- Persistence와 backend 방향
- GitHub 운영 규칙

기존 합의를 바꾸는 결정은 [DESIGN_DECISIONS.md](DESIGN_DECISIONS.md)에 반영합니다. 역할 담당자의 의견을 우선 참고하되 제품과 architecture에 큰 영향을 주는 결정은 세 core member가 합의합니다.

## Secret과 개인정보

Secret, credential, 실제 이메일과 학생 개인정보를 다음 위치에 포함하지 않습니다.

- Source와 fixture
- Commit message
- Issue와 PR
- Review comment
- Screenshot
- Build/test log
- AI prompt

노출된 credential은 단순히 다음 commit에서 지우는 것으로 끝내지 않습니다. Credential을 폐기하거나 교체하고 필요한 경우 Git history 정리를 검토합니다.

## Coding agent 협업

구현·review 중 적용할 context loading, persistence·determinism·architecture guardrail과 targeted-review trigger는 root [AGENTS.md](../AGENTS.md)만 authoritative text로 유지합니다. Agent 작업에도 이 문서의 동일한 branch → verification → PR → review → merge 절차를 적용하며, dependent 작업은 선행 PR merge 후 최신 `main`에서 시작합니다.

Agent는 명시적인 요청 없이 PR을 merge하거나 다음 PR로 넘어가지 않습니다.

Agent의 PR handoff에는 다음을 포함합니다.

- Branch 이름
- Base commit SHA
- 변경 파일 요약
- 완료한 acceptance criteria
- 실행한 build/test 명령과 결과
- 실행하지 못한 검증과 이유
- 알려진 제한과 후속 작업
- PR URL 또는 생성 준비 상태와 실제 merge 여부

변경 파일 요약에는 주요 production 파일, 새 folder, 삭제·통합한 파일과 계획에 없던 구조적 파일의 이유를 표시합니다. 일반 View, test와 resource 파일을 하나씩 장황하게 정당화하지 않습니다. 새로운 layer, shared utility, protocol, service 또는 folder를 추가했다면 현재 PR에서 필요한 이유를 반드시 설명합니다.
