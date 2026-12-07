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

enum InlineFormatMode: Equatable {
    case wrap, unwrap
}

enum InlineFormatToggle {
    /// All offsets are UTF-16, matching `UITextView.selectedRange` and `InlineMarkdownParser`.
    /// The only entry point that acts on a caret (zero-length range).
    static func toggle(_ kind: InlineFormatKind, in text: String, range: NSRange) -> InlineFormatResult {
        let units = Array(text.utf16)
        let clamped = clamp(range, length: units.count)
        if clamped.length == 0 {
            return toggleAtCaret(kind, in: text, units: units, caret: clamped)
        }
        let mode: InlineFormatMode = isFullyFormatted(kind, in: text, range: clamped) ? .unwrap : .wrap
        return apply(kind, in: text, range: clamped, mode: mode)
    }

    /// True when every non-whitespace character of the selection already carries `kind`.
    static func isFullyFormatted(_ kind: InlineFormatKind, in text: String, range: NSRange) -> Bool {
        let units = Array(text.utf16)
        let spans = matchingSpans(kind, in: text)
        let target = normalizedTarget(clamp(range, length: units.count), in: units, spans: spans)
        guard target.length > 0 else { return false }
        let counts = coverage(kind, spans: spans, units: units, range: target)
        return counts.unformatted == 0 && counts.formatted > 0
    }

    /// Forces `mode` on a non-empty selection; an empty or whitespace-only range is returned unchanged.
    static func apply(_ kind: InlineFormatKind, in text: String, range: NSRange, mode: InlineFormatMode) -> InlineFormatResult {
        let units = Array(text.utf16)
        let clamped = clamp(range, length: units.count)
        let spans = matchingSpans(kind, in: text)
        let target = normalizedTarget(clamped, in: units, spans: spans)
        guard target.length > 0 else { return InlineFormatResult(text: text, selection: clamped) }

        if mode == .wrap, kind != .inlineCode,
           InlineMarkdownParser.parse(text).contains(where: { $0.kind == .inlineCode && contains($0.contentRange, target) }) {
            return InlineFormatResult(text: text, selection: clamped)
        }

        let allSpans = InlineMarkdownParser.parse(text)
        let strategies: [(inout EditPlan) -> Void]
        switch mode {
        case .unwrap:
            strategies = [{ planUnwrap(kind, spans: spans, target: target, units: units, into: &$0) }]
        case .wrap:
            strategies = [false, true].map { convertOpposites in
                { planWrap(kind, spans: spans, allSpans: allSpans, target: target, units: units, convertOpposites: convertOpposites, into: &$0) }
            }
        }
        for strategy in strategies {
            var plan = EditPlan()
            strategy(&plan)
            let result = plan.apply(to: units, selecting: target, fallback: clamped)
            if isValid(result, kind: kind, mode: mode, original: allSpans, originalUnits: units, target: target) { return result }
        }
        return InlineFormatResult(text: text, selection: clamped)
    }

    /// Re-parses the result: spans away from the selection must survive, and the selection must end up fully (wrap) or not at all (unwrap) formatted.
    private static func isValid(
        _ result: InlineFormatResult,
        kind: InlineFormatKind,
        mode: InlineFormatMode,
        original: [InlineMarkdownSpan],
        originalUnits: [UInt16],
        target: NSRange
    ) -> Bool {
        let newUnits = Array(result.text.utf16)
        let newSpans = InlineMarkdownParser.parse(result.text)
        func signature(_ span: InlineMarkdownSpan, _ units: [UInt16]) -> String {
            let content = units[span.contentRange.location..<NSMaxRange(span.contentRange)]
            return "\(span.kind)|" + String(decoding: content, as: UTF16.self)
        }
        var available = newSpans.map { signature($0, newUnits) }
        for span in original {
            let full = fullRange(span)
            if full.location <= NSMaxRange(target), NSMaxRange(full) >= target.location { continue }
            guard let index = available.firstIndex(of: signature(span, originalUnits)) else { return false }
            available.remove(at: index)
        }
        if mode == .wrap {
            let opposite: InlineMarkdownSpan.Kind? = kind == .bold ? .italic : (kind == .italic ? .bold : nil)
            for span in original where span.kind == opposite && contains(target, fullRange(span)) {
                let content = signature(span, originalUnits).drop { $0 != "|" }
                let survives = newSpans.contains { ($0.kind == span.kind || $0.kind == .boldItalic) && signature($0, newUnits).drop { $0 != "|" } == content }
                if !survives { return false }
            }
        }
        let coverage = coverage(kind, spans: newSpans.filter { kind.matches($0.kind) }, units: newUnits, range: result.selection)
        return mode == .wrap ? coverage.unformatted == 0 && coverage.formatted > 0 : coverage.formatted == 0
    }

    private static func coverage(
        _ kind: InlineFormatKind,
        spans: [InlineMarkdownSpan],
        units: [UInt16],
        range: NSRange
    ) -> (formatted: Int, unformatted: Int) {
        let delimiters = spans.flatMap { [$0.openingDelimiterRange, $0.closingDelimiterRange] }
        var formatted = 0
        var unformatted = 0
        for index in range.location..<NSMaxRange(range) {
            if InlineMarkdownParser.isWhitespace(units[index]) || delimiters.contains(where: { NSLocationInRange(index, $0) }) { continue }
            if spans.contains(where: { NSLocationInRange(index, $0.contentRange) }) { formatted += 1 } else { unformatted += 1 }
        }
        return (formatted, unformatted)
    }

    // MARK: - Caret

    private static func toggleAtCaret(_ kind: InlineFormatKind, in text: String, units: [UInt16], caret: NSRange) -> InlineFormatResult {
        let delimiter = Array(kind.delimiter.utf16)
        let at = caret.location
        let unchanged = InlineFormatResult(text: text, selection: caret)

        if kind != .inlineCode,
           InlineMarkdownParser.parse(text).contains(where: { $0.kind == .inlineCode && $0.contentRange.location <= at && at <= NSMaxRange($0.contentRange) }) {
            return unchanged
        }

        let star = UInt16(UInt8(ascii: "*"))
        if at >= delimiter.count, at + delimiter.count <= units.count,
           Array(units[(at - delimiter.count)..<at]) == delimiter,
           Array(units[at..<(at + delimiter.count)]) == delimiter {
            let starsBefore = kind != .inlineCode && at > delimiter.count && units[at - delimiter.count - 1] == star
            let starsAfter = kind != .inlineCode && at + delimiter.count < units.count && units[at + delimiter.count] == star
            if !starsBefore, !starsAfter {
                var result = units
                result.removeSubrange(at..<(at + delimiter.count))
                result.removeSubrange((at - delimiter.count)..<at)
                return InlineFormatResult(
                    text: String(decoding: result, as: UTF16.self),
                    selection: NSRange(location: at - delimiter.count, length: 0)
                )
            }
        }

        var result = units
        result.insert(contentsOf: delimiter + delimiter, at: at)
        return InlineFormatResult(
            text: String(decoding: result, as: UTF16.self),
            selection: NSRange(location: at + delimiter.count, length: 0)
        )
    }

    // MARK: - Planning

    private struct EditPlan {
        var deletes = Set<Int>()
        var inserts: [Int: [UInt16]] = [:]

        mutating func delete(_ range: NSRange) {
            for index in range.location..<NSMaxRange(range) { deletes.insert(index) }
        }

        mutating func insert(_ units: [UInt16], before index: Int) {
            inserts[index, default: []] += units
        }

        func apply(to units: [UInt16], selecting target: NSRange, fallback: NSRange) -> InlineFormatResult {
            var out: [UInt16] = []
            var newIndex = [Int?](repeating: nil, count: units.count)
            for index in 0...units.count {
                if let added = inserts[index] { out += added }
                guard index < units.count, !deletes.contains(index) else { continue }
                newIndex[index] = out.count
                out.append(units[index])
            }
            let kept = Array(target.location..<NSMaxRange(target)).filter { newIndex[$0] != nil }
            guard let first = kept.first, let last = kept.last, let from = newIndex[first], let to = newIndex[last] else {
                return InlineFormatResult(text: String(decoding: out, as: UTF16.self), selection: fallback)
            }
            return InlineFormatResult(
                text: String(decoding: out, as: UTF16.self),
                selection: NSRange(location: from, length: to - from + 1)
            )
        }
    }

    private static func planUnwrap(_ kind: InlineFormatKind, spans: [InlineMarkdownSpan], target: NSRange, units: [UInt16], into plan: inout EditPlan) {
        for span in spans {
            let sub = NSIntersectionRange(span.contentRange, target)
            guard sub.length > 0 else { continue }
            let full = Array(units[span.openingDelimiterRange.location..<NSMaxRange(span.openingDelimiterRange)])
            let remainder = remainingDelimiter(afterRemoving: kind, from: span.kind)
            let content = span.contentRange

            var leftEnd = sub.location
            while leftEnd > content.location, InlineMarkdownParser.isWhitespace(units[leftEnd - 1]) { leftEnd -= 1 }
            if leftEnd == content.location {
                plan.delete(span.openingDelimiterRange)
            } else {
                plan.insert(full, before: leftEnd)
            }
            plan.insert(remainder, before: sub.location)

            var rightStart = NSMaxRange(sub)
            while rightStart < NSMaxRange(content), InlineMarkdownParser.isWhitespace(units[rightStart]) { rightStart += 1 }
            plan.insert(remainder, before: NSMaxRange(sub))
            if rightStart == NSMaxRange(content) {
                plan.delete(span.closingDelimiterRange)
            } else {
                plan.insert(full, before: rightStart)
            }
        }
    }

    private static func planWrap(
        _ kind: InlineFormatKind,
        spans: [InlineMarkdownSpan],
        allSpans: [InlineMarkdownSpan],
        target: NSRange,
        units: [UInt16],
        convertOpposites: Bool,
        into plan: inout EditPlan
    ) {
        let delimiter = Array(kind.delimiter.utf16)
        // `***x***` already carries bold and italic; it stays untouched and the text around it is wrapped separately.
        var barriers = spans.filter { $0.kind == .boldItalic }.map(fullRange).filter { NSIntersectionRange($0, target).length > 0 }
        if convertOpposites {
            // An opposite-kind span inside the selection becomes bold-italic in place; the text around it is wrapped separately.
            let opposite: InlineMarkdownSpan.Kind? = kind == .bold ? .italic : (kind == .italic ? .bold : nil)
            for span in allSpans where span.kind == opposite && contains(target, fullRange(span)) {
                let full = fullRange(span)
                plan.insert(delimiter, before: full.location)
                plan.insert(delimiter, before: NSMaxRange(full))
                barriers.append(full)
            }
        }
        let plain = spans.filter { $0.kind != .boldItalic }

        var segments: [NSRange] = []
        var cursor = target.location
        for barrier in barriers.sorted(by: { $0.location < $1.location }) {
            if barrier.location > cursor {
                segments.append(NSRange(location: cursor, length: min(barrier.location, NSMaxRange(target)) - cursor))
            }
            cursor = max(cursor, NSMaxRange(barrier))
        }
        if cursor < NSMaxRange(target) {
            segments.append(NSRange(location: cursor, length: NSMaxRange(target) - cursor))
        }

        for segment in segments.map({ trimmingWhitespace($0, in: units) }) where segment.length > 0 {
            var start = segment.location
            var end = NSMaxRange(segment)
            for span in plain {
                let full = fullRange(span)
                guard full.location <= NSMaxRange(segment), NSMaxRange(full) >= segment.location else { continue }
                start = min(start, span.contentRange.location)
                end = max(end, NSMaxRange(span.contentRange))
                plan.delete(span.openingDelimiterRange)
                plan.delete(span.closingDelimiterRange)
            }
            plan.insert(delimiter, before: start)
            plan.insert(delimiter, before: end)
        }
    }

    // MARK: - Helpers

    private static func matchingSpans(_ kind: InlineFormatKind, in text: String) -> [InlineMarkdownSpan] {
        InlineMarkdownParser.parse(text).filter { kind.matches($0.kind) }
    }

    /// What is left of a span's delimiter once `kind` is removed (`***` minus bold is `*`).
    private static func remainingDelimiter(afterRemoving kind: InlineFormatKind, from spanKind: InlineMarkdownSpan.Kind) -> [UInt16] {
        guard spanKind == .boldItalic else { return [] }
        return Array((kind == .bold ? TextMarkDelimiter.italic : TextMarkDelimiter.bold).utf16)
    }

    private static func fullRange(_ span: InlineMarkdownSpan) -> NSRange {
        NSRange(location: span.openingDelimiterRange.location, length: NSMaxRange(span.closingDelimiterRange) - span.openingDelimiterRange.location)
    }

    private static func contains(_ outer: NSRange, _ inner: NSRange) -> Bool {
        outer.location <= inner.location && NSMaxRange(inner) <= NSMaxRange(outer)
    }

    /// Trims whitespace and same-kind delimiter characters off both ends of the selection.
    private static func normalizedTarget(_ range: NSRange, in units: [UInt16], spans: [InlineMarkdownSpan]) -> NSRange {
        let delimiters = spans.flatMap { [$0.openingDelimiterRange, $0.closingDelimiterRange] }
        var target = trimmingWhitespace(range, in: units)
        var changed = true
        while changed, target.length > 0 {
            changed = false
            var start = target.location
            var end = NSMaxRange(target)
            while start < end, let hit = delimiters.first(where: { NSLocationInRange(start, $0) }) { start = min(NSMaxRange(hit), end) }
            while end > start, let hit = delimiters.first(where: { NSLocationInRange(end - 1, $0) }) { end = max(hit.location, start) }
            let trimmed = trimmingWhitespace(NSRange(location: start, length: end - start), in: units)
            changed = trimmed != target
            target = trimmed
        }
        return target
    }

    private static func clamp(_ range: NSRange, length: Int) -> NSRange {
        let location = min(max(range.location, 0), length)
        let end = min(max(NSMaxRange(range), location), length)
        return NSRange(location: location, length: end - location)
    }

    private static func trimmingWhitespace(_ range: NSRange, in units: [UInt16]) -> NSRange {
        var start = range.location
        var end = NSMaxRange(range)
        while start < end, InlineMarkdownParser.isWhitespace(units[start]) { start += 1 }
        while end > start, InlineMarkdownParser.isWhitespace(units[end - 1]) { end -= 1 }
        return NSRange(location: start, length: end - start)
    }
}
