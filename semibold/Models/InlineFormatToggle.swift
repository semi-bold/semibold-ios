import Foundation

enum InlineFormatKind: Equatable {
    case bold, italic, inlineCode

    var delimiter: String {
        switch self {
        case .bold: TextMarkDelimiter.bold
        case .italic: TextMarkDelimiter.italic
        case .inlineCode: TextMarkDelimiter.inlineCode
        }
    }

    /// `***x***` counts as both bold and italic.
    func matches(_ spanKind: InlineMarkdownSpan.Kind) -> Bool {
        switch (self, spanKind) {
        case (.bold, .bold), (.bold, .boldItalic),
             (.italic, .italic), (.italic, .boldItalic),
             (.inlineCode, .inlineCode): true
        default: false
        }
    }
}

struct InlineFormatResult: Equatable {
    let text: String
    /// Still covers the same characters the user had selected (caret between delimiters when empty).
    let selection: NSRange
}

enum InlineFormatToggle {
    /// All offsets are UTF-16, matching `UITextView.selectedRange` and `InlineMarkdownParser`.
    static func toggle(_ kind: InlineFormatKind, in text: String, range: NSRange) -> InlineFormatResult {
        let units = Array(text.utf16)
        let delimiter = Array(kind.delimiter.utf16)
        let clamped = clamp(range, length: units.count)

        if clamped.length == 0 {
            return insert(delimiter, around: clamped, into: units)
        }

        let target = trimmingWhitespace(clamped, in: units)
        guard target.length > 0 else { return InlineFormatResult(text: text, selection: clamped) }

        if let span = InlineMarkdownParser.parse(text).first(where: { kind.matches($0.kind) && isExactMatch(target, of: $0) }) {
            var result = units
            // Closing first so the opening offset stays valid.
            result.removeSubrange(span.closingDelimiterRange.location..<span.closingDelimiterRange.location + delimiter.count)
            result.removeSubrange(span.openingDelimiterRange.location..<span.openingDelimiterRange.location + delimiter.count)
            let selection = NSRange(location: span.contentRange.location - delimiter.count, length: span.contentRange.length)
            return InlineFormatResult(text: String(decoding: result, as: UTF16.self), selection: selection)
        }

        var result = units
        result.insert(contentsOf: delimiter, at: NSMaxRange(target))
        result.insert(contentsOf: delimiter, at: target.location)
        let selection = NSRange(location: target.location + delimiter.count, length: target.length)
        return InlineFormatResult(text: String(decoding: result, as: UTF16.self), selection: selection)
    }

    private static func insert(_ delimiter: [UInt16], around caret: NSRange, into units: [UInt16]) -> InlineFormatResult {
        var result = units
        result.insert(contentsOf: delimiter + delimiter, at: caret.location)
        return InlineFormatResult(
            text: String(decoding: result, as: UTF16.self),
            selection: NSRange(location: caret.location + delimiter.count, length: 0)
        )
    }

    private static func isExactMatch(_ range: NSRange, of span: InlineMarkdownSpan) -> Bool {
        let whole = NSRange(
            location: span.openingDelimiterRange.location,
            length: NSMaxRange(span.closingDelimiterRange) - span.openingDelimiterRange.location
        )
        return range == span.contentRange || range == whole
    }

    private static func clamp(_ range: NSRange, length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        let end = min(max(NSMaxRange(range), location), length)
        return NSRange(location: location, length: end - location)
    }

    private static func trimmingWhitespace(_ range: NSRange, in units: [UInt16]) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        while start < end, isWhitespace(units[start]) { start += 1 }
        while end > start, isWhitespace(units[end - 1]) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }

    private static func isWhitespace(_ unit: UInt16) -> Bool {
        guard let scalar = Unicode.Scalar(unit) else { return false }
        return CharacterSet.whitespacesAndNewlines.contains(scalar)
    }
}
