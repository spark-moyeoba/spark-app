# 모여봐(Moyeoba) P0.2 코드리뷰 검토 및 반영 결정

> **목적**  
> GitHub Issue #6 `code review by nahyun`의 통합 리뷰를 현재 P0.2 구현 계획 및 실제 브랜치 코드와 대조하여,  
> 무엇을 **P0.2 merge 전에 수정할지**, 무엇을 **제품 결정으로 남길지**, 무엇을 **의도된 설계로 유지할지** 정리한 문서입니다.
>
> 이 문서는 원 리뷰를 그대로 수정 목록으로 사용하는 대신, **현재 제품 계약과 architecture를 기준으로 triage한 최종 판단본**입니다.

---

## 1. 검토 대상

| 항목 | 내용 |
|---|---|
| 저장소 | `spark-moyeoba/spark-app` |
| Issue | `#6 code review by nahyun` |
| 리뷰 대상 브랜치 | `codex/test/p0-2-release-gate` |
| 리뷰 대상 커밋 | `6d98aaa` — `implement P0.2 changes` |
| 검토 기준 | `P0_2_IMPLEMENTATION_PLAN.md`, 현재 P0.2 product/domain 계약, 실제 `6d98aaa` 코드 |
| 원 리뷰 방식 | Windows 환경 정적 분석, Xcode build/test 미실행 |

원 리뷰는 persistence, waitlist, Calendar, SchedulingEngine, UI, test까지 넓게 확인했고 전반적인 정적 분석 품질은 높다.

다만 리뷰어가 부록에서 `docs/P0_2_IMPLEMENTATION_PLAN.md`, `docs/DESIGN_DECISIONS.md` 등을 **미독**으로 명시했기 때문에, 일부 항목은 이미 의도적으로 확정된 제품 정책을 bug 또는 판단 이슈로 다시 제기하고 있다.

따라서 **리뷰의 severity를 그대로 merge 기준으로 사용하지 않는다.**

---

# 2. 최종 결론

P0.2 전체 architecture나 A~H 구현 구조를 다시 뜯을 필요는 없다.

핵심 수정 범위는 다음과 같이 좁힌다.

## P0.2 merge 전 필수

1. **A1 + F1** — `.readFailure`에서 destructive reset을 노출하지 않도록 recovery affordance 분리
2. **B1** — 종료된 Event에 대한 participant/waitlist mutation 차단
3. **C2** — Apple Calendar `authorizationChanged` async path에 stale revision guard 추가
4. **D1** — `allRequiredParticipantsAvailable` fact의 construction contract 보강
5. **A5** — snapshot load 전에 파일 크기 상한 검증
6. **E5** — Home의 `오늘` 상태가 자정 이후 stale되지 않도록 수정
7. **E6** — 영속성 도입 이후 잘못된 일정 삭제 안내 문구 수정
8. **F3** — release gate test count 재실행 후 실제 값으로 문서 갱신

## 같은 fix branch에서 여유가 있으면

- **A2** — snapshot file protection
- **A4** — orphan temporary file boot-time cleanup
- **A8** — production seed construction crash를 throwing path로 전환
- **E1 + E2** — `DateFormatter` / Seoul `Calendar` 재생성 제거
- **B8** — participant mutation에서 `currentUserID` 대신 이미 authorize된 `actingUserID` 사용

## 제품 결정 후 반영 여부 결정

- **C1** — all-day + `.notSupported` Calendar event를 busy로 볼지
- **B2** — waitlist offer 만료를 `event.start`에 clamp할지
- **B9** — expired offer seat와 direct attendance response가 경합할 때 우선순위

## 현재 설계대로 유지

- **D2** — `.earlier/.later`가 날짜보다 **하루 중 시각**을 우선하는 ranking
- **B7** — 실제 reschedule 시 waitlist 및 active offer reset

## P0.2 이후 hardening / cleanup

- **A3**, **A6**, **A9–A11**
- **C3–C5**
- **D3–D5**
- **E3/E4**, 기타 low-priority UI/performance cleanup
- **F4–F8**

---

# 3. P0.2 merge 전 필수 수정

## A1 + F1 — `.readFailure`에 destructive reset을 노출하지 않기

### 현재 상태

Persistence load 단계는 다음 실패를 구분한다.

- `.corrupt`
- `.unsupportedVersion`
- `.readFailure(.permissionDenied / .io)`

하지만 bootstrap 이후 recovery UI는 이유와 상관없이 다음 두 action을 모두 제공한다.

- `다시 시도`
- `앱 데이터 초기화` (`destructive`)

즉 내부 type은 실패 의미를 구분하고 있지만 사용자 affordance는 구분하지 않는다.

### 문제

`readFailure`는 데이터가 손상된 상태가 아니다.

예:

- protected data 접근 불가
- 일시적인 file permission issue
- 순간적인 I/O failure

이 상태에서 reset을 허용하면 **정상 snapshot을 사용자가 직접 삭제하는 경로**가 생긴다.

### 수정 방향

`AppBootstrapRecovery` 또는 presentation layer에 destructive reset 허용 여부를 명시한다.

권장 정책:

| Recovery reason | Retry | Reset |
|---|---:|---:|
| `corrupt` | O | O |
| `readFailure` | O | **X** |
| `unsupportedVersion` | O | 제품 판단 |
| seed/environment/catch-up failure | 원인별 판단 | 원인별 판단 |

최소 수정:

```swift
var allowsDestructiveReset: Bool
```

또는 동일 의미의 derived property를 recovery model에 두고 UI가 이를 따른다.

### 테스트

기존 F1의 단순한 "distinct recovery reason" 검증을 넘어 다음을 단언한다.

- `.readFailure` → `recovery.reset`이 존재하지 않음
- `.corrupt` → `recovery.reset`이 존재함
- retry action은 유지됨

### 결정

**P0.2 merge blocker**

---

## B1 — 종료된 Event에 participant/waitlist mutation 차단

### 현재 상태

Organizer command:

- `updateDetails`
- `reschedule`
- `cancel`

에는 upcoming guard가 있다.

반면 다음 participant/waitlist command는 active lifecycle만 확인하고 시간 경계를 검사하지 않는다.

- `respond`
- `joinWaitlist`
- `leaveWaitlist`
- `reviewWaitlist`
- `respondToWaitlistOffer`

### 문제

종료된 Event에서도 다음 상태 변경이 가능해질 수 있다.

- attendance response 변경
- 새 waitlist request
- waitlist approval
- 새 offer 생성
- 과거 Event에 attending 전환

이는 durable Event history의 의미를 깨뜨린다.

### 수정 방향

새 lifecycle abstraction을 만들지 않는다.

기존 repository command 경계에 작은 time guard를 적용한다.

정책은 다음 둘 중 하나로 명시해야 한다.

1. `event.start >= now`
2. `event.end > now`

Organizer의 기존 `requireUpcoming`과 participant command의 의미가 반드시 같을 필요는 없다.

참가자 응답은 "진행 중 Event에서 attendance 변경을 허용할지" 제품적으로 판단한 뒤 기준을 정한다.

### 테스트

최소:

- 종료 Event `respond` 거부
- 종료 Event `joinWaitlist` 거부
- 종료 Event `reviewWaitlist` 거부
- 종료 Event `respondToWaitlistOffer` 거부
- mutation failure 후 기존 state 보존

### 결정

**P0.2 merge blocker**

---

## C2 — `authorizationChanged` async stale task guard

### 현재 상태

Apple Calendar busy fetch flow에서 대부분의 async completion/catch path는 다음을 확인한다.

```swift
guard requestedRevision == draftRevision else { return }
```

그러나:

```swift
catch AppleCalendarBusyProviderError.authorizationChanged
```

경로에는 이 guard가 없다.

### 문제

Calendar authorization이 바뀌는 동안 사용자가 draft를 수정하면 오래된 task가 새 draft의 UI state를 덮어쓸 수 있다.

Swift concurrency data race는 아니지만 **feature revision race**다.

### 수정 방향

`authorizationChanged` catch에서도 다른 catch와 동일하게 revision guard를 적용한다.

필요하다면 해당 path에서 recommendation calculation을 계속할지 여부도 기존 fallback contract와 일치시킨다.

### 결정

**P0.2 merge blocker**

---

## D1 — `allRequiredParticipantsAvailable` fact contract 보강

### 현재 상태

Recommendation fact 생성은 사실상 다음 조건만 본다.

```swift
if candidate.requiredParticipantCount > 0 {
    facts.append(.allRequiredParticipantsAvailable)
}
```

현재 정상 app pipeline에서는 `FeasibleCandidate`가 selectable evaluation에서 생성되므로 결과적으로 이 문구는 참이다.

하지만 `FeasibleCandidate`의 public initializer 자체는 required participant identity나 실제 availability 검증을 강제하지 않는다.

### 문제

package public contract 관점에서는 invalid `FeasibleCandidate`를 직접 만들 수 있고, 그 경우 사실이 아닌 recommendation fact를 생성할 수 있다.

### 수정 방향

큰 모델 확장보다 **construction boundary를 좁히는 방향**을 우선한다.

검토 순서:

1. `FeasibleCandidate` 직접 public construction이 실제 외부 API에 필요한지 확인
2. 필요 없다면 initializer visibility 축소
3. 필요하다면 construction invariant를 강화
4. required identity를 모델에 추가하는 것은 실제 두 번째 사용처가 생길 때만 고려

### 테스트

invalid candidate를 외부에서 만들 수 없거나, 만들더라도 false fact가 생성되지 않는다는 계약을 고정한다.

### 결정

**P0.2 merge 전 처리**

---

## A5 — snapshot 파일 크기 상한

### 현재 상태

`load()`가 `Data(contentsOf:)`로 파일 전체를 메모리에 올린다.

그 이후:

- schema header parsing
- full JSON decode

가 이어진다.

### 문제

비정상적으로 큰 snapshot은 typed recovery에 도달하기 전에 memory pressure / OOM으로 process를 종료시킬 수 있다.

### 수정 방향

파일을 읽기 전에 file size를 조회하고 P0.2 snapshot으로 합리적인 hard cap을 둔다.

예시:

```text
32 MB
```

정확한 값은 실제 expected snapshot 크기를 보고 확정한다.

초과 시:

- crash하지 않음
- `.corrupt` 또는 별도 typed load failure
- recovery UI 도달

### 결정

**작은 방어 코드이므로 P0.2 merge 전 반영**

---

## E5 — Home의 `오늘` 자정 갱신

### 문제

Home model이 생성 시 한 번만 `clock.now()`를 기준으로 selected date를 정하면, 앱을 켜둔 채 자정을 넘겼을 때 어제 상태가 유지될 수 있다.

### 수정 방향

새 background subsystem을 만들지 않는다.

기존 app/feature refresh lifecycle 또는 다른 model에서 이미 사용 중인 clock invalidation pattern을 재사용한다.

### 결정

**correctness fix로 merge 전 반영**

---

## E6 — 일정 삭제 안내 문구 수정

### 현재 문구

> 삭제한 일정은 현재 앱 실행 중에 복구할 수 없어요.

P0.2는 persistence가 도입되었으므로 실제 의미는 더 강하다.

### 수정 방향

영구 삭제라는 사실을 정확하게 표현한다.

예:

> 삭제한 일정은 앱을 다시 실행해도 복구되지 않아요.

또는 더 짧게:

> 삭제한 일정은 복구할 수 없어요.

### 결정

**merge 전 수정**

---

## F3 — release gate 숫자 갱신

원 리뷰가 정적으로 센 test count와 현재 release gate 문서 숫자가 일치하지 않는다.

원 리뷰 기준:

| Suite | 문서 | 정적 집계 |
|---|---:|---:|
| SchedulingEngine | 32 | 32 |
| App unit | 154 | 156 |
| UI | 16 | 18 |

리뷰어는 Xcode를 실행하지 못했으므로 실제 pass count를 확정하지 않았다.

### 수정 방향

Mac/Xcode 환경에서 실제 gate를 다시 실행한 뒤:

- 실행된 test count
- passed test count
- simulator / Xcode version
- 실행 일자

를 문서에 실제 값으로 기록한다.

### 결정

**release gate 신뢰성 문제이므로 merge 전 갱신**

---

# 4. 같은 fix branch에서 여유가 있으면 반영

## A2 — snapshot file protection

현재 temporary snapshot write는 `.withoutOverwriting`만 사용한다.

P0.2 snapshot에는 다음이 들어갈 수 있다.

- display name
- email
- schedule
- group membership
- Event / waitlist state

따라서 iOS Data Protection을 명시하는 방향은 적절하다.

### 주의

A2를 A1보다 먼저 적용하지 않는다.

강한 protection class는 잠금 상태 read failure 발생 가능성을 높일 수 있으므로 destructive recovery를 먼저 막아야 한다.

### 권장

- A1 선행
- temporary file write 시 protection 적용
- directory protection default도 함께 검토
- backup 포함 여부 문서화

### 결정

**반영 권장, 단 A1 이후**

---

## A4 — orphan temporary file cleanup

Atomic replace 직전 process가 종료되면 sibling `.tmp`가 남을 수 있다.

기존 `replace()`가 다른 temporary file을 지우지 않는 테스트는 유지한다.

cleanup 책임은 replace 내부가 아니라 **boot-time directory maintenance**로 둔다.

### 결정

**있으면 좋음. P0.2 구조 변경 없이 추가 가능**

---

## A8 — production seed crash 제거

현재 demo seed helper는 invariant 실패 시:

```swift
preconditionFailure(...)
```

한다.

하지만 bootstrap abstraction은 `SeedProvider`를 throwing closure로 이미 정의하고 `seedConstructionFailure` recovery reason도 갖고 있다.

### 문제

복구 abstraction을 만들어 놓고 production seed path가 crash하면 구조가 서로 맞지 않는다.

### 수정 방향

seed construction failure를 `throw`로 전파한다.

### 결정

**작고 구조적으로 깔끔한 수정. 여유 시 P0.2에 포함**

---

## E1 + E2 — formatter / Calendar caching

현재 `MoyeobaDateText.formatter()`는 호출마다 `DateFormatter`를 생성하고 `seoulCalendar()`도 반복 생성한다.

### 평가

리뷰의 "높음" severity는 과하다.

실제 correctness/data loss 문제가 아니며 measurement도 없다.

그러나 수정 비용이 매우 작으므로 정리할 가치가 있다.

### 수정 방향

- 자주 쓰는 formatter를 static cache로
- Seoul Calendar / TimeZone도 immutable static value로
- UI formatting semantic은 변경하지 않음

### 결정

**low-risk optimization**

---

## B8 — `actingUserID` 사용

현재 participant mutation은:

1. `authorize(actingUserID)`
2. 실제 participant lookup/mutation은 `currentUserID`

패턴을 사용한다.

현재 authorize가 `actingUserID == currentUserID`를 강제하므로 즉시 취약점은 아니다.

### 문제

향후 authorize 정책이 바뀌면 call-site가 조용히 잘못된 user를 mutation할 수 있다.

### 수정 방향

인가를 통과한 command에서는 실제 mutation identity도 `actingUserID`를 사용한다.

### 결정

**무위험 리팩터링에 가까워 여유 시 반영**

---

# 5. 제품 결정이 필요한 항목

## C1 — all-day + `.notSupported` Calendar Event

### 현재 정책

Calendar projection은:

- cancelled 제외
- `.free` 제외
- 나머지는 busy

즉 `.notSupported`도 busy다.

또 `isAllDay`를 별도로 다루지 않는다.

### 사용자 영향

구독 Calendar의 다음 항목이 하루 전체를 busy로 만들 수 있다.

- 공휴일
- 생일
- 학사 일정
- 기타 all-day subscription event

모임 scheduling 앱에서는 특히 공휴일을 하루 전체 unavailable로 만드는 결과가 어색할 수 있다.

### 선택지

1. all-day + `.notSupported`는 free 취급
2. Calendar source 선택 UI 도입
3. 현재 정책 유지
4. all-day source를 UI에서 별도 표현

### 판단

P0.2에서 Calendar source 선택 UI까지 추가하는 것은 범위가 커질 수 있다.

따라서 가장 작은 정책 변경은:

```text
all-day && availability == .notSupported
→ scheduling busy에서 제외
```

이지만 실제 EventKit behavior를 실기기에서 확인한 뒤 결정한다.

### 결정

**제품 판단 후 테스트와 함께 변경**

---

## B2 — waitlist offer expiry를 Event 시작에 clamp할지

### 현재 P0.2 계약

> Offer 기간은 생성 시각부터 24시간이며 절대 `offerExpiresAt`으로 저장한다.

따라서 현재 구현의:

```swift
now + 24h
```

는 spec과 일치한다.

### 리뷰 제안

```swift
min(now + 24h, event.start)
```

### 평가

리뷰 제안은 UX 관점에서는 합리적이지만 **bug fix가 아니라 product rule 변경**이다.

B1에서 이미 종료 Event mutation을 차단하면 심각성은 줄어든다.

참고: B1(`event.end > now` guard) 적용 이후, event 종료를 넘겨 살아 있는 offer에
대한 응답은 `.expired` 결과 대신 `eventEnded` 오류로 거부된다.

### 결정

**현재 P0.2에서는 유지 가능. 이후 실제 UX 보고 정책 결정**

---

## B9 — expired seat와 direct attendance response 우선순위

현재 reconcile:

```text
1. expire offers
2. current action
3. offer approved entries
```

따라서 만료로 빈 좌석이 생긴 직후 direct attendance response가 들어오면 approved waitlist보다 먼저 좌석을 가져갈 수 있다.

### 평가

현재 계약의 reconcile 순서와는 일치한다.

다만 waitlist의 의미를 "승인된 사용자가 우선권을 갖는다"로 볼 경우 정책 충돌이 생긴다.

### 결정

**코드 correctness보다 queue policy 문제. 제품 결정 후 수정**

---

# 6. 현재 설계대로 유지할 항목

## D2 — `.earlier/.later` ranking

리뷰는 다음 동작을 문제로 제기했다.

> "다음 주 09:00"이 "내일 18:00"보다 먼저 추천될 수 있다.

하지만 이는 현재 P0.2에서 명시적으로 정한 semantics다.

`earlier/later`는:

> **하루 중 이른/늦은 시간 선호**

이며 가까운 날짜 선호가 아니다.

UI도:

- `하루 중 이른 시간 우선`
- `하루 중 늦은 시간 우선`

으로 표현하도록 계획되어 있다.

따라서 local start minute을 absolute date보다 먼저 비교하는 현재 구현은 계약과 일치한다.

### 결정

**Won't fix**

단, 향후 사용자 테스트에서 의미가 혼동된다면 새로운 preference를 별도로 추가할 수 있다.

예:

- 가까운 날짜 우선
- 하루 중 이른 시간 우선

둘을 하나의 옵션으로 섞지 않는다.

---

## B7 — reschedule 시 waitlist reset

리뷰는 reschedule에서 `waitlist: []`가 되는 것을 문제로 제기했다.

그러나 P0.2 plan은 실제 시간 변경 시:

- creator → attending
- 나머지 participant → pending
- waitlist 제거
- active offer 제거

를 **한 transaction에서 수행**하도록 명시한다.

시간이 달라졌는데 기존 waitlist와 offer를 유지하면 이전 시간 기준 의사를 새 시간에 조용히 승계하는 문제가 생긴다.

### 결정

**logic 유지**

다만 UI confirmation에서 다음 사실을 알릴 필요는 있다.

> 시간을 변경하면 기존 참석 응답과 대기 상태가 초기화됩니다.

즉 B7은 repository bug가 아니라 **UX disclosure 문제**로만 다룬다.

---

# 7. 리뷰 제안을 그대로 반영하면 안 되는 항목

## E7 — missing busy record를 "fully available"로 해석

원 리뷰는 busy record가 없는 participant를 완전히 free로 해석할 것을 제안했다.

이 방향은 채택하지 않는다.

```text
missing availability ≠ known fully available
```

record가 없다는 것은:

- 아직 로드되지 않음
- 데이터 누락
- fixture 누락
- 실제 empty availability

중 무엇인지 구분할 수 없다.

이를 자동으로 fully available로 바꾸면 scheduling이 과도하게 낙관적이 된다.

### 더 나은 방향

둘 중 하나를 선택한다.

1. 모든 participant가 반드시 availability record를 가져야 한다는 invariant 강화
2. `unknown`과 `known empty`를 명시적으로 구분

### 결정

**리뷰 수정안은 반영하지 않음**

---

## F4 — 테스트 더블 공통 abstraction 즉시 추출

원 리뷰는 여러 test file의 repository double 중복을 하나의 기본 구현으로 합치자고 제안했다.

현재 P0.2의 파일/architecture 원칙은:

> 실제 두 번째 사용처나 durable 의미가 생기기 전에는 abstraction을 미리 만들지 않는다.

test double 중복은 불편하지만, 하나의 generic fake가 모든 테스트 요구를 떠안기 시작하면 오히려 coupling이 커질 수 있다.

### 결정

현재는 유지.

다음 상황이 생기면 추출한다.

- protocol 변경 때 반복 수정 비용이 실제로 계속 발생
- 여러 suite가 동일 behavior fake를 공유
- helper extraction이 테스트 의미를 흐리지 않음

---

# 8. P0.2 이후 hardening / cleanup

다음은 타당한 지적이지만 현재 merge를 막을 수준은 아니다.

## Persistence

### A3 — `fsync` / `F_FULLFSYNC`

현재 same-directory `rename`은 process crash 관점의 atomic replace는 제공한다.

하지만 power loss까지 durability를 보장하려면 file sync가 필요하다.

이를 제대로 하려면:

- temporary file fd sync
- 가능하면 directory entry sync
- filesystem abstraction 확장
- 호출 순서 테스트

가 필요하다.

P0.2 prototype에 비해 범위가 커질 수 있으므로 후속 hardening으로 둔다.

### A6 — read path가 write transaction 수행

waitlist catch-up persistence와 연결된 구조다.

읽기와 reconcile의 의미를 분리하는 것은 향후 store architecture 정리 때 다룬다.

### A9–A11

- schema version header double parsing
- no-op transaction UUID generator progression
- unreachable guard

모두 cleanup 성격이다.

---

## Calendar

### C3–C5

- IUO defensive handling
- editor completion action handling
- `try!` / force unwrap documentation 또는 제거

실기기 검증과 함께 후속 처리 가능하다.

---

## SchedulingEngine

### D3–D5

- ranking badge 변별력
- zero participant request
- timezone/slot sorting generality

현재 Seoul-only product와 정상 app pipeline에서는 위험도가 낮다.

---

## UI/performance

### E3/E4

render 시 반복 계산 최적화는 profiling 후 다룬다.

성능 최적화 때문에 feature state caching을 과도하게 늘리지 않는다.

---

## Test infrastructure

### F4–F8

- common test double
- scroll helper
- Dynamic Type automation
- reusable advancing clock
- async assertion file/line forwarding

모두 좋은 quality improvement지만 P0.2 product semantics와 직접 연결되지 않는다.

---

# 9. 원 리뷰 문서 자체의 정합성 문제

원 리뷰는 **총 49건**이라고 적었으나 번호를 실제로 세면 다음과 같다.

| 구분 | 개수 |
|---|---:|
| A1–A11 | 11 |
| B1–B10 | 10 |
| C1–C5 | 5 |
| D1–D5 | 5 |
| E1–E13 | 13 |
| F1–F8 | 8 |
| **합계** | **52** |

초기 summary table에는 E1–E10만 있고, 뒤의 low-priority section에서 E11–E13이 추가되면서 합계가 갱신되지 않은 것으로 보인다.

따라서 원 리뷰는 **좋은 triage input**이지만 release authority 자체로 사용하지 않는다.

---

# 10. 수정 순서

권장 순서는 다음과 같다.

```text
A1 + F1
  ↓
B1
  ↓
C2
  ↓
D1
  ↓
A5
  ↓
E5 + E6
  ↓
F3
```

여유가 있으면:

```text
A2
→ A4
→ A8
→ E1 + E2
→ B8
```

제품 판단은 별도로:

```text
C1
B2
B9
```

---

# 11. Release gate 추가/수정 항목

## Recovery / persistence

- [ ] `.readFailure`에서 destructive reset이 노출되지 않는다.
- [ ] `.corrupt`에서는 명시적 확인 후 reset 가능하다.
- [ ] oversized snapshot이 crash하지 않고 typed recovery로 간다.
- [ ] file protection 적용 시 locked/protected-data scenario를 실기기에서 확인한다.
- [ ] orphan temporary cleanup을 도입한 경우 authoritative snapshot은 건드리지 않는다.

## Event / waitlist

- [ ] 종료된 Event에서 `respond`가 거부된다.
- [ ] 종료된 Event에서 `joinWaitlist`가 거부된다.
- [ ] 종료된 Event에서 organizer waitlist review가 거부된다.
- [ ] 종료된 Event에서 offer response가 거부된다.
- [ ] 실패 mutation은 기존 Event state를 보존한다.

## Calendar

- [ ] draft revision 변경 후 stale Calendar authorization result가 UI를 덮어쓰지 않는다.
- [ ] C1 정책 확정 시 all-day `.notSupported` fixture를 테스트한다.

## Recommendation

- [ ] required participant fact는 invalid public construction으로 거짓 생성되지 않는다.
- [ ] 기존 `.earlier/.later = 하루 중 시각 우선` 테스트는 유지한다.

## UI

- [ ] 앱을 자정 넘게 실행해도 Home의 "오늘"이 최신 날짜를 반영한다.
- [ ] 일정 삭제 confirmation이 durable deletion 의미를 정확히 전달한다.
- [ ] reschedule confirmation이 attendance/waitlist reset을 사용자에게 알린다.

## Documentation

- [ ] package/unit/UI test 실제 실행 수와 pass 수가 release gate 문서와 일치한다.
- [ ] 실행하지 않은 test는 pass로 기록하지 않는다.
- [ ] known limitation과 product decision을 implementation state와 맞춘다.

---

# 12. 최종 판단표

| 항목 | 판단 |
|---|---|
| A1 | **P0.2 merge 전 수정** |
| A2 | A1 이후 반영 권장 |
| A3 | P0.2 이후 durability hardening |
| A4 | 여유 시 |
| A5 | **P0.2 merge 전 수정** |
| A6 | 후속 architecture cleanup |
| A7 | 후속 UX/error taxonomy |
| A8 | 여유 시 |
| A9–A11 | 후속 cleanup |
| B1 | **P0.2 merge 전 수정** |
| B2 | 제품 결정 |
| B3 | 후속 UX 개선 |
| B4 | 후속 validation 정리 |
| B5 | 후속 command semantics 개선 |
| B6 | 후속 product semantics |
| B7 | **현재 logic 유지**, UI disclosure만 검토 |
| B8 | 여유 시 |
| B9 | 제품 결정 |
| B10 | low-priority naming cleanup |
| C1 | 제품 결정 |
| C2 | **P0.2 merge 전 수정** |
| C3–C5 | 후속 Calendar hardening |
| D1 | **P0.2 merge 전 수정** |
| D2 | **Won't fix — 현재 제품 계약 유지** |
| D3–D5 | 후속 |
| E1/E2 | 여유 시 optimization |
| E3/E4 | profiling 이후 |
| E5 | **P0.2 merge 전 수정** |
| E6 | **P0.2 merge 전 수정** |
| E7 | **원 리뷰 수정안 반영하지 않음** |
| E8–E13 | 후속 |
| F1 | **A1과 함께 merge 전 수정** |
| F2 | A1 UI fixture 보강 시 함께 검토 |
| F3 | **merge 전 실제 실행 후 갱신** |
| F4 | 지금 abstraction하지 않음 |
| F5–F8 | 후속 quality work |

---

# 13. P0.2 scope에 미치는 영향

이번 코드리뷰로 P0.2의 기본 구조를 변경하지 않는다.

유지:

```text
A deadline/range/evaluation
→ B Event update/reschedule/cancel
→ C waitlist/capacity
→ D persistence
→ E bootstrap/recovery
→ F Calendar/share
→ G release gate
→ H product UI/UX finalization
```

이번 수정은 새로운 subsystem을 추가하는 작업이 아니라, 이미 구현된 계약의 **경계 누수와 recovery correctness를 보강하는 작은 fix 묶음**으로 처리한다.

특히 다음 원칙을 유지한다.

- 미래 backend/network abstraction을 추가하지 않는다.
- persistence schema를 불필요하게 확장하지 않는다.
- 새 lifecycle type을 만들기보다 기존 command boundary를 강화한다.
- test helper 중복만으로 premature abstraction을 만들지 않는다.
- 이미 확정한 ranking / reschedule semantics는 리뷰 한 건 때문에 바꾸지 않는다.
- 제품 정책 변경(C1/B2/B9)은 bug fix와 분리한다.

---

# 14. 최종 요약

원 리뷰는 유용하며 실제로 잡아낸 중요한 문제도 있다.

특히:

- recovery affordance mismatch
- 종료 Event mutation
- stale Calendar async path
- recommendation fact contract
- oversized persistence load

는 P0.2 완료 전에 고칠 가치가 높다.

반면:

- `.earlier` ranking
- reschedule waitlist reset

은 현재 제품 계약에 정확히 부합하므로 변경하지 않는다.

또한:

- missing availability를 free로 해석
- test double을 즉시 공통 abstraction으로 추출

같은 제안은 현재 architecture 원칙과 맞지 않아 채택하지 않는다.

따라서 **P0.2 전체 재설계 없이 작은 correctness fix + release gate 재검증으로 마무리한다.**
