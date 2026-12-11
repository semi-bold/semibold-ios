import CoreData
import Foundation

extension DetailViewModel {
    struct CrossBlockFormatResult: Equatable {
        /// Same text still selected after delimiters were added or removed.
        let selection: CrossBlockSelectionRange
        let changedBlockIds: [String]
    }

    /// Returns `nil` when nothing was applicable or the save failed (`errorMessage` is set then);
    /// a result with empty `changedBlockIds` means the toggle was a valid no-op.
    /// Link is intentionally absent: it only works inside a single block.
    /// Middle blocks get their whole text, boundary blocks only the selected part.
    /// Code, divider and unknown blocks and blank ranges are skipped.
    /// Unwraps only if every participating range is fully formatted, otherwise wraps all.
    /// Nothing is applied in memory unless the single save succeeds.
    @discardableResult
    func toggleInlineFormat(_ kind: InlineFormatKind, across range: CrossBlockSelectionRange) -> CrossBlockFormatResult? {
        let order = BlockOrder(blockIds: items.map(\.id))
        var targets: [(id: String, text: String, range: NSRange)] = []
        for item in items {
            guard let content = textContents[item.id], Self.supportsInlineFormat(content.textKind),
                  let selected = range.selectedRange(blockId: item.id, textLength: content.plainText.utf16.count, order: order),
                  !Self.isBlank(content.plainText, selected) else { continue }
            targets.append((item.id, content.plainText, selected))
        }
        guard !targets.isEmpty else { return nil }

        let mode: InlineFormatMode = targets.allSatisfy {
            InlineFormatToggle.isFullyFormatted(kind, in: $0.text, range: $0.range)
        } ? .unwrap : .wrap

        var newTexts: [String: String] = [:]
        var selections: [String: NSRange] = [:]
        for target in targets {
            let result = InlineFormatToggle.apply(kind, in: target.text, range: target.range, mode: mode)
            selections[target.id] = result.selection
            if result.text != target.text { newTexts[target.id] = result.text }
        }

        let newSelection = CrossBlockSelectionRange(
            start: DocumentTextLocation(
                blockId: range.start.blockId,
                offset: selections[range.start.blockId].map(\.location) ?? range.start.offset
            ),
            end: DocumentTextLocation(
                blockId: range.end.blockId,
                offset: selections[range.end.blockId].map(NSMaxRange) ?? range.end.offset
            )
        )
        let changedIds = items.map(\.id).filter { newTexts[$0] != nil }
        guard !changedIds.isEmpty else { return CrossBlockFormatResult(selection: range, changedBlockIds: []) }
        guard persistInlineFormat(newTexts, orderedIds: changedIds) else { return nil }
        return CrossBlockFormatResult(selection: newSelection, changedBlockIds: changedIds)
    }

    /// Entry point for cross-block Cmd+B/I and toolbar: toggles and keeps the highlight on the same text.
    @discardableResult
    func applyInlineFormat(
        _ kind: InlineFormatKind,
        across range: CrossBlockSelectionRange,
        tracker: CrossBlockSelectionTracker
    ) -> CrossBlockFormatResult? {
        let result = toggleInlineFormat(kind, across: range)
        if let result { tracker.replaceRange(with: result.selection, order: BlockOrder(blockIds: items.map(\.id))) }
        return result
    }

    private static func supportsInlineFormat(_ textKind: String) -> Bool {
        switch textKind {
        case TextItemKind.codeBlock, TextItemKind.divider, TextItemKind.unknown: false
        default: true
        }
    }

    private static func isBlank(_ text: String, _ range: NSRange) -> Bool {
        let units = Array(text.utf16)
        guard range.length > 0, NSMaxRange(range) <= units.count else { return true }
        return units[range.location..<NSMaxRange(range)].allSatisfy(InlineMarkdownParser.isWhitespace)
    }
}
