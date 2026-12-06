# Feature: 03-selection-scoped-formatting

## Source

- `tasks/NO-011.md` §2.1 (선택 구간 서식, 크로스 블록 확장, 혼재 상태 토글 규칙, Link 제외), §4 (`selectedRange` 콜백 방식, 크로스 블록 서식 적용)
- `tasks/NO-010.md` §3.1 (전체 선택 블록/경계 블록 구분) — `CrossBlockSelectionRange.selectedRange(blockId:textLength:order:)` 재사용
- 의존: `01-inline-markdown-parser`
- 출발점 코드: `semibold/ViewModels/Detail/DetailViewModel+KeyboardShortcuts.swift` (현재 블록 전체에 적용)

## Scope

- In scope:
  - `ParagraphTextField`가 현재 선택 범위를 콜백 방식으로 노출 — `textViewDidChangeSelection` 시점에 SwiftUI를 다시 그리지 않고, 필요한 순간에 `UITextView`에서 최신 `selectedRange`를 직접 읽는다(스냅샷 캐싱 금지)
  - 서식 토글을 `(blockId, range)` 단위로 변경: Bold / Italic / 인라인 코드 / Link
  - 혼재 상태 토글 규칙: 선택 범위에 서식이 안 된 부분이 하나라도 있으면 전체 적용, 전부 적용돼 있으면 전체 해제
  - 크로스 블록 선택(NO-010 트래커)에 Bold/Italic/인라인 코드 적용 — 블록마다 `CrossBlockSelectionRange.selectedRange`로 얻은 범위를 넘겨 단일 블록 토글을 반복 호출
  - Cmd+B / Cmd+I / Cmd+K가 블록 전체가 아니라 현재 선택 구간에 적용되도록 변경 (§13.2 원래 의도로 복귀)
- Out of scope / deferred:
  - 크로스 블록 선택에 Link 적용 (§2.2 제외)
  - Cmd+K URL 입력 UI 변경 (§2.2 제외)
  - 버튼 UI(04, 05)
  - 현재 선택이 이미 Bold인지 실시간 표시(active state) — §4에서 스코프 밖으로 명시

## Screens & Flows

| Wireframe/Spec | SwiftUI target | Notes |
|---|---|---|
| (로직) | `DetailViewModel` 서식 토글, `ParagraphTextField.Coordinator` | 04/05가 이 API를 호출 |

## Decisions & Deviations

- 서식 적용 후 선택 범위는 델리미터가 추가/제거된 만큼 보정해, 같은 텍스트가 계속 선택된 상태로 남게 한다 — 연속 토글(Bold 후 Italic)이 자연스럽게 이어지도록.
- 크로스 블록 서식 적용은 블록별 저장을 한 번에 처리해 일부 블록만 반영되는 상태가 남지 않게 한다.
- 인라인 코드 토글은 툴바 Code 버튼(04)을 위해 함께 만든다 — §2.1 툴바 항목에 포함.

## Acceptance Criteria

- [ ] AC1: 블록 안 일부 구간을 선택하고 Bold/Italic/인라인 코드를 토글하면 그 구간만 `**`/`*`/`` ` ``로 감싸지거나 해제된다
- [ ] AC2: 혼재 상태 규칙 — 일부만 Bold인 구간을 토글하면 전체가 Bold가 되고, 전체가 Bold인 구간을 토글하면 전체 해제된다 (Italic·코드도 동일)
- [ ] AC3: Link 토글은 단일 블록 선택 구간을 `[text]()`로 감싸거나 해제한다
- [ ] AC4: 크로스 블록 선택에서 Bold/Italic/코드를 토글하면 중간 블록은 텍스트 전체, 경계 블록은 선택된 부분만 감싸진다. Link는 크로스 블록 선택에서 동작하지 않는다
- [ ] AC5: 토글 후 선택 범위가 같은 텍스트를 계속 가리키도록 보정된다
- [ ] AC6: Cmd+B/Cmd+I/Cmd+K가 현재 선택 구간에 적용된다
- [ ] AC7: 선택 범위 조회는 선택이 바뀔 때마다 화면을 다시 그리지 않는다
- [ ] AC8: 단위 테스트로 AC1~AC5를 검증한다

## Open Questions / Follow-ups

- **선택 없이 커서만 있을 때(빈 선택) Cmd+B 등을 누르면?** 스펙에 정의 없음. 후보: (a) 아무 동작 안 함, (b) 커서 위치에 빈 델리미터(`****`)를 넣고 커서를 가운데로, (c) 커서가 있는 단어 전체에 적용, (d) 현재처럼 블록 전체에 적용. 구현 전에 결정 필요.
