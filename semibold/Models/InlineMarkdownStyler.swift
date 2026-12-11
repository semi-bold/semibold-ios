import UIKit

enum InlineMarkdownStyler {
    static let delimiterColor = UIColor(AppTheme.Colors.Content.tertiary)
    static let linkColor = UIColor(AppTheme.Colors.accent)

    static func baseAttributes(font: UIFont, color: UIColor) -> [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: color]
    }

    /// Restyles in place without touching the string, so selection offsets stay 1:1 with the plain text.
    static func apply(
        to storage: NSMutableAttributedString,
        baseFont: UIFont,
        baseColor: UIColor,
        spans: [InlineMarkdownSpan]
    ) {
        let full = NSRange(location: 0, length: storage.length)
        storage.setAttributes(baseAttributes(font: baseFont, color: baseColor), range: full)

        for span in spans {
            for range in [span.openingDelimiterRange, span.closingDelimiterRange] where inBounds(range, full) {
                storage.addAttribute(.foregroundColor, value: delimiterColor, range: range)
            }
            guard inBounds(span.contentRange, full) else { continue }
            switch span.kind {
            case .bold:
                storage.addAttribute(.font, value: font(baseFont, adding: .traitBold), range: span.contentRange)
            case .italic:
                storage.addAttribute(.font, value: font(baseFont, adding: .traitItalic), range: span.contentRange)
            case .boldItalic:
                storage.addAttribute(
                    .font, value: font(baseFont, adding: [.traitBold, .traitItalic]), range: span.contentRange
                )
            case .inlineCode:
                storage.addAttribute(.font, value: monospaced(baseFont), range: span.contentRange)
            case .link:
                storage.addAttributes(
                    [.foregroundColor: linkColor, .underlineStyle: NSUnderlineStyle.single.rawValue],
                    range: span.contentRange
                )
            }
        }
    }

    static func font(_ base: UIFont, adding traits: UIFontDescriptor.SymbolicTraits) -> UIFont {
        let descriptor = base.fontDescriptor.withSymbolicTraits(base.fontDescriptor.symbolicTraits.union(traits))
        return descriptor.map { UIFont(descriptor: $0, size: base.pointSize) } ?? base
    }

    static func monospaced(_ base: UIFont) -> UIFont {
        let traits = base.fontDescriptor.object(forKey: .traits) as? [UIFontDescriptor.TraitKey: Any]
        let weight = (traits?[.weight] as? CGFloat).map { UIFont.Weight($0) } ?? .regular
        return UIFont.monospacedSystemFont(ofSize: base.pointSize, weight: weight)
    }

    private static func inBounds(_ range: NSRange, _ full: NSRange) -> Bool {
        range.location >= 0 && NSMaxRange(range) <= NSMaxRange(full)
    }
}
