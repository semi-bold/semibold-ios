import Foundation
import Testing

@testable import semibold

struct EmptyCaretMenuTests {
    private typealias Caret = EmptyCaretMenuTrigger.Caret

    @Test("a long-press without a drag shows the menu; a drag or an existing range does not")
    func longPressDecision() {
        #expect(EmptyCaretMenuTrigger.shouldPresentAfterLongPress(didDrag: false, hasRangeSelection: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterLongPress(didDrag: true, hasRangeSelection: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterLongPress(didDrag: false, hasRangeSelection: true))
    }

    @Test("a tap shows the menu only when the caret did not move")
    func tapDecision() {
        let caret = Caret(blockId: "a", offset: 3)
        #expect(EmptyCaretMenuTrigger.shouldPresentAfterTap(before: caret, after: caret, menuWasVisible: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterTap(before: caret, after: Caret(blockId: "a", offset: 4), menuWasVisible: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterTap(before: caret, after: Caret(blockId: "b", offset: 3), menuWasVisible: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterTap(before: nil, after: caret, menuWasVisible: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterTap(before: caret, after: nil, menuWasVisible: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterTap(before: caret, after: caret, menuWasVisible: true))
    }

    @Test("word at the caret: inside, at either edge, and nothing in whitespace or empty text")
    func wordAtCaret() {
        let text = "Hello  world"
        #expect(TextWordRange.word(at: 2, in: text) == NSRange(location: 0, length: 5))
        #expect(TextWordRange.word(at: 5, in: text) == NSRange(location: 0, length: 5))
        #expect(TextWordRange.word(at: 7, in: text) == NSRange(location: 7, length: 5))
        #expect(TextWordRange.word(at: 12, in: text) == NSRange(location: 7, length: 5))
        #expect(TextWordRange.word(at: 6, in: text) == nil)
        #expect(TextWordRange.word(at: 0, in: "") == nil)
        #expect(TextWordRange.word(at: 99, in: text) == nil)
    }
}
