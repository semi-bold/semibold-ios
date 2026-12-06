import Foundation

@Observable
@MainActor
final class CrossBlockSelectionTracker {
    private(set) var anchor: DocumentTextLocation?

    private(set) var current: DocumentTextLocation?

    private(set) var isDragging = false

    var isActive: Bool { anchor != nil }

    func beginSelection(at location: DocumentTextLocation) {
        anchor = location
        current = location
        isDragging = true
    }

    func extendSelection(to location: DocumentTextLocation) {
        guard isActive else { return }
        current = location
    }

    func endSelection() {
        isDragging = false
    }

    func cancel() {
        anchor = nil
        current = nil
        isDragging = false
    }

    func range(order: BlockOrder) -> CrossBlockSelectionRange? {
        guard let anchor, let current else { return nil }
        return CrossBlockSelectionRange.make(anchor: anchor, current: current, order: order)
    }
}
