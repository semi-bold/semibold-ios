import Foundation

enum EmptyCaretMenuTrigger {
    struct Caret: Equatable {
        let blockId: String
        let offset: Int
    }

    /// A long-press that never turned into a drag selection.
    static func shouldPresentAfterLongPress(didDrag: Bool, hasRangeSelection: Bool) -> Bool {
        !didDrag && !hasRangeSelection
    }

    /// A tap that landed where the caret already was.
    static func shouldPresentAfterTap(before: Caret?, after: Caret?, menuWasVisible: Bool) -> Bool {
        guard !menuWasVisible, let before else { return false }
        return before == after
    }
}

enum TextWordRange {
    /// The word containing the caret, else the one it touches (preferring the one ending at the caret); nil in whitespace.
    static func word(at caret: Int, in text: String) -> NSRange? {
        let nsText = text as NSString
        guard caret >= 0, caret <= nsText.length else { return nil }
        var containing: NSRange?
        var ending: NSRange?
        var starting: NSRange?
        nsText.enumerateSubstrings(in: NSRange(location: 0, length: nsText.length), options: .byWords) { _, range, _, _ in
            if range.location < caret, caret < NSMaxRange(range) { containing = range }
            else if NSMaxRange(range) == caret { ending = range }
            else if range.location == caret { starting = range }
        }
        return containing ?? ending ?? starting
    }
}
