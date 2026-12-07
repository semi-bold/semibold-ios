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
}
