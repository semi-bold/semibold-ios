import Foundation

struct CrossBlockSelectionRange: Equatable {
    let start: DocumentTextLocation
    let end: DocumentTextLocation

    static func make(
        anchor: DocumentTextLocation,
        current: DocumentTextLocation,
        order: BlockOrder
    ) -> CrossBlockSelectionRange? {
        guard let anchorAtOrBeforeCurrent = order.isOrdered(anchor, atOrBefore: current) else { return nil }
        return anchorAtOrBeforeCurrent
            ? CrossBlockSelectionRange(start: anchor, end: current)
            : CrossBlockSelectionRange(start: current, end: anchor)
    }

    var isCollapsed: Bool { start == end }

    func isFullySelected(blockId: String, order: BlockOrder) -> Bool {
        guard
            let blockIndex = order.index(of: blockId),
            let startIndex = order.index(of: start.blockId),
            let endIndex = order.index(of: end.blockId)
        else { return false }
        return blockIndex > startIndex && blockIndex < endIndex
    }

    func isBoundary(blockId: String) -> Bool {
        blockId == start.blockId || blockId == end.blockId
    }

    func selectedRange(blockId: String, textLength: Int, order: BlockOrder) -> NSRange? {
        let clampedLength = max(0, textLength)
        if isFullySelected(blockId: blockId, order: order) {
            return NSRange(location: 0, length: clampedLength)
        }
        guard isBoundary(blockId: blockId) else { return nil }

        if start.blockId == end.blockId {
            let lower = min(start.offset, end.offset).clamped(to: 0...clampedLength)
            let upper = max(start.offset, end.offset).clamped(to: 0...clampedLength)
            return NSRange(location: lower, length: upper - lower)
        }
        if blockId == start.blockId {
            let location = start.offset.clamped(to: 0...clampedLength)
            return NSRange(location: location, length: clampedLength - location)
        }
        let length = end.offset.clamped(to: 0...clampedLength)
        return NSRange(location: 0, length: length)
    }
}

private extension Int {
    func clamped(to range: ClosedRange<Int>) -> Int {
        Swift.min(Swift.max(self, range.lowerBound), range.upperBound)
    }
}
