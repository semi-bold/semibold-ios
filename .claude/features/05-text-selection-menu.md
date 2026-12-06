# Feature: 05-text-selection-menu

## Source

- `tasks/NO-011.md` §2.1 (`UIEditMenuInteraction` 통일, 메뉴 순서, 크로스 블록 확장, 파생 효과: Copy/Cut/Paste/Select/Select All 직접 구현), §4 (선택 UI 커스텀 디자인)
- `tasks/NO-010.md` §2.1 (복사/잘라내기/전체 선택), `semiboldTests/CrossBlockSelection/README.md` A1, 공통 불변조건 9
- 의존: `03-selection-scoped-formatting`, NO-010 클립보드 로직 (`copySelectionToClipboard`, `cutSelectionToClipboard`, `pasteFromClipboard`, `pasteExternalText`, `selectAllBlocks`)
- Wireframes: Figma `iOS_Editor_TextSelectionMenu`, `iOS_Editor_TextSelectionMenu_EmptyCaret`, `TextSelectionMenu_States`, `Planning_Select_4_TextSelectionMenuFlow`, `Planning_Select_1~3` — 착수 시 Figma MCP로 확인 (브리프 작성 시 Figma 미연결)

## Scope

- In scope:
  - 단일 블록 선택과 크로스 블록 선택 모두에 같은 하나의 메뉴 컴포넌트(`UIEditMenuInteraction`)를 띄운다
  - 메뉴 노출 조건은 "선택 범위가 비어있지 않은가" 하나뿐 (불변조건 9)
  - 1페이지: 복사 / 잘라내기 / 붙여넣기 (+ 더보기), 2페이지: 전체 선택 / Bold / Italic — `UIAction` 순서를 Figma와 일치
  - 각 항목을 직접 구현: 복사·잘라내기·붙여넣기는 NO-010 클립보드 로직, 전체 선택은 `selectAllBlocks`, Bold/Italic은 03
  - 빈 커서 상태 메뉴(`iOS_Editor_TextSelectionMenu_EmptyCaret`) — 항목 구성은 Figma 기준
  - iOS 기본 텍스트 선택 메뉴가 우리 메뉴와 함께 뜨지 않도록 막는다
- Out of scope / deferred:
  - 메뉴에서 Link 적용 (Figma 2페이지 구성에 없음 — Link는 Cmd+K로만)
  - 읽기 전용(뷰 모드) 선택 메뉴 (§4에서 스코프 제외)

## Screens & Flows

| Wireframe/Spec | SwiftUI target | Notes |
|---|---|---|
| `iOS_Editor_TextSelectionMenu` | 선택 메뉴 컴포넌트 (`UIEditMenuInteraction`) | 단일/크로스 블록 공용 |
| `iOS_Editor_TextSelectionMenu_EmptyCaret` | 같은 컴포넌트, 빈 커서 구성 | |
| `Planning_Select_4_TextSelectionMenuFlow` | `DetailScreen` | 메뉴 노출 시점·항목 동작 |
| `Planning_Select_2/3` | NO-010 선택 overlay 연동 | 드래그 선택 종료 시 메뉴 |

## Decisions & Deviations

- `UITextView.editMenu(for:suggestedActions:)` 상속 방식은 쓰지 않는다 — 크로스 블록 선택에 쓸 수 없어 단일 블록에서도 폐기 (§2.1, 2026-10-01).
- "더보기" 페이징은 `UIEditMenuInteraction`의 기본 동작을 그대로 쓰고 직접 구현하지 않는다.
- 붙여넣기는 클립보드에 앱 자체 포맷이 있으면 `pasteFromClipboard`, 없으면 `pasteExternalText`로 처리한다 (NO-010 §3.1).

## Acceptance Criteria

- [ ] AC1: 길게 눌러 드래그해 선택(단일·크로스 블록)을 마치면 같은 선택 메뉴가 뜬다
- [ ] AC2: 메뉴 1페이지는 복사/잘라내기/붙여넣기, 2페이지는 전체 선택/Bold/Italic 순서다
- [ ] AC3: 복사/잘라내기가 NO-010 로직으로 동작한다 — 크로스 블록 선택도 리스트 구조를 유지해 복사되고, 잘라내기 후 선택 범위가 삭제된다
- [ ] AC4: 붙여넣기가 앱 자체 포맷/외부 텍스트를 구분해 NO-010 로직으로 동작한다
- [ ] AC5: 전체 선택이 문서 전체를 선택 범위로 만들고, 그 상태에서 다시 메뉴가 뜬다
- [ ] AC6: Bold/Italic이 단일·크로스 블록 선택 모두에 03 규칙대로 적용된다
- [ ] AC7: 빈 커서 상태의 메뉴가 Figma 구성대로 뜬다
- [ ] AC8: iOS 기본 텍스트 선택 메뉴가 함께 뜨지 않는다
- [ ] AC9: 선택이 비어 있으면 선택 메뉴가 뜨지 않는다

## Open Questions / Follow-ups

- **단일 블록 선택의 출처를 어떻게 통일할지** — `tasks/NO-011.md` §4는 단일 블록 선택을 iOS 기본 `selectedRange` 콜백에서 읽는다고 하지만, NO-010(2026-10-01, README A2)은 블록 안 드래그 선택도 커스텀 선택 로직으로 통일했다. 두 결정을 맞추려면 (a) 메뉴는 항상 NO-010 트래커의 선택을 기준으로 하고, iOS 기본 선택(두 번/세 번 탭, 하드웨어 키보드 Shift+화살표)은 막거나 트래커로 옮기거나, (b) 트래커 선택과 iOS 기본 선택을 모두 메뉴 입력으로 받는 방식 중 결정 필요. 2026-12-06 확인: 탭 횟수로 선택되는 iOS 기본 동작은 의도에 어긋남.
- **빈 커서 메뉴를 언제 띄우는지** — A1(길게 누르기 → 빈 커서)과 "선택"(Select) 항목으로 단어 선택하는 흐름의 트리거를 Figma `Planning_Select_4`에서 확인 필요.
