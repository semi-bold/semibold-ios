import CoreGraphics
import Foundation

enum SelectionHandle: Equatable {
    case start
    case end
}

/// A drag that began on one of the focused block's native selection handles.
///
/// The end knob hangs below its text view, so the touch usually lands on the next block and never reaches UIKit's own handle;
/// the app drives the drag instead, from the first movement.
struct NativeSelectionHandleDrag: Equatable {
    let blockId: String
    let fixedOffset: Int
    /// The dragged end's caret center, so the drag tracks the caret rather than the finger sitting on the knob.
    let grabbedCaret: CGPoint

    /// The native selection is always ordered, so the dragged handle's opposite end stays fixed even if the drag crosses over it.
    static func begin(
        touch: CGPoint,
        blockId: String,
        selectedRange: NSRange,
        startCaret: CGRect,
        endCaret: CGRect,
        touchTarget: CGFloat
    ) -> NativeSelectionHandleDrag? {
        guard selectedRange.length > 0 else { return nil }
        let startDistance = distance(from: touch, to: startCaret, handle: .start, touchTarget: touchTarget)
        let endDistance = distance(from: touch, to: endCaret, handle: .end, touchTarget: touchTarget)
        let fixingEnd = NativeSelectionHandleDrag(
            blockId: blockId, fixedOffset: selectedRange.location + selectedRange.length,
            grabbedCaret: CGPoint(x: startCaret.midX, y: startCaret.midY)
        )
        let fixingStart = NativeSelectionHandleDrag(
            blockId: blockId, fixedOffset: selectedRange.location,
            grabbedCaret: CGPoint(x: endCaret.midX, y: endCaret.midY)
        )
        switch (startDistance, endDistance) {
        case (nil, nil):
            return nil
        case let (start?, end?):
            return start <= end ? fixingEnd : fixingStart
        case (_?, nil):
            return fixingEnd
        case (nil, _?):
            return fixingStart
        }
    }

    var anchor: DocumentTextLocation {
        DocumentTextLocation(blockId: blockId, offset: fixedOffset)
    }

    /// A drag that ended inside its own block hands the range back to the text view, so focus and the keyboard never move.
    func nativeRange(for range: CrossBlockSelectionRange) -> NSRange? {
        guard range.start.blockId == blockId, range.end.blockId == blockId, !range.isCollapsed else { return nil }
        let lower = min(range.start.offset, range.end.offset)
        return NSRange(location: lower, length: abs(range.end.offset - range.start.offset))
    }

    // The start knob hangs above its caret and the end knob below it.
    private static func distance(from touch: CGPoint, to caret: CGRect, handle: SelectionHandle, touchTarget: CGFloat) -> CGFloat? {
        let knobCenter = CGPoint(x: caret.midX, y: handle == .start ? caret.minY : caret.maxY)
        let half = touchTarget / 2
        guard abs(touch.x - knobCenter.x) <= half, abs(touch.y - knobCenter.y) <= half else { return nil }
        return hypot(touch.x - knobCenter.x, touch.y - knobCenter.y)
    }
}
