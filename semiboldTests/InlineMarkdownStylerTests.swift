import XCTest
import UIKit
@testable import semibold

final class InlineMarkdownStylerTests: XCTestCase {
    private let base = UIFont.systemFont(ofSize: 16)
    private let baseColor = UIColor.white

    private func styled(_ text: String) -> NSAttributedString {
        let storage = NSMutableAttributedString(string: text)
        InlineMarkdownStyler.apply(
            to: storage, baseFont: base, baseColor: baseColor, spans: InlineMarkdownParser.parse(text)
        )
        return storage
    }

    private func traits(_ s: NSAttributedString, at i: Int) -> UIFontDescriptor.SymbolicTraits {
        (s.attribute(.font, at: i, effectiveRange: nil) as! UIFont).fontDescriptor.symbolicTraits
    }

    private func color(_ s: NSAttributedString, at i: Int) -> UIColor {
        s.attribute(.foregroundColor, at: i, effectiveRange: nil) as! UIColor
    }

    func testBold() {
        let s = styled("**a**")
        XCTAssertTrue(traits(s, at: 2).contains(.traitBold))
        XCTAssertEqual(color(s, at: 2), baseColor)
        for i in [0, 1, 3, 4] {
            XCTAssertEqual(color(s, at: i), InlineMarkdownStyler.delimiterColor)
            XCTAssertFalse(traits(s, at: i).contains(.traitBold))
        }
    }

    func testItalic() {
        let s = styled("*a*")
        XCTAssertTrue(traits(s, at: 1).contains(.traitItalic))
        XCTAssertFalse(traits(s, at: 1).contains(.traitBold))
        XCTAssertEqual(color(s, at: 0), InlineMarkdownStyler.delimiterColor)
        XCTAssertEqual(color(s, at: 2), InlineMarkdownStyler.delimiterColor)
    }

    func testBoldItalic() {
        let s = styled("***a***")
        XCTAssertTrue(traits(s, at: 3).contains([.traitBold, .traitItalic]))
        for i in [0, 1, 2, 4, 5, 6] { XCTAssertEqual(color(s, at: i), InlineMarkdownStyler.delimiterColor) }
    }

    func testInlineCode() {
        let s = styled("`a`")
        XCTAssertTrue(traits(s, at: 1).contains(.traitMonoSpace))
        XCTAssertFalse(traits(s, at: 0).contains(.traitMonoSpace))
        XCTAssertEqual(color(s, at: 0), InlineMarkdownStyler.delimiterColor)
        XCTAssertEqual(color(s, at: 2), InlineMarkdownStyler.delimiterColor)
    }

    func testLink() {
        let s = styled("[a](u)")
        XCTAssertEqual(color(s, at: 1), InlineMarkdownStyler.linkColor)
        XCTAssertNotNil(s.attribute(.underlineStyle, at: 1, effectiveRange: nil))
        XCTAssertNil(s.attribute(.link, at: 1, effectiveRange: nil))
        for i in [0, 2, 3, 4, 5] {
            XCTAssertEqual(color(s, at: i), InlineMarkdownStyler.delimiterColor)
            XCTAssertNil(s.attribute(.underlineStyle, at: i, effectiveRange: nil))
        }
    }

    func testPlainTextKeepsBaseAndStringUnchanged() {
        let s = styled("x **a** y")
        XCTAssertEqual(s.string, "x **a** y")
        XCTAssertEqual(color(s, at: 0), baseColor)
        XCTAssertEqual(color(s, at: 8), baseColor)
    }
}
