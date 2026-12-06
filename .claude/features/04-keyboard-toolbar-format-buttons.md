# Feature: 04-keyboard-toolbar-format-buttons

## Source

- `tasks/NO-011.md` §2.1 (온스크린 키보드 툴바에 Bold/Italic/Code 버튼 추가), §4 (Figma `Planning_Select_4_TextSelectionMenuFlow` — 키보드 툴바 연동)
- `tasks/NO-009.md` §13.2 · 기존 툴바 `AccessoryToolbarCoordinator` (`ParagraphTextField.swift`)
- 의존: `03-selection-scoped-formatting`
- Wireframes: Figma `KeyboardToolbar_States`, `Planning_Select_4_TextSelectionMenuFlow` — 착수 시 Figma MCP로 버튼 배치·아이콘 확인 (브리프 작성 시 Figma 미연결)

## Scope

- In scope:
  - 키보드 위 툴바에 Bold / Italic / 인라인 코드 버튼 추가
  - 버튼을 누르면 현재 포커스된 블록의 선택 구간에 03의 토글을 적용
  - 기존 버튼(내어쓰기/들여쓰기/키보드 내리기) 동작·배치 유지
- Out of scope / deferred:
  - 현재 선택의 서식 상태를 버튼에 실시간 표시(active state) — §4 스코프 밖
  - 텍스트 선택 메뉴(05)

## Screens & Flows

| Wireframe/Spec | SwiftUI target | Notes |
|---|---|---|
| `KeyboardToolbar_States` | `AccessoryToolbarCoordinator` | UIKit 툴바(`inputAccessoryView`) |
| `Planning_Select_4_TextSelectionMenuFlow` (툴바 연동) | `DetailScreen.configureAccessoryToolbar` | |

## Decisions & Deviations

- 새 버튼도 기존 버튼과 같은 44×44pt 터치 영역을 쓴다 (PR #57에서 정한 기준).
- 툴바는 편집 중(키보드가 떠 있을 때)에만 보이므로, 크로스 블록 선택 중에는 이 버튼을 쓸 수 없다 — 크로스 블록 서식은 05의 선택 메뉴로만 적용 (NO-010 불변조건 2: 편집 모드와 선택 모드는 동시에 성립하지 않음).
- 아이콘은 Figma 에셋이 있으면 그것을, 없으면 SF Symbols(`bold`, `italic`, `chevron.left.forwardslash.chevron.right`)를 쓴다.

## Acceptance Criteria

- [ ] AC1: 툴바에 Bold/Italic/코드 버튼이 Figma 배치대로 표시된다
- [ ] AC2: 블록 안 구간을 선택한 상태에서 각 버튼을 누르면 그 구간에 해당 서식이 토글된다
- [ ] AC3: 기존 내어쓰기/들여쓰기/키보드 내리기 버튼의 동작과 활성/비활성 상태가 그대로 유지된다
- [ ] AC4: 새 버튼의 터치 영역이 44×44pt다

## Open Questions / Follow-ups

- 선택 없이 커서만 있을 때 버튼 동작 — `03-selection-scoped-formatting`의 Open Question 결정을 그대로 따른다.
