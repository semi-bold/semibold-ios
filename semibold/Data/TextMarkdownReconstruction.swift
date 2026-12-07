import Foundation

/// The kind of inline formatting a `TextMark.markType` records — bold,
/// italic, strikethrough, inline code, or a link (`DOCUMENT_MODEL.md`
/// §4.2). `link` pairs with `TextMark.valueText` for the link's
/// destination URL.
enum TextMarkKind {
    static let bold = "bold"
    static let italic = "italic"
    static let strike = "strike"
    static let inlineCode = "inline_code"
    static let link = "link"
}

/// Markdown delimiter literals shared by reconstruction and the inline parser.
enum TextMarkDelimiter {
    static let bold = "**"
    static let italic = "*"
    static let boldItalic = "***"
    static let strike = "~~"
    static let inlineCode = "`"
    static let linkOpen = "["
    static let linkMiddle = "]("
    static let linkClose = ")"
}

/// Rebuilds delimiter-literal Markdown text (`"**bold**"`, `` "`code`" ``,
/// `"[label](url)"`, …) from a clean `TextContent.plainText` plus the
/// `TextMark`s that describe its inline formatting. Used by
/// `MarkdownExporter.markdownLine(for:marks:numberedListNumber:)`
/// (`tasks/NO-005.md` §8 Phase 5, AC6) to reconstruct each item's
/// delimiter-literal Markdown line directly from `TextContent`/`TextMark`.
enum TextMarkdownReconstruction {
    /// Wraps each of `marks`' UTF-16 range of `plainText` back in its
    /// Markdown delimiter. Returns `plainText` unchanged when `marks` is
    /// empty — the "freshly typed, no marks recorded yet" case, whose
    /// `plainText` already keeps any delimiters the user literally typed
    /// and needs no reconstruction.
    static func markdownText(plainText: String, marks: [TextMark]) -> String {
        guard !marks.isEmpty else { return plainText }

        let utf16Count = plainText.utf16.count
        let boundaries = self.boundaries(for: marks, utf16Count: utf16Count)
        guard !boundaries.isEmpty else { return plainText }

        var result = ""
        var cursor = plainText.startIndex

        for boundary in boundaries {
            let boundaryIndex = String.Index(utf16Offset: boundary.offset, in: plainText)
            if boundaryIndex > cursor {
                result += plainText[cursor..<boundaryIndex]
                cursor = boundaryIndex
            }
            result += boundary.text
        }
        if cursor < plainText.endIndex {
            result += plainText[cursor...]
        }

        return result
    }

    /// One delimiter insertion point: `text` (an opening or closing
    /// delimiter) gets spliced into `plainText` at `offset` with no
    /// characters consumed.
    private struct Boundary {
        let offset: Int
        let isOpen: Bool
        /// Nesting tie-breaker for boundaries sharing the same `offset`:
        /// on open, larger spans (outer marks) sort first so they wrap
        /// smaller ones; on close, smaller spans (inner marks) sort first
        /// so they close before their enclosing mark does. Nothing emits
        /// overlapping/nested marks today, but this keeps nesting correct
        /// in case that changes.
        let spanLength: Int
        let text: String
    }

    /// Builds and orders every mark's open/close `Boundary`, dropping any
    /// mark whose offsets don't fall within `plainText` (defensive against
    /// stale/malformed `TextMark` rows rather than crashing or corrupting
    /// the export).
    private static func boundaries(for marks: [TextMark], utf16Count: Int) -> [Boundary] {
        var boundaries: [Boundary] = []
        for mark in marks {
            guard mark.startOffset >= 0, mark.endOffset <= utf16Count, mark.startOffset < mark.endOffset else {
                continue
            }
            let (open, close) = delimiters(for: mark)
            guard !open.isEmpty || !close.isEmpty else { continue }

            let length = mark.endOffset - mark.startOffset
            boundaries.append(Boundary(offset: mark.startOffset, isOpen: true, spanLength: length, text: open))
            boundaries.append(Boundary(offset: mark.endOffset, isOpen: false, spanLength: length, text: close))
        }

        return boundaries.sorted { lhs, rhs in
            if lhs.offset != rhs.offset { return lhs.offset < rhs.offset }
            // At the same offset: closes before opens, so two adjacent,
            // non-overlapping marks (e.g. "**a** **b**") stay separate
            // instead of merging into "**a**b**" order. Among boundaries
            // going the same direction, order by `spanLength` per this
            // struct's nesting tie-breaker doc comment.
            if lhs.isOpen != rhs.isOpen { return !lhs.isOpen }
            return lhs.isOpen ? lhs.spanLength > rhs.spanLength : lhs.spanLength < rhs.spanLength
        }
    }

    /// The Markdown delimiter pair for one `TextMark`. A `link` mark wraps
    /// its range in `[` … `](url)` using `valueText` as the URL; falls back
    /// to no wrapping (both empty) for an unrecognized `markType` so this
    /// never invents delimiters for formatting this build doesn't know
    /// about.
    private static func delimiters(for mark: TextMark) -> (open: String, close: String) {
        switch mark.markType {
        case TextMarkKind.bold: return (TextMarkDelimiter.bold, TextMarkDelimiter.bold)
        case TextMarkKind.italic: return (TextMarkDelimiter.italic, TextMarkDelimiter.italic)
        case TextMarkKind.strike: return (TextMarkDelimiter.strike, TextMarkDelimiter.strike)
        case TextMarkKind.inlineCode: return (TextMarkDelimiter.inlineCode, TextMarkDelimiter.inlineCode)
        case TextMarkKind.link: return (TextMarkDelimiter.linkOpen,
                TextMarkDelimiter.linkMiddle + (mark.valueText ?? "") + TextMarkDelimiter.linkClose)
        default: return ("", "")
        }
    }
}
