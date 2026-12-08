import Foundation

/// Cmd+B / Cmd+I / Cmd+K (`tasks/NO-011.md` §2.1/§2.2), applied to the
/// current selection: a cross-block selection formats across blocks
/// (Cmd+K does nothing there), otherwise the focused block's selected range
/// (or caret) is toggled. Cmd+Option+1/2/3 heading shortcuts are
/// deliberately not implemented — typing `# ` already does that.
extension DetailViewModel {
    enum FormatShortcut: Equatable {
        case bold, italic, inlineCode, link

        /// The shortcut equivalent of a keyboard-toolbar format button.
        init(_ kind: InlineFormatKind) {
            switch kind {
            case .bold: self = .bold
            case .italic: self = .italic
            case .inlineCode: self = .inlineCode
            }
        }
    }

    /// Routes a format shortcut. `selectedRange` is queried on demand for the
    /// focused block, so no selection state is tracked.
    func applyFormatShortcut(
        _ shortcut: FormatShortcut,
        focusedBlockId: String?,
        tracker: CrossBlockSelectionTracker,
        selectedRange: (String) -> NSRange?
    ) {
        if focusedBlockId != nil {
            tracker.cancel()
        } else if let range = tracker.range(order: BlockOrder(blockIds: items.map(\.id))) {
            switch shortcut {
            case .bold: applyInlineFormat(.bold, across: range, tracker: tracker)
            case .italic: applyInlineFormat(.italic, across: range, tracker: tracker)
            case .inlineCode: applyInlineFormat(.inlineCode, across: range, tracker: tracker)
            case .link: break
            }
            return
        }
        guard let blockId = focusedBlockId, let range = selectedRange(blockId) else { return }
        switch shortcut {
        case .bold: toggleInlineFormat(.bold, onBlock: blockId, range: range)
        case .italic: toggleInlineFormat(.italic, onBlock: blockId, range: range)
        case .inlineCode: toggleInlineFormat(.inlineCode, onBlock: blockId, range: range)
        case .link: toggleLink(onBlock: blockId, range: range)
        }
    }

    /// Toggles `kind` on just `range` (UTF-16, as `UITextView.selectedRange`
    /// reports it) and saves immediately. Returns the selection that keeps
    /// the same text selected, or `nil` if the block doesn't exist.
    @discardableResult
    func toggleInlineFormat(_ kind: InlineFormatKind, onBlock blockId: String, range: NSRange) -> NSRange? {
        guard items.contains(where: { $0.id == blockId }) else { return nil }
        let text = textContent(forItemId: blockId).plainText
        let result = InlineFormatToggle.toggle(kind, in: text, range: range)
        if result.text != text { applyPlainTextEdit(result.text, toBlock: blockId) }
        requestInlineSelection(blockId: blockId, range: result.selection)
        return result.selection
    }

    /// Toggles a `[text]()` link on just `range` and saves immediately.
    /// Returns the selection to restore, or `nil` if the block doesn't exist.
    @discardableResult
    func toggleLink(onBlock blockId: String, range: NSRange) -> NSRange? {
        guard items.contains(where: { $0.id == blockId }) else { return nil }
        let text = textContent(forItemId: blockId).plainText
        let result = InlineFormatToggle.toggleLink(in: text, range: range)
        if result.text != text { applyPlainTextEdit(result.text, toBlock: blockId) }
        requestInlineSelection(blockId: blockId, range: result.selection)
        return result.selection
    }

    /// Applies a plain-text edit (`updateBlockText`'s non-debounced
    /// conversions follow this same shape) to `blockId` and persists it
    /// immediately — keyboard-shortcut formatting is a deliberate
    /// structural edit, not a keystroke to debounce.
    private func applyPlainTextEdit(_ text: String, toBlock blockId: String) {
        guard items.contains(where: { $0.id == blockId }) else { return }
        let currentKind = textContent(forItemId: blockId).textKind

        switch currentKind {
        case TextItemKind.heading:
            let level = textContent(forItemId: blockId).headingLevel
            textContents[blockId] = TextContent(itemId: blockId, textKind: currentKind, plainText: text, headingLevel: level)
        case TextItemKind.checklist:
            let checked = textContent(forItemId: blockId).isChecked ?? false
            textContents[blockId] = TextContent(itemId: blockId, textKind: currentKind, plainText: text, isChecked: checked)
        default:
            textContents[blockId] = TextContent(itemId: blockId, textKind: currentKind, plainText: text)
        }

        cancelPendingSave(blockId)
        persistBlock(blockId)
    }
}
