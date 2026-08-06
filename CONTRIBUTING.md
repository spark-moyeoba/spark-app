# Contributing to Spark

## Shared Ownership

Spark는 학생 팀 프로젝트이며, 핵심 구성원은 동등한 운영 권한을 가집니다. 역할 구분은 의사결정권의 서열이 아니라 주된 책임 영역을 나타냅니다.

## Branch Naming

- `feature/<topic>`: 새로운 기능
- `fix/<topic>`: 버그 수정
- `docs/<topic>`: 문서 변경
- `chore/<topic>`: 설정, 의존성, 정리 작업
- `refactor/<topic>`: 동작 변경 없는 구조 개선

예시:

```text
feature/availability-input
fix/timezone-conversion
docs/api-contract
```

## Workflow

1. 가능한 경우 먼저 Issue를 생성합니다.
2. Issue에 담당자와 완료 조건을 적습니다.
3. 별도 branch에서 작고 설명 가능한 commit으로 작업합니다.
4. Pull Request에 변경 이유, 구현 내용, 검증 방법을 적습니다.
5. 작성자를 제외한 팀원 한 명 이상의 review를 받습니다.
6. review discussion을 해결한 뒤 merge합니다.

## Review Rules

- 권한이 같더라도 자신의 Pull Request를 혼자 승인하고 merge하지 않습니다.
- 코드뿐 아니라 요구사항, 데이터 처리, UI 흐름도 review 대상입니다.
- 큰 설계 변경은 구현 전에 Issue 또는 Discussion에서 합의합니다.
- 긴급 수정도 가능한 한 사후 review 기록을 남깁니다.

## Commit Messages

다음 prefix를 권장합니다.

```text
feat: add availability selection
fix: correct overlapping time calculation
docs: describe scheduling score
refactor: separate participant service
chore: update development tooling
test: add scheduling unit tests
```

## Definition of Done

작업은 다음을 만족할 때 완료로 봅니다.

- 요구사항과 acceptance criteria 충족
- 관련 test 또는 수동 검증 완료
- secret, 개인정보, 불필요한 대용량 파일 미포함
- 필요한 문서 갱신
- 다른 팀원 review 완료
