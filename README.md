# Spark

모임의 약속 시간 결정과 참여자 관리를 간단하게 만드는 scheduling platform입니다.

## Project Goal

Spark는 다음 문제를 해결하는 학생 팀 프로젝트입니다.

- 여러 참여자의 가능한 시간대를 한곳에서 수집
- 핵심 참여자와 운영진의 우선순위를 반영한 시간 추천
- 참석 여부와 일정 변경을 빠르게 공유
- 팀원 모두가 기획, 개발, review, 배포 과정을 경험하는 공동 프로젝트 운영

현재 단계는 **prototype**입니다.

## Core Team

세 구성원은 GitHub에서 동등한 공동 운영자로 참여합니다. 아래 구분은 권한의 차이가 아니라 주된 책임 영역입니다.

| Member | Primary responsibility |
|---|---|
| 이도향 | Product planning, scheduling algorithm, overall coordination |
| 김나현 | Backend, AI pipeline, school program representative |
| 정보라 | Frontend, UI/UX, client integration |

## Collaboration Workflow

1. 작업 내용을 Issue로 정의합니다.
2. `feature/*`, `fix/*`, `docs/*`, `chore/*` branch에서 작업합니다.
3. Pull Request를 생성합니다.
4. 다른 팀원 한 명 이상의 review를 받습니다.
5. discussion이 해결된 뒤 `main`에 merge합니다.

`main`에는 직접 push하지 않는 것을 원칙으로 합니다.

## Planned Repository Structure

```text
frontend/        Client application
backend/         API and server logic
ai/              Scheduling and AI pipeline
infrastructure/  Deployment and cloud configuration
docs/            Product and engineering documents
.github/         Issue and Pull Request templates
```

## Status

- [x] GitHub Organization and private repository created
- [ ] Core team and repository permissions configured
- [ ] Product requirements documented
- [ ] Technical stack finalized
- [ ] Prototype implementation started

## License

This repository is private. No license has been selected yet.
