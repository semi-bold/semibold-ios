import UIKit

struct BlockSelectionHighlight {
    let blockId: String
    let rects: [CGRect]
}

enum CrossBlockSelectionHighlightGeometry {
    static func highlights(
        for range: CrossBlockSelectionRange,
        order: BlockOrder,
        candidates: [(blockId: String, textView: UITextView)],
        in coordinateSpace: UIView
    ) -> [BlockSelectionHighlight] {
        candidates.compactMap { candidate in
            let textLength = candidate.textView.text?.utf16.count ?? 0
            guard
                let selected = range.selectedRange(blockId: candidate.blockId, textLength: textLength, order: order),
                selected.length > 0
            else { return nil }

            let rects = selectionRects(for: selected, in: candidate.textView, convertedTo: coordinateSpace)
            guard !rects.isEmpty else { return nil }
            return BlockSelectionHighlight(blockId: candidate.blockId, rects: rects)
        }
    }

    private static func selectionRects(
        for range: NSRange,
        in textView: UITextView,
        convertedTo coordinateSpace: UIView
    ) -> [CGRect] {
        guard
            let start = textView.position(from: textView.beginningOfDocument, offset: range.location),
            let end = textView.position(from: textView.beginningOfDocument, offset: range.location + range.length),
            let textRange = textView.textRange(from: start, to: end)
        else { return [] }

        return textView.selectionRects(for: textRange).map {
            textView.convert($0.rect, to: coordinateSpace)
        }
    }
}
