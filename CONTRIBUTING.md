# Moyeoba 작업 안내

현재는 사용자가 전체 개발을 진행한다. 2026-11-08 지시에 따라 과거 공동 작업 승인·담당자 인계 규칙은 적용하지 않는다.

- 현재 할 일·완료 조건: [P1 실행 계획](docs/P1_IMPLEMENTATION_PLAN.md)
- 코딩 중 지킬 계약: [AGENTS.md](AGENTS.md)
- 작업·검증·정리 방식: [WORKFLOW](docs/WORKFLOW.md)
- 제품과 변경 이유: [PRODUCT_DIRECTION](docs/PRODUCT_DIRECTION.md), [DESIGN_DECISIONS](docs/DESIGN_DECISIONS.md)

현재 작업 → 필요한 검증 → 결과 기록으로 진행한다. Issue·새 branch·PR·외부 review는 선택이며, 선행 merge를 기다리기 위한 대기를 만들지 않는다. 사용자 승인 범위 안의 국소 구조 개선은 진행하고 이유를 남긴다.

계정 격리, 서버 권한, 데이터 무결성, strict concurrency와 실제 검증 기록은 유지한다. 구현하지 않은 미래 계층, 무관한 대규모 refactor와 개인정보가 포함된 fixture는 만들지 않는다.

완료된 P0 계획과 Gate 0는 과거 범위·증거다. 현재 단계의 승인 절차로 다시 실행하지 않는다.
