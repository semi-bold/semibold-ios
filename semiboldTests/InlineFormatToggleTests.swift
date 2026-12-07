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

    // MARK: - Mixed state

    @Test(arguments: [
        (InlineFormatKind.bold, "a **b** c", "**a b c**", "**"),
        (InlineFormatKind.italic, "a *b* c", "*a b c*", "*"),
        (InlineFormatKind.inlineCode, "a `b` c", "`a b c`", "`"),
    ])
    func partiallyFormattedSelectionBecomesFullyFormatted(kind: InlineFormatKind, text: String, expected: String, delimiter: String) {
        let result = toggle(kind, text, 0, text.utf16.count)
        #expect(result.text == expected)
        #expect(result.selection == NSRange(location: delimiter.count, length: "a b c".utf16.count))
    }

    @Test(arguments: [
        (InlineFormatKind.bold, "x **a b** y", 7),
        (InlineFormatKind.italic, "x *a b* y", 5),
        (InlineFormatKind.inlineCode, "x `a b` y", 5),
    ])
    func fullyFormattedSelectionUnwraps(kind: InlineFormatKind, text: String, length: Int) {
        let result = toggle(kind, text, 2, length)
        #expect(result.text == "x a b y")
        #expect(result.selection == NSRange(location: 2, length: 3))
    }

    @Test func selectionSpanningTwoSpansIsFullyFormattedAndUnwrapsBoth() {
        let text = "**a** **b**"
        #expect(InlineFormatToggle.isFullyFormatted(.bold, in: text, range: NSRange(location: 0, length: 11)))
        let result = toggle(.bold, text, 0, 11)
        #expect(result.text == "a b")
        #expect(result.selection == NSRange(location: 0, length: 3))
    }

    @Test func strictInsideSelectionSplitsSpan() {
        let result = toggle(.bold, "**abc**", 3, 1)
        #expect(result.text == "**a**b**c**")
        #expect(result.selection == NSRange(location: 5, length: 1))

        let italic = toggle(.italic, "*abc*", 2, 1)
        #expect(italic.text == "*a*b*c*")
        #expect(italic.selection == NSRange(location: 3, length: 1))

        let code = toggle(.inlineCode, "`abc`", 2, 1)
        #expect(code.text == "`a`b`c`")
    }

    @Test func unwrapAtSpanEdgeLeavesNoEmptyDelimiters() {
        let head = toggle(.bold, "**abc**", 2, 1)
        #expect(head.text == "a**bc**")
        #expect(head.selection == NSRange(location: 0, length: 1))

        let tail = toggle(.bold, "**abc**", 4, 1)
        #expect(tail.text == "**ab**c")
        #expect(tail.selection == NSRange(location: 6, length: 1))
    }

    @Test func splitKeepsWhitespaceOutsideDelimiters() {
        let result = toggle(.bold, "**a b c**", 4, 1)
        #expect(result.text == "**a** b **c**")
        #expect(result.selection == NSRange(location: 6, length: 1))
    }

    @Test func overlappingSelectionMergesIntoSingleSpan() {
        let right = toggle(.bold, "**ab** cd", 3, 6)
        #expect(right.text == "**ab cd**")
        #expect(right.selection == NSRange(location: 3, length: 4))

        let left = toggle(.bold, "ab **cd**", 1, 6)
        #expect(left.text == "a**b cd**")
        #expect(left.selection == NSRange(location: 3, length: 4))
    }

    @Test func wrapAbsorbsInnerAndAdjacentSpans() {
        let inner = toggle(.bold, "a **b** c d", 0, 11)
        #expect(inner.text == "**a b c d**")

        let adjacent = toggle(.bold, "**a**b", 5, 1)
        #expect(adjacent.text == "**ab**")
        #expect(adjacent.selection == NSRange(location: 3, length: 1))
    }

    @Test func selectionIncludingDelimitersIsNormalized() {
        let result = toggle(.bold, "**abc**", 0, 7)
        #expect(result.text == "abc")
        #expect(result.selection == NSRange(location: 0, length: 3))
    }

    @Test func boldItalicCountsAsBothAndKeepsOtherKind() {
        #expect(InlineFormatToggle.isFullyFormatted(.bold, in: "***x***", range: NSRange(location: 3, length: 1)))
        #expect(InlineFormatToggle.isFullyFormatted(.italic, in: "***x***", range: NSRange(location: 3, length: 1)))
        #expect(toggle(.bold, "***x***", 3, 1).text == "*x*")
        #expect(toggle(.italic, "***x***", 3, 1).text == "**x**")
        #expect(toggle(.bold, "***x*** y", 0, 9).text == "***x*** **y**")
    }

    @Test func forcedModesIgnoreCurrentState() {
        let text = "a **b** c"
        let range = NSRange(location: 0, length: 9)
        #expect(InlineFormatToggle.apply(.bold, in: text, range: range, mode: .wrap).text == "**a b c**")
        #expect(InlineFormatToggle.apply(.bold, in: "plain", range: NSRange(location: 0, length: 5), mode: .unwrap).text == "plain")
        #expect(InlineFormatToggle.apply(.bold, in: text, range: range, mode: .unwrap).text == "a b c")
    }

    @Test func forcedModesOnEmptyRangeAreNoOps() {
        for mode in [InlineFormatMode.wrap, .unwrap] {
            let result = InlineFormatToggle.apply(.bold, in: "abcd", range: NSRange(location: 2, length: 0), mode: mode)
            #expect(result.text == "abcd")
            #expect(result.selection == NSRange(location: 2, length: 0))
        }
    }

    @Test(arguments: [
        (InlineFormatKind.bold, "ab****cd", 4),
        (InlineFormatKind.italic, "ab**cd", 3),
        (InlineFormatKind.inlineCode, "ab``cd", 3),
    ])
    func secondPressOnEmptyPairRemovesIt(kind: InlineFormatKind, pair: String, caret: Int) {
        let result = toggle(kind, pair, caret, 0)
        #expect(result.text == "abcd")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func italicCaretInsideEmptyBoldPairInsertsInsteadOfBreakingIt() {
        let result = toggle(.italic, "ab****cd", 4, 0)
        #expect(result.text == "ab******cd")
    }

    @Test func caretInsideCodeDoesNotInsertBoldOrItalic() {
        for kind in [InlineFormatKind.bold, .italic] {
            let result = toggle(kind, "a `code` b", 5, 0)
            #expect(result.text == "a `code` b")
            #expect(result.selection == NSRange(location: 5, length: 0))
        }
    }

    @Test func selectionInsideCodeDoesNotWrapBold() {
        #expect(toggle(.bold, "a `code` b", 4, 2).text == "a `code` b")
    }

    @Test func koreanPartialBoldBecomesWholeThenUnwraps() {
        let wrapped = toggle(.bold, "안녕 **세계** 끝", 0, 11)
        #expect(wrapped.text == "**안녕 세계 끝**")
        #expect(wrapped.selection == NSRange(location: 2, length: 7))
        let split = toggle(.bold, wrapped.text, 5, 2)
        #expect(split.text == "**안녕** 세계 **끝**")
        #expect(split.selection == NSRange(location: 7, length: 2))
    }

    // MARK: - Cross-kind safety

    @Test(arguments: [
        (InlineFormatKind.bold, "*a* b", "***a*** **b**"),
        (InlineFormatKind.italic, "**a** b", "***a*** *b*"),
        (InlineFormatKind.bold, "a *b*", "**a** ***b***"),
        (InlineFormatKind.italic, "a **b**", "*a* ***b***"),
        (InlineFormatKind.bold, "a *b* c", "**a** ***b*** **c**"),
        (InlineFormatKind.bold, "**a** *b*", "**a** ***b***"),
        (InlineFormatKind.italic, "a **b** c", "*a* ***b*** *c*"),
    ])
    func oppositeKindSpanBecomesBoldItalicAndRestIsWrappedSeparately(kind: InlineFormatKind, text: String, expected: String) {
        let result = toggle(kind, text, 0, text.utf16.count)
        #expect(result.text == expected)
        #expect(InlineFormatToggle.isFullyFormatted(kind, in: result.text, range: result.selection))
        let boldItalicCount = InlineMarkdownParser.parse(text).filter { $0.kind != .boldItalic }.count
        #expect(InlineMarkdownParser.parse(result.text).contains { $0.kind == .boldItalic } || boldItalicCount == 0)
    }

    @Test(arguments: [
        (InlineFormatKind.bold, "*a*b"),
        (InlineFormatKind.bold, "***x***y"),
        (InlineFormatKind.italic, "**a**b"),
    ])
    func ambiguousAdjacentCasesLeaveTextUntouched(kind: InlineFormatKind, text: String) {
        #expect(toggle(kind, text, 0, text.utf16.count).text == text)
    }

    @Test(arguments: [InlineFormatKind.bold, .italic])
    func partialUnwrapOfBoldItalicIsNoOp(kind: InlineFormatKind) {
        let text = "***abc***"
        let result = toggle(kind, text, 4, 1)
        #expect(result.text == text)
    }

    @Test func toggleNeverLosesSpansOutsideSelection() {
        let texts = ["*a* b", "**a** b", "a *b*", "***x***y", "***abc***", "*a*b", "a **b** c *d*", "`c` **x** y", "안녕 **세계** *끝*"]
        for kind in [InlineFormatKind.bold, .italic, .inlineCode] {
            for text in texts {
                let length = text.utf16.count
                for location in 0..<length {
                    for selected in 1...(length - location) {
                        let range = NSRange(location: location, length: selected)
                        let result = InlineFormatToggle.toggle(kind, in: text, range: range)
                        let kept = InlineMarkdownParser.parse(result.text).map(\.kind)
                        let opposite: InlineMarkdownSpan.Kind? = kind == .bold ? .italic : (kind == .italic ? .bold : nil)
                        if result.text != text {
                            let newSpans = InlineMarkdownParser.parse(result.text)
                            let newUnits = Array(result.text.utf16)
                            let oldUnits = Array(text.utf16)
                            for span in InlineMarkdownParser.parse(text) where span.kind == opposite {
                                let full = NSRange(location: span.openingDelimiterRange.location, length: NSMaxRange(span.closingDelimiterRange) - span.openingDelimiterRange.location)
                                guard full.location >= range.location, NSMaxRange(full) <= NSMaxRange(range), result.selection.length > 0, InlineFormatToggle.isFullyFormatted(kind, in: result.text, range: result.selection) else { continue }
                                let content = Array(oldUnits[span.contentRange.location..<NSMaxRange(span.contentRange)])
                                let survives = newSpans.contains {
                                    ($0.kind == span.kind || $0.kind == .boldItalic) && Array(newUnits[$0.contentRange.location..<NSMaxRange($0.contentRange)]) == content
                                }
                                #expect(survives, "\(kind) \(text) \(range) -> \(result.text)")
                            }
                        }
                        for span in InlineMarkdownParser.parse(text) {
                            let full = NSRange(location: span.openingDelimiterRange.location, length: NSMaxRange(span.closingDelimiterRange) - span.openingDelimiterRange.location)
                            guard NSIntersectionRange(full, range).length == 0, full.location > NSMaxRange(range) || NSMaxRange(full) < range.location else { continue }
                            #expect(kept.contains(span.kind), "\(kind) \(text) \(range) -> \(result.text)")
                        }
                    }
                }
            }
        }
    }

    // MARK: - Link

    private func link(_ text: String, _ location: Int, _ length: Int) -> InlineFormatResult {
        InlineFormatToggle.toggleLink(in: text, range: NSRange(location: location, length: length))
    }

    @Test func linkWrapsSelectionAndUnwrapsFromLinkText() {
        let wrapped = link("hello big world", 6, 3)
        #expect(wrapped.text == "hello [big]() world")
        #expect(wrapped.selection == NSRange(location: 7, length: 3))

        let unwrapped = link(wrapped.text, wrapped.selection.location, wrapped.selection.length)
        #expect(unwrapped.text == "hello big world")
        #expect(unwrapped.selection == NSRange(location: 6, length: 3))
    }

    @Test func linkUnwrapsWholeLinkAndDropsURL() {
        let result = link("a [b](https://x.y) c", 2, 16)
        #expect(result.text == "a b c")
        #expect(result.selection == NSRange(location: 2, length: 1))
    }

    @Test func linkUnwrapsWhenSelectionLiesInsideLinkText() {
        let result = link("[hello](u)", 3, 2)
        #expect(result.text == "hello")
        #expect(result.selection == NSRange(location: 2, length: 2))
    }

    @Test func linkPartialOverlapUnwrapsInsteadOfNesting() {
        let result = link("ab [cd]() ef", 1, 6)
        #expect(result.text == "ab cd ef")
    }

    @Test func linkTrimsWhitespace() {
        #expect(link("a  b  c", 1, 4).text == "a  [b]()  c")
    }

    @Test func linkCaretInsertsEmptySyntaxWithCaretInBrackets() {
        let result = link("ab", 1, 0)
        #expect(result.text == "a[]()b")
        #expect(result.selection == NSRange(location: 2, length: 0))
    }

    @Test func linkCaretInsideLinkTextUnwraps() {
        let result = link("[ab](u)", 2, 0)
        #expect(result.text == "ab")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func linkWorksWithKorean() {
        let wrapped = link("안녕 세상 좋아", 3, 2)
        #expect(wrapped.text == "안녕 [세상]() 좋아")
        #expect(link(wrapped.text, wrapped.selection.location, wrapped.selection.length).text == "안녕 세상 좋아")
    }

    @Test func linkInsideInlineCodeIsNoOp() {
        #expect(link("a `code` b", 3, 2).text == "a `code` b")
        #expect(link("a `code` b", 4, 0).text == "a `code` b")
    }

    @Test func linkInsideBoldWrapsAndUnwraps() {
        let wrapped = link("**a b**", 4, 1)
        #expect(wrapped.text == "**a [b]()**")
        #expect(link(wrapped.text, wrapped.selection.location, wrapped.selection.length).text == "**a b**")
    }

    @Test func linkOnWholeBoldTextStaysInsideEmphasis() {
        let wrapped = link("**b**", 0, 5)
        #expect(wrapped.text == "**[b]()**")
        #expect(wrapped.selection == NSRange(location: 3, length: 1))
    }

    @Test func linkThatWouldBreakEmphasisIsNoOp() {
        #expect(link("**a b** c", 4, 5).text == "**a b** c")
    }

    @Test func linkCaretInsertBreakingEmphasisIsNoOp() {
        #expect(link("a**b**", 2, 0).text == "a**b**")
    }

    @Test func linkCaretInEmptyBracketsUndoesInsert() {
        let result = link("a[]()b", 2, 0)
        #expect(result.text == "ab")
        #expect(result.selection == NSRange(location: 1, length: 0))
    }

    @Test func linkCaretInURLPartIsNoOp() {
        #expect(link("[ab](url)", 6, 0).text == "[ab](url)")
    }

    @Test func linkSelectionContainingBracketsIsNoOp() {
        #expect(link("a [b c", 0, 6).text == "a [b c")
        #expect(link("a ]b c", 0, 6).text == "a ]b c")
    }

    @Test func linkSelectionAcrossTwoLinksUnwrapsBoth() {
        let result = link("[a](1) x [b](2)", 0, 15)
        #expect(result.text == "a x b")
        #expect(result.selection == NSRange(location: 0, length: 5))
    }

    @Test func linkWithEmphasisInTextIsNoOp() {
        let result = link("[**b**](u)", 3, 1)
        #expect(result.text == "[**b**](u)")
    }
}
