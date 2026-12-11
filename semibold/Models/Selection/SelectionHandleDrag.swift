import CoreGraphics
import Foundation

enum SelectionHandle: Equatable {
    case start
    case end
}

/// A drag that began on one of the focused block's native selection handles.
struct NativeSelectionHandleDrag: Equatable {
    let blockId: String
    let fixedOffset: Int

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
        switch (startDistance, endDistance) {
        case (nil, nil):
            return nil
        case let (start?, end?):
            return start <= end ? fixingEnd(of: selectedRange, blockId: blockId) : fixingStart(of: selectedRange, blockId: blockId)
        case (_?, nil):
            return fixingEnd(of: selectedRange, blockId: blockId)
        case (nil, _?):
            return fixingStart(of: selectedRange, blockId: blockId)
        }
    }

    /// True once the finger has left the block's text view vertically.
    static func hasLeftBlock(touch: CGPoint, blockFrame: CGRect) -> Bool {
        touch.y < blockFrame.minY || touch.y > blockFrame.maxY
    }

    /// Switches only after the native handle actually moved the selection, so a scroll that merely starts near a knob never does.
    static func shouldSwitch(touch: CGPoint, blockFrame: CGRect, selectionChanged: Bool) -> Bool {
        selectionChanged && hasLeftBlock(touch: touch, blockFrame: blockFrame)
    }

    var anchor: DocumentTextLocation {
        DocumentTextLocation(blockId: blockId, offset: fixedOffset)
    }

    // The start knob hangs above its caret and the end knob below it.
    private static func distance(from touch: CGPoint, to caret: CGRect, handle: SelectionHandle, touchTarget: CGFloat) -> CGFloat? {
        let knobCenter = CGPoint(x: caret.midX, y: handle == .start ? caret.minY : caret.maxY)
        let half = touchTarget / 2
        guard abs(touch.x - knobCenter.x) <= half, abs(touch.y - knobCenter.y) <= half else { return nil }
        return hypot(touch.x - knobCenter.x, touch.y - knobCenter.y)
    }

    private static func fixingEnd(of range: NSRange, blockId: String) -> NativeSelectionHandleDrag {
        NativeSelectionHandleDrag(blockId: blockId, fixedOffset: range.location + range.length)
    }

    private static func fixingStart(of range: NSRange, blockId: String) -> NativeSelectionHandleDrag {
        NativeSelectionHandleDrag(blockId: blockId, fixedOffset: range.location)
    }
}
