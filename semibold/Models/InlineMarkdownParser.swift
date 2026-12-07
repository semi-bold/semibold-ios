import Foundation

struct InlineMarkdownSpan: Equatable {
    enum Kind: Equatable {
        case bold, italic, boldItalic, inlineCode, link
    }

    let kind: Kind
    let contentRange: NSRange
    let openingDelimiterRange: NSRange
    /// For links this covers `](url)`.
    let closingDelimiterRange: NSRange
    /// Only set for links.
    let urlRange: NSRange?
    let url: String?
}

enum InlineMarkdownParser {
    private static let star = UInt16(UInt8(ascii: "*"))
    private static let backtick = UInt16(UInt8(ascii: "`"))
    private static let openBracket = UInt16(UInt8(ascii: "["))
    private static let closeBracket = UInt16(UInt8(ascii: "]"))
    private static let openParen = UInt16(UInt8(ascii: "("))
    private static let closeParen = UInt16(UInt8(ascii: ")"))

    static func parse(_ text: String) -> [InlineMarkdownSpan] {
        let units = Array(text.utf16)
        let inCode = codeMask(for: units)
        var spans: [InlineMarkdownSpan] = []
        var index = 0

        while index < units.count {
            let span: InlineMarkdownSpan?
            switch units[index] {
            case backtick: span = codeSpan(in: units, at: index)
            case openBracket: span = linkSpan(in: units, inCode: inCode, at: index)
            case star: span = emphasisSpan(in: units, inCode: inCode, at: index)
            default: span = nil
            }

            if let span {
                spans.append(span)
                index = NSMaxRange(span.closingDelimiterRange)
            } else if units[index] == star {
                index += starRunLength(in: units, at: index)
            } else {
                index += 1
            }
        }
        return spans
    }

    private static func codeSpan(in units: [UInt16], at start: Int) -> InlineMarkdownSpan? {
        let contentStart = start + 1
        guard let close = units[contentStart...].firstIndex(of: backtick), close > contentStart else { return nil }
        return InlineMarkdownSpan(
            kind: .inlineCode,
            contentRange: NSRange(location: contentStart, length: close - contentStart),
            openingDelimiterRange: NSRange(location: start, length: TextMarkDelimiter.inlineCode.utf16.count),
            closingDelimiterRange: NSRange(location: close, length: TextMarkDelimiter.inlineCode.utf16.count),
            urlRange: nil,
            url: nil
        )
    }

    private static func linkSpan(in units: [UInt16], inCode: [Bool], at start: Int) -> InlineMarkdownSpan? {
        let contentStart = start + 1
        guard let closeBracketIndex = firstIndex(of: closeBracket, in: units, inCode: inCode, from: contentStart),
              closeBracketIndex > contentStart,
              closeBracketIndex + 1 < units.count,
              units[closeBracketIndex + 1] == openParen
        else { return nil }

        let urlStart = closeBracketIndex + 2
        guard urlStart <= units.count,
              let closeParenIndex = firstIndex(of: closeParen, in: units, inCode: inCode, from: urlStart)
        else { return nil }

        let urlRange = NSRange(location: urlStart, length: closeParenIndex - urlStart)
        return InlineMarkdownSpan(
            kind: .link,
            contentRange: NSRange(location: contentStart, length: closeBracketIndex - contentStart),
            openingDelimiterRange: NSRange(location: start, length: TextMarkDelimiter.linkOpen.utf16.count),
            closingDelimiterRange: NSRange(location: closeBracketIndex, length: closeParenIndex + 1 - closeBracketIndex),
            urlRange: urlRange,
            url: String(decoding: units[urlStart..<closeParenIndex], as: UTF16.self)
        )
    }

    private static func emphasisSpan(in units: [UInt16], inCode: [Bool], at start: Int) -> InlineMarkdownSpan? {
        let runLength = starRunLength(in: units, at: start)
        let kind: InlineMarkdownSpan.Kind
        let italicLength = TextMarkDelimiter.italic.utf16.count
        let boldLength = TextMarkDelimiter.bold.utf16.count
        switch runLength {
        case italicLength: kind = .italic
        case boldLength: kind = .bold
        case boldLength + italicLength: kind = .boldItalic
        default: return nil
        }

        let contentStart = start + runLength
        guard contentStart < units.count, !isWhitespace(units[contentStart]) else { return nil }

        var index = contentStart
        var singleStarOpen = false
        while index < units.count {
            guard !inCode[index], units[index] == star else {
                index += 1
                continue
            }
            let length = starRunLength(in: units, at: index)
            defer { index += length }

            if length == 1, kind == .bold {
                let nextIsText = index + 1 < units.count && !isWhitespace(units[index + 1])
                let previousIsText = !isWhitespace(units[index - 1])
                if singleStarOpen ? previousIsText : nextIsText { singleStarOpen.toggle() }
                continue
            }
            // A longer run closes bold; an inner `*` still open takes the run's first star.
            let closes = length == runLength || (kind == .bold && length > runLength)
            guard closes else { continue }
            let closeStart = singleStarOpen ? index + length - runLength : index
            guard closeStart > contentStart, !isWhitespace(units[closeStart - 1]) else { continue }
            return InlineMarkdownSpan(
                kind: kind,
                contentRange: NSRange(location: contentStart, length: closeStart - contentStart),
                openingDelimiterRange: NSRange(location: start, length: runLength),
                closingDelimiterRange: NSRange(location: closeStart, length: runLength),
                urlRange: nil,
                url: nil
            )
        }
        return nil
    }

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }

    private static func codeMask(for units: [UInt16]) -> [Bool] {
        var mask = [Bool](repeating: false, count: units.count)
        var index = 0
        while index < units.count {
            if units[index] == backtick, let span = codeSpan(in: units, at: index) {
                let end = NSMaxRange(span.closingDelimiterRange)
                for covered in index..<end { mask[covered] = true }
                index = end
            } else {
                index += 1
            }
        }
        return mask
    }

    private static func firstIndex(of unit: UInt16, in units: [UInt16], inCode: [Bool], from start: Int) -> Int? {
        guard start < units.count else { return nil }
        return (start..<units.count).first { units[$0] == unit && !inCode[$0] }
    }

    private static func starRunLength(in units: [UInt16], at start: Int) -> Int {
        var end = start
        while end < units.count, units[end] == star { end += 1 }
        return end - start
    }
}
