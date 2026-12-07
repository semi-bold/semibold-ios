import Foundation
import Testing

@testable import semibold

struct InlineFormatToggleTests {
    private func toggle(_ kind: InlineFormatKind, _ text: String, _ location: Int, _ length: Int) -> InlineFormatResult {
        InlineFormatToggle.toggle(kind, in: text, range: NSRange(location: location, length: length))
    }

    @Test(arguments: [
        (InlineFormatKind.bold, "hello **big** world", "**"),
        (InlineFormatKind.italic, "hello *big* world", "*"),
        (InlineFormatKind.inlineCode, "hello `big` world", "`"),
    ])
    func wrapsOnlySelectedRangeThenUnwraps(kind: InlineFormatKind, expected: String, delimiter: String) {
        let wrapped = toggle(kind, "hello big world", 6, 3)
        #expect(wrapped.text == expected)
        #expect(wrapped.selection == NSRange(location: 6 + delimiter.count, length: 3))

        let unwrapped = toggle(kind, wrapped.text, wrapped.selection.location, wrapped.selection.length)
        #expect(unwrapped.text == "hello big world")
        #expect(unwrapped.selection == NSRange(location: 6, length: 3))
    }

    @Test func unwrapsWhenSelectionIncludesDelimiters() {
        let result = toggle(.bold, "a **b** c", 2, 5)
        #expect(result.text == "a b c")
        #expect(result.selection == NSRange(location: 2, length: 1))
    }

    @Test func italicOnBoldWrapsAsBoldItalicAndBoldUnwrapsLeavingItalic() {
        let wrapped = toggle(.italic, "**b**", 2, 1)
        #expect(wrapped.text == "***b***")
        let unwrapped = toggle(.bold, wrapped.text, wrapped.selection.location, wrapped.selection.length)
        #expect(unwrapped.text == "*b*")
        #expect(unwrapped.selection == NSRange(location: 1, length: 1))
    }

    @Test(arguments: [
        (InlineFormatKind.bold, "ab****cd", 4),
        (InlineFormatKind.italic, "ab**cd", 3),
        (InlineFormatKind.inlineCode, "ab``cd", 3),
    ])
    func emptySelectionInsertsDelimitersWithCaretInside(kind: InlineFormatKind, expected: String, caret: Int) {
        let result = toggle(kind, "abcd", 2, 0)
        #expect(result.text == expected)
        #expect(result.selection == NSRange(location: caret, length: 0))
    }

    @Test func trimsWhitespaceOffWrappedRange() {
        let result = toggle(.bold, "a  big  b", 1, 7)
        #expect(result.text == "a  **big**  b")
        #expect(result.selection == NSRange(location: 5, length: 3))
    }

    @Test func whitespaceOnlySelectionIsUnchanged() {
        let result = toggle(.bold, "a   b", 1, 3)
        #expect(result.text == "a   b")
    }

    @Test func handlesKoreanText() {
        let result = toggle(.bold, "안녕 세계", 3, 2)
        #expect(result.text == "안녕 **세계**")
        #expect(result.selection == NSRange(location: 5, length: 2))
    }

    @Test func handlesSurrogatePairOffsets() {
        let text = "😀 hi 👍"
        let result = toggle(.italic, text, 3, 2)
        #expect(result.text == "😀 *hi* 👍")
        #expect(result.selection == NSRange(location: 4, length: 2))

        let emoji = toggle(.bold, text, 6, 2)
        #expect(emoji.text == "😀 hi **👍**")
        #expect(emoji.selection == NSRange(location: 8, length: 2))

        let back = toggle(.bold, emoji.text, emoji.selection.location, emoji.selection.length)
        #expect(back.text == text)
    }

    @Test func outOfBoundsRangeIsClamped() {
        let result = toggle(.bold, "abc", 2, 10)
        #expect(result.text == "ab**c**")
    }
}
