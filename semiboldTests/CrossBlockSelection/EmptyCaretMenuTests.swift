import Foundation
import Testing

@testable import semibold

struct EmptyCaretMenuTests {
    private typealias Caret = EmptyCaretMenuTrigger.Caret

    @Test("a long-press shows the menu only when no range is selected")
    func longPressDecision() {
        #expect(EmptyCaretMenuTrigger.shouldPresentAfterLongPress(hasRangeSelection: false))
        #expect(!EmptyCaretMenuTrigger.shouldPresentAfterLongPress(hasRangeSelection: true))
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

    @Test("Korean words split on the space")
    func koreanWords() {
        let text = "안녕 세계"
        #expect(TextWordRange.word(at: 1, in: text) == NSRange(location: 0, length: 2))
        #expect(TextWordRange.word(at: 2, in: text) == NSRange(location: 0, length: 2))
        #expect(TextWordRange.word(at: 3, in: text) == NSRange(location: 3, length: 2))
        #expect(TextWordRange.word(at: 5, in: text) == NSRange(location: 3, length: 2))
    }

    @Test("an emoji before the caret is not a word")
    func emojiBeforeCaret() {
        let text = "hi 😀 yo"
        #expect(TextWordRange.word(at: 5, in: text) == nil)
        #expect(TextWordRange.word(at: 2, in: text) == NSRange(location: 0, length: 2))
    }

    @Test("punctuation ends a word")
    func punctuationBoundary() {
        let text = "hello, world"
        #expect(TextWordRange.word(at: 5, in: text) == NSRange(location: 0, length: 5))
        #expect(TextWordRange.word(at: 6, in: text) == nil)
        #expect(TextWordRange.word(at: 7, in: text) == NSRange(location: 7, length: 5))
    }

    @Test("an apostrophe stays inside the word")
    func apostrophe() {
        let text = "don't stop"
        #expect(TextWordRange.word(at: 3, in: text) == NSRange(location: 0, length: 5))
        #expect(TextWordRange.word(at: 5, in: text) == NSRange(location: 0, length: 5))
    }
}
