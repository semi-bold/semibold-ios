import Testing
import SwiftUI
import UIKit

@testable import semibold

@MainActor
struct BlockTextStyleRetentionTests {
    private func restyled(
        _ text: String, style: TextStyleToken, color: Color = AppTheme.Colors.Content.primary, mono: Bool = false
    ) -> (UITextView, UIFont, UIColor) {
        let field = ParagraphTextField(
            blockId: "b",
            text: .constant(text),
            textStyle: style,
            textColor: color,
            isMonospaced: mono,
            onTextChange: { _ in },
            onEnter: { _ in },
            onBackspaceAtStart: {},
            cursorOffsetToApply: .constant(nil)
        )
        let textView = UITextView()
        textView.text = text
        field.restyle(textView)
        return (textView, field.baseFont, UIColor(color))
    }

    private func font(_ tv: UITextView, _ i: Int) -> UIFont {
        tv.textStorage.attribute(.font, at: i, effectiveRange: nil) as! UIFont
    }

    private func weight(_ f: UIFont) -> CGFloat {
        let traits = f.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        return traits?[.weight] as? CGFloat ?? 0
    }

    @Test(arguments: [
        AppTheme.Typography.heading1, AppTheme.Typography.heading2,
        AppTheme.Typography.title, AppTheme.Typography.body
    ])
    func plainTextKeepsBaseFontAndColor(style: TextStyleToken) {
        let (tv, base, color) = restyled("plain **b** end", style: style)
        for i in [0, 3, 14] {
            #expect(font(tv, i) == base)
            #expect(tv.textStorage.attribute(.foregroundColor, at: i, effectiveRange: nil) as? UIColor == color)
        }
    }

    @Test func quoteColorIsKept() {
        let (tv, _, color) = restyled("quote *i*", style: AppTheme.Typography.body, color: AppTheme.Colors.Content.secondary)
        #expect(tv.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor == color)
        #expect(tv.textStorage.attribute(.foregroundColor, at: 7, effectiveRange: nil) as? UIColor == color)
    }

    @Test func boldAndCodeInHeadingKeepSizeAndWeight() {
        let (tv, base, _) = restyled("**b** `c`", style: AppTheme.Typography.heading1)
        let bold = font(tv, 2)
        #expect(bold.pointSize == base.pointSize)
        #expect(bold.fontDescriptor.symbolicTraits.contains(.traitBold))
        let code = font(tv, 7)
        #expect(code.pointSize == base.pointSize)
        #expect(code.fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
        #expect(abs(weight(code) - weight(base)) < 0.01)
    }

    @Test func codeBlockIgnoresInlineMarkdown() {
        let (tv, base, color) = restyled("**x**", style: AppTheme.Typography.body, mono: true)
        for i in 0..<5 {
            #expect(font(tv, i) == base)
            #expect(tv.textStorage.attribute(.foregroundColor, at: i, effectiveRange: nil) as? UIColor == color)
        }
        #expect(base.fontDescriptor.symbolicTraits.contains(.traitMonoSpace))
    }
}
