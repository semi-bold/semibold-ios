import Foundation

enum TextSelectionMenuItem: Equatable {
    case copy, cut, paste, select, selectAll, bold, italic
}

enum TextSelectionMenuConfiguration: Equatable {
    case selection
    case emptyCaret

    /// Figma `TextSelectionMenu_States` order; the system splits pages itself.
    var items: [TextSelectionMenuItem] {
        switch self {
        case .selection: [.copy, .cut, .paste, .selectAll, .bold, .italic]
        case .emptyCaret: [.paste, .select, .selectAll]
        }
    }
}

/// The non-empty selection the menu acts on, from either the drag selection
/// or a native in-block selection, so item logic never branches on the source.
struct TextSelectionMenuSelection: Equatable {
    let range: CrossBlockSelectionRange
    /// Set when the range came from a focused block's own `selectedRange`.
    let nativeBlockId: String?

    static func resolve(
        trackerRange: CrossBlockSelectionRange?,
        order: BlockOrder,
        nativeSelection: (String) -> NSRange?
    ) -> TextSelectionMenuSelection? {
        if let trackerRange, !trackerRange.isCollapsed {
            return TextSelectionMenuSelection(range: trackerRange, nativeBlockId: nil)
        }
        for blockId in order.blockIds {
            guard let native = nativeSelection(blockId), native.length > 0 else { continue }
            return TextSelectionMenuSelection(range: range(blockId: blockId, native: native), nativeBlockId: blockId)
        }
        return nil
    }

    static func range(blockId: String, native: NSRange) -> CrossBlockSelectionRange {
        CrossBlockSelectionRange(
            start: DocumentTextLocation(blockId: blockId, offset: native.location),
            end: DocumentTextLocation(blockId: blockId, offset: native.location + native.length)
        )
    }
}

extension Notification.Name {
    /// Posted with the block's `UITextView` as `object` whenever its selection changes.
    static let blockTextSelectionDidChange = Notification.Name("blockTextSelectionDidChange")
}
