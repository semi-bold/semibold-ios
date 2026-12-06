# Feature: 01-inline-markdown-parser

## Source

- `tasks/NO-011.md` §3.2 (지원 문법), §4 "인라인 마크다운 파서 신규 구현 필요"
- 참고 코드: `semibold/Data/TextMarkdownReconstruction.swift` (같은 델리미터 패턴의 반대 방향 로직)
- Wireframes: 해당 없음 (화면 없는 순수 로직)

## Scope

- In scope:
  - 블록 하나 분량의 `plainText`를 스캔해 서식 구간을 찾아내는 순수 파서
  - 대상 문법: Bold `**text**`, Italic `*text*`, Bold+Italic `***text***`, 인라인 코드 `` `text` ``, 링크 `[text](url)`
  - 결과는 구간마다 "델리미터 범위"와 "내용 범위"를 UTF-16 오프셋(`NSRange`)으로 구분해 반환 — 02(렌더링)와 03(서식 토글)이 함께 사용
- Out of scope / deferred:
  - 화면 렌더링(02), 서식 토글(03)
  - 취소선/밑줄 등 §3.2 표 밖의 문법
  - CommonMark 전체 구현(중첩 강조 규칙의 모든 경우, 이스케이프 `\*` 등) — 델리미터 패턴 매칭 수준

## Screens & Flows

| Wireframe/Spec | SwiftUI target | Notes |
|---|---|---|
| (없음) | `semibold/Models/` 아래 파서 타입 | UI 의존성 없는 순수 Swift |

## Decisions & Deviations

- 오프셋은 UTF-16 기준 — `UITextView.selectedRange`/`NSAttributedString`과 바로 맞물리게 하기 위함 (§3.1: 델리미터를 지우지 않으므로 화면 좌표 = `plainText` 좌표).
- 인라인 코드 안의 `*`/`[`는 서식으로 해석하지 않는다 — 코드 구간이 우선.
- 짝이 맞지 않는 델리미터(예: `**text`)는 서식으로 보지 않고 일반 텍스트로 둔다.
- `TextMarkdownReconstruction`의 델리미터 정의(`TextMarkKind`)와 문자열을 중복 정의하지 않도록 공유할 수 있으면 공유한다.

## Acceptance Criteria

- [ ] AC1: Bold/Italic/Bold+Italic/인라인 코드/링크 각각을 파싱해, 구간별 델리미터 범위와 내용 범위를 UTF-16 `NSRange`로 반환한다
- [ ] AC2: 한 블록 안에 여러 구간이 섞여 있어도(예: `a **b** *c* \`d\` [e](f)`) 모두 올바른 순서와 범위로 찾는다
- [ ] AC3: 인라인 코드 안의 `*`, `[`, `]`는 서식으로 해석하지 않는다
- [ ] AC4: 짝이 맞지 않거나 내용이 빈 델리미터(`**`, `****`, `**text`)는 서식으로 해석하지 않는다
- [ ] AC5: 한글·이모지 등 UTF-16 서로게이트 문자가 포함된 텍스트에서도 오프셋이 정확하다
- [ ] AC6: 단위 테스트로 위 경우들을 검증한다

## Open Questions / Follow-ups

- 없음
