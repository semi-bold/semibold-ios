import Foundation

extension InlineFormatToggle {
    /// Single-block link toggle. A selection touching an existing link unwraps it (text kept, URL dropped);
    /// otherwise the trimmed selection becomes `[text]()` and stays selected. A caret inserts `[]()` with the caret inside `[]`.
    /// Offsets are UTF-16. Results that would break neighboring spans are rejected and the text is returned unchanged.
    static func toggleLink(in text: String, range: NSRange) -> InlineFormatResult {
        let units = Array(text.utf16)
        let length = units.count
        let location = min(max(range.location, 0), length)
        let clamped = NSRange(location: location, length: min(max(NSMaxRange(range), location), length) - location)
        let unchanged = InlineFormatResult(text: text, selection: clamped)

        let spans = InlineMarkdownParser.parse(text)
        let links = allLinks(in: text, spans: spans)
        let codeSpans = spans.filter { $0.kind == .inlineCode }

        if clamped.length == 0 {
            let caret = clamped.location
            if codeSpans.contains(where: { $0.contentRange.location <= caret && caret <= NSMaxRange($0.contentRange) }) { return unchanged }
            let empty = Array("[]()".utf16)
            if caret >= 1, caret + 3 <= length, units[caret - 1] == empty[0], Array(units[caret..<(caret + 3)]) == Array(empty[1...]) {
                var out = units
                out.removeSubrange((caret - 1)..<(caret + 3))
                return InlineFormatResult(text: String(decoding: out, as: UTF16.self), selection: NSRange(location: caret - 1, length: 0))
            }
            if let link = links.first(where: { $0.contentRange.location <= caret && caret <= NSMaxRange($0.contentRange) }) {
                return unwrapLinks([link], units: units, target: clamped, fallback: clamped)
            }
            if links.contains(where: { linkFullRange($0).location < caret && caret < NSMaxRange(linkFullRange($0)) }) { return unchanged }
            var out = units
            out.insert(contentsOf: empty, at: caret)
            let newText = String(decoding: out, as: UTF16.self)
            let newSpans = InlineMarkdownParser.parse(newText)
            guard allLinks(in: newText, spans: newSpans).count == links.count, nonLinkKinds(newSpans) == nonLinkKinds(spans) else { return unchanged }
            return InlineFormatResult(text: newText, selection: NSRange(location: caret + 1, length: 0))
        }

        let target = trimmingLinkTarget(clamped, units: units, spans: spans)
        guard target.length > 0 else { return unchanged }
        if codeSpans.contains(where: { NSIntersectionRange(linkFullRange($0), target).length > 0 }) { return unchanged }

        let touched = links.filter { NSIntersectionRange(linkFullRange($0), target).length > 0 }
        if !touched.isEmpty { return unwrapLinks(touched, units: units, target: target, fallback: clamped) }

        let selected = units[target.location..<NSMaxRange(target)]
        if selected.contains(UInt16(UInt8(ascii: "["))) || selected.contains(UInt16(UInt8(ascii: "]"))) { return unchanged }

        var out = units
        out.insert(contentsOf: Array("](".utf16) + [UInt16(UInt8(ascii: ")"))], at: NSMaxRange(target))
        out.insert(UInt16(UInt8(ascii: "[")), at: target.location)
        let newText = String(decoding: out, as: UTF16.self)
        let selection = NSRange(location: target.location + 1, length: target.length)

        let newSpans = InlineMarkdownParser.parse(newText)
        let newLinks = allLinks(in: newText, spans: newSpans)
        let wrapped = newLinks.contains { $0.contentRange == selection }
        guard wrapped, newLinks.count == links.count + 1, nonLinkKinds(newSpans) == nonLinkKinds(spans) else { return unchanged }
        return InlineFormatResult(text: newText, selection: selection)
    }

    private static func unwrapLinks(_ links: [InlineMarkdownSpan], units: [UInt16], target: NSRange, fallback: NSRange) -> InlineFormatResult {
        var deletes = Set<Int>()
        var low = target.location
        var high = NSMaxRange(target)
        for link in links {
            for delimiter in [link.openingDelimiterRange, link.closingDelimiterRange] {
                deletes.formUnion(delimiter.location..<NSMaxRange(delimiter))
            }
            if links.count == 1, link.contentRange.location <= target.location, NSMaxRange(target) <= NSMaxRange(link.contentRange) { continue }
            low = min(low, link.contentRange.location)
            high = max(high, NSMaxRange(link.contentRange))
        }
        var out: [UInt16] = []
        var newIndex = [Int?](repeating: nil, count: units.count)
        for (index, unit) in units.enumerated() where !deletes.contains(index) {
            newIndex[index] = out.count
            out.append(unit)
        }
        let newText = String(decoding: out, as: UTF16.self)

        let original = InlineMarkdownParser.parse(String(decoding: units, as: UTF16.self))
        let newSpans = InlineMarkdownParser.parse(newText)
        let remaining = allLinks(in: String(decoding: units, as: UTF16.self), spans: original).count - links.count
        guard allLinks(in: newText, spans: newSpans).count == remaining, nonLinkKinds(newSpans) == nonLinkKinds(original) else {
            return InlineFormatResult(text: String(decoding: units, as: UTF16.self), selection: fallback)
        }

        if fallback.length == 0 {
            let caret = fallback.location - deletes.filter { $0 < fallback.location }.count
            return InlineFormatResult(text: newText, selection: NSRange(location: caret, length: 0))
        }
        let kept = (low..<high).compactMap { newIndex[$0] }
        guard let first = kept.first, let last = kept.last else { return InlineFormatResult(text: newText, selection: NSRange(location: 0, length: 0)) }
        return InlineFormatResult(text: newText, selection: NSRange(location: first, length: last - first + 1))
    }

    /// Top-level links plus links inside emphasis (the parser does not nest, so emphasis content is re-parsed).
    private static func allLinks(in text: String, spans: [InlineMarkdownSpan]) -> [InlineMarkdownSpan] {
        let units = Array(text.utf16)
        var links = spans.filter { $0.kind == .link }
        for span in spans where [.bold, .italic, .boldItalic].contains(span.kind) {
            let inner = String(decoding: units[span.contentRange.location..<NSMaxRange(span.contentRange)], as: UTF16.self)
            for link in InlineMarkdownParser.parse(inner) where link.kind == .link {
                func shifted(_ range: NSRange) -> NSRange { NSRange(location: range.location + span.contentRange.location, length: range.length) }
                links.append(InlineMarkdownSpan(
                    kind: .link,
                    contentRange: shifted(link.contentRange),
                    openingDelimiterRange: shifted(link.openingDelimiterRange),
                    closingDelimiterRange: shifted(link.closingDelimiterRange),
                    urlRange: link.urlRange.map(shifted),
                    url: link.url
                ))
            }
        }
        return links.sorted { $0.openingDelimiterRange.location < $1.openingDelimiterRange.location }
    }

    private static func nonLinkKinds(_ spans: [InlineMarkdownSpan]) -> [String] {
        spans.filter { $0.kind != .link }.map { "\($0.kind)" }.sorted()
    }

    private static func linkFullRange(_ span: InlineMarkdownSpan) -> NSRange {
        NSRange(location: span.openingDelimiterRange.location, length: NSMaxRange(span.closingDelimiterRange) - span.openingDelimiterRange.location)
    }

    /// Trims whitespace and emphasis delimiters off both ends so `**b**` selected becomes `**[b]()**`.
    private static func trimmingLinkTarget(_ range: NSRange, units: [UInt16], spans: [InlineMarkdownSpan]) -> NSRange {
        let delimiters = spans.filter { $0.kind != .link && $0.kind != .inlineCode }
            .flatMap { [$0.openingDelimiterRange, $0.closingDelimiterRange] }
        var start = range.location
        var end = NSMaxRange(range)
        var changed = true
        while changed {
            changed = false
            while start < end, InlineMarkdownParser.isWhitespace(units[start]) { start += 1; changed = true }
            while end > start, InlineMarkdownParser.isWhitespace(units[end - 1]) { end -= 1; changed = true }
            while start < end, let hit = delimiters.first(where: { NSLocationInRange(start, $0) }) { start = min(NSMaxRange(hit), end); changed = true }
            while end > start, let hit = delimiters.first(where: { NSLocationInRange(end - 1, $0) }) { end = max(hit.location, start); changed = true }
        }
        return NSRange(location: start, length: end - start)
    }
}
