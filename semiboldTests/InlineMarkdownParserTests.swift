import Foundation
import Testing

@testable import semibold

struct InlineMarkdownParserTests {
    private func range(_ location: Int, _ length: Int) -> NSRange {
        NSRange(location: location, length: length)
    }

    @Test func parsesBold() {
        let spans = InlineMarkdownParser.parse("**bold**")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 4))
        #expect(spans[0].openingDelimiterRange == range(0, 2))
        #expect(spans[0].closingDelimiterRange == range(6, 2))
        #expect(spans[0].url == nil)
    }

    @Test func parsesItalic() {
        let spans = InlineMarkdownParser.parse("*it*")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .italic)
        #expect(spans[0].contentRange == range(1, 2))
        #expect(spans[0].openingDelimiterRange == range(0, 1))
        #expect(spans[0].closingDelimiterRange == range(3, 1))
    }

    @Test func parsesBoldItalic() {
        let spans = InlineMarkdownParser.parse("***both***")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .boldItalic)
        #expect(spans[0].contentRange == range(3, 4))
        #expect(spans[0].openingDelimiterRange == range(0, 3))
        #expect(spans[0].closingDelimiterRange == range(7, 3))
    }

    @Test func parsesInlineCode() {
        let spans = InlineMarkdownParser.parse("`code`")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .inlineCode)
        #expect(spans[0].contentRange == range(1, 4))
        #expect(spans[0].openingDelimiterRange == range(0, 1))
        #expect(spans[0].closingDelimiterRange == range(5, 1))
    }

    @Test func parsesLink() {
        let spans = InlineMarkdownParser.parse("[text](http://a.b)")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .link)
        #expect(spans[0].contentRange == range(1, 4))
        #expect(spans[0].openingDelimiterRange == range(0, 1))
        #expect(spans[0].closingDelimiterRange == range(5, 13))
        #expect(spans[0].urlRange == range(7, 10))
        #expect(spans[0].url == "http://a.b")
    }

    @Test func offsetsIncludeSurroundingText() {
        let spans = InlineMarkdownParser.parse("ab **c** d")
        #expect(spans.count == 1)
        #expect(spans[0].contentRange == range(5, 1))
        #expect(spans[0].openingDelimiterRange == range(3, 2))
        #expect(spans[0].closingDelimiterRange == range(6, 2))
    }

    @Test func parsesMixedSpansInOrder() {
        let text = "a **b** *c* `d` [e](f)"
        let spans = InlineMarkdownParser.parse(text)
        #expect(spans.map(\.kind) == [.bold, .italic, .inlineCode, .link])
        #expect(spans[0].contentRange == range(4, 1))
        #expect(spans[1].contentRange == range(9, 1))
        #expect(spans[2].contentRange == range(13, 1))
        #expect(spans[3].contentRange == range(17, 1))
        #expect(spans[3].urlRange == range(20, 1))
        #expect(spans[3].closingDelimiterRange == range(18, 4))
        let ns = text as NSString
        #expect(spans.map { ns.substring(with: $0.contentRange) } == ["b", "c", "d", "e"])
    }

    @Test func parsesAdjacentSpans() {
        let spans = InlineMarkdownParser.parse("**a***b*")
        #expect(spans.map(\.kind) == [.bold, .italic])
        #expect(spans[0].contentRange == range(2, 1))
        #expect(spans[0].closingDelimiterRange == range(3, 2))
        #expect(spans[1].openingDelimiterRange == range(5, 1))
        #expect(spans[1].contentRange == range(6, 1))
    }

    @Test func parsesAdjacentDifferentKinds() {
        let spans = InlineMarkdownParser.parse("`a`[b](c)**d**")
        #expect(spans.map(\.kind) == [.inlineCode, .link, .bold])
        #expect(spans[1].openingDelimiterRange == range(3, 1))
        #expect(spans[2].openingDelimiterRange == range(9, 2))
    }

    @Test func parsesSpansAtStartAndEnd() {
        let spans = InlineMarkdownParser.parse("*a* mid `b`")
        #expect(spans.count == 2)
        #expect(spans[0].openingDelimiterRange == range(0, 1))
        #expect(spans[1].closingDelimiterRange == range(10, 1))
    }

    @Test func parsesRepeatedSameKind() {
        let spans = InlineMarkdownParser.parse("**a** x **b**")
        #expect(spans.map(\.contentRange) == [range(2, 1), range(10, 1)])
    }

    @Test func ignoresDelimitersInsideCode() {
        let spans = InlineMarkdownParser.parse("`*a* [b](c)`")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .inlineCode)
        #expect(spans[0].contentRange == range(1, 10))
    }

    @Test func codeDelimitersDoNotCloseBold() {
        let spans = InlineMarkdownParser.parse("**a `**` b**")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 8))
        #expect(spans[0].closingDelimiterRange == range(10, 2))
    }

    @Test func codeDelimitersDoNotCloseItalic() {
        let spans = InlineMarkdownParser.parse("*a `*` b*")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .italic)
        #expect(spans[0].closingDelimiterRange == range(8, 1))
    }

    @Test func codeBracketDoesNotCloseLink() {
        let spans = InlineMarkdownParser.parse("[a `]` b](u)")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .link)
        #expect(spans[0].contentRange == range(1, 7))
        #expect(spans[0].url == "u")
    }

    @Test func codeParenDoesNotEndLinkURL() {
        let spans = InlineMarkdownParser.parse("[a](`)`u)")
        #expect(spans.count == 1)
        #expect(spans[0].url == "`)`u")
    }

    @Test func emphasisWrappingCodeReturnsOnlyOuterSpan() {
        let spans = InlineMarkdownParser.parse("**a `b` c**")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 7))
    }

    @Test func unclosedEmphasisBeforeCodeIsIgnored() {
        let spans = InlineMarkdownParser.parse("*a `b*c`")
        #expect(spans.map(\.kind) == [.inlineCode])
    }

    @Test(arguments: ["**", "****", "**text", "text**", "*", "``", "`", "[]()", "[a](", "[a]", "[a](b", "***", "*****"])
    func ignoresUnmatchedOrEmptyDelimiters(text: String) {
        #expect(InlineMarkdownParser.parse(text).isEmpty)
    }

    @Test(arguments: ["2 * 3 * 4", "a ** b ** c", "* a*", "*a *", "** a**", "**a **", "a *\nb* c"])
    func ignoresWhitespaceFlankedEmphasis(text: String) {
        #expect(InlineMarkdownParser.parse(text).isEmpty)
    }

    @Test func skipsWhitespaceFlankedCloserAndUsesLaterOne() {
        let spans = InlineMarkdownParser.parse("*a * b*")
        #expect(spans.count == 1)
        #expect(spans[0].contentRange == range(1, 5))
    }

    @Test func innerItalicClosesBeforeBoldWhenRunIsLonger() {
        let spans = InlineMarkdownParser.parse("**a *i***")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 5))
        #expect(spans[0].closingDelimiterRange == range(7, 2))
    }

    @Test func backtickInLinkURLPairsWithLaterBacktickAndBreaksLink() {
        let spans = InlineMarkdownParser.parse("[a](u`rl) `x`")
        #expect(spans.map(\.kind) == [.inlineCode])
        #expect(spans[0].contentRange == range(6, 4))
    }

    @Test func unflankedSingleStarInsideBoldDoesNotAffectClosing() {
        let spans = InlineMarkdownParser.parse("**a * b***")
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 5))
        #expect(spans[0].closingDelimiterRange == range(7, 2))
    }

    @Test func secondInnerStarOpeningAgainKeepsFlatBold() {
        let text = "**a *b *c***"
        let spans = InlineMarkdownParser.parse(text)
        #expect(spans.count == 1)
        #expect(spans[0].kind == .bold)
        #expect(spans[0].contentRange == range(2, 8))
        #expect(spans[0].closingDelimiterRange == range(10, 2))
    }

    @Test func boldItalicClosedByShorterRunsStaysUnmatched() {
        #expect(InlineMarkdownParser.parse("***a* b**").isEmpty)
    }

    @Test func italicContainingBoldFallsBackToInnerBold() {
        let spans = InlineMarkdownParser.parse("*a **b***")
        #expect(spans.map(\.kind) == [.bold])
        #expect(spans[0].contentRange == range(5, 1))
    }

    private func assertRoundTrip(_ text: String, _ expected: [(InlineMarkdownSpan.Kind, String, String, String)]) {
        let spans = InlineMarkdownParser.parse(text)
        let ns = text as NSString
        #expect(spans.count == expected.count)
        for (span, want) in zip(spans, expected) {
            #expect(span.kind == want.0)
            #expect(ns.substring(with: span.openingDelimiterRange) == want.1)
            #expect(ns.substring(with: span.contentRange) == want.2)
            #expect(ns.substring(with: span.closingDelimiterRange) == want.3)
        }
    }

    @Test func koreanTextOffsets() {
        assertRoundTrip("안녕 **굵게** 그리고 *기울임* `코드` [링크](http://a.b)", [
            (.bold, "**", "굵게", "**"),
            (.italic, "*", "기울임", "*"),
            (.inlineCode, "`", "코드", "`"),
            (.link, "[", "링크", "](http://a.b)")
        ])
    }

    @Test func surrogatePairEmojiOffsets() {
        assertRoundTrip("😀 **😀a😀** *🎉* `🚀` [😀](u)", [
            (.bold, "**", "😀a😀", "**"),
            (.italic, "*", "🎉", "*"),
            (.inlineCode, "`", "🚀", "`"),
            (.link, "[", "😀", "](u)")
        ])
    }

    @Test func zwjSequenceAndFlagOffsets() {
        assertRoundTrip("👨‍👩‍👧 **👨‍👩‍👧** *🇰🇷* `🇺🇸🇯🇵` [👨‍👩‍👧](🇰🇷)", [
            (.bold, "**", "👨‍👩‍👧", "**"),
            (.italic, "*", "🇰🇷", "*"),
            (.inlineCode, "`", "🇺🇸🇯🇵", "`"),
            (.link, "[", "👨‍👩‍👧", "](🇰🇷)")
        ])
    }

    @Test func combiningCharacterOffsets() {
        let e = "e\u{0301}"
        assertRoundTrip("\(e)**\(e)\(e)**\(e) *a\u{0308}* `\(e)` [\(e)](\(e))", [
            (.bold, "**", "\(e)\(e)", "**"),
            (.italic, "*", "a\u{0308}", "*"),
            (.inlineCode, "`", e, "`"),
            (.link, "[", e, "](\(e))")
        ])
    }

    @Test func boldItalicWithEmoji() {
        assertRoundTrip("가***😀***나", [(.boldItalic, "***", "😀", "***")])
    }

    @Test func urlRangeMatchesURLWithEmoji() {
        let text = "한[글](http://😀.kr)"
        let spans = InlineMarkdownParser.parse(text)
        #expect(spans.count == 1)
        #expect((text as NSString).substring(with: spans[0].urlRange ?? NSRange()) == "http://😀.kr")
        #expect(spans[0].url == "http://😀.kr")
    }
}
