# Feature: 02-attributed-text-rendering

## Source

- `tasks/NO-011.md` §2.1 (`.attributedText` 전환), §3.1 (구문 강조 렌더링), §4 (`.attributedText` 전환 · 네이티브 Copy/Cut 확인)
- 의존: `01-inline-markdown-parser`
- Wireframes: Figma `iOS_Editor_TextSelectionMenu` 등 에디터 화면의 서식 표시 — 착수 시 Figma MCP로 델리미터 표시 스타일 확인 (브리프 작성 시 Figma 미연결)

## Scope

- In scope:
  - `ParagraphTextField`가 `.text` 대신 `.attributedText`로 그린다
  - 01 파서 결과로 감싸인 내용 구간에 실제 서식(Bold 폰트 트레잇, Italic 트레잇, Bold+Italic, 인라인 코드는 고정폭 폰트, 링크는 링크 스타일)을 입히고, 델리미터 자체는 흐리게 표시한다
  - 타이핑할 때마다 해당 블록을 다시 파싱해 스타일을 갱신하되, 커서 위치와 IME(한글 조합 중 입력)가 깨지지 않는다
  - 네이티브 Copy/Cut이 클립보드에 RTF 등 서식 표현을 싣지 않고 델리미터가 포함된 순수 텍스트만 싣도록 보장
- Out of scope / deferred:
  - 서식 토글(03), 툴바(04), 선택 메뉴(05)
  - 델리미터를 화면에서 숨기는 WYSIWYG 방식 (§3.1에서 기각)

## Screens & Flows

| Wireframe/Spec | SwiftUI target | Notes |
|---|---|---|
| 에디터 블록 텍스트 | `ParagraphTextField` | `BlockRowChrome`을 거쳐 모든 텍스트 블록에 적용 |

## Decisions & Deviations

- 델리미터는 지우지 않고 스타일만 다르게 — 커서/선택 좌표가 `plainText`와 항상 1:1 (§3.1). 별도 좌표 변환 로직을 만들지 않는다.
- 델리미터 색은 `AppTheme` 토큰을 쓴다 (하드코딩 금지, CLAUDE.md §3). 정확한 값은 Open Question.
- 블록 종류별 기본 폰트(제목 크기, 코드 블록 고정폭 등)는 기존 `textStyle`/`isMonospaced`를 기준으로 하고, 서식 트레잇은 그 위에 덧입힌다.

## Acceptance Criteria

- [ ] AC1: `**a**`, `*a*`, `***a***`, `` `a` ``, `[a](u)` 내용 구간이 각각 Bold/Italic/Bold+Italic/고정폭/링크 스타일로 보이고, 델리미터는 흐린 색으로 보인다
- [ ] AC2: 서식 구간 앞·중간·뒤에서 타이핑하거나 지워도 커서가 입력 위치에 그대로 있고, 스타일이 즉시 다시 계산된다
- [ ] AC3: 한글 조합 입력(markedText) 중에 스타일 재적용이 조합을 끊지 않는다
- [ ] AC4: 제목/체크리스트/리스트/코드 블록 등 기존 블록 종류의 기본 글꼴·색상이 그대로 유지된다
- [ ] AC5: 블록 안에서 네이티브 Copy/Cut 시 클립보드에는 델리미터가 포함된 순수 텍스트만 실린다(RTF 등 서식 표현 없음)
- [ ] AC6: 긴 블록(수백 자)에서 타이핑할 때 체감 지연이 없음을 실측하고 결과를 기록한다

## Open Questions / Follow-ups

- 델리미터 표시 스타일(색상 토큰·투명도)을 Figma에서 확정해야 함 — §3.1 "정확한 스타일은 착수 시 확정". Figma에 정의가 없으면 `AppTheme.Colors.Content.tertiary` 사용을 제안.
