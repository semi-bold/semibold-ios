import Foundation

@Observable
@MainActor
final class CrossBlockSelectionTracker {
    private(set) var anchor: DocumentTextLocation?

    private(set) var current: DocumentTextLocation?

    private(set) var isDragging = false

    /// True while the selection menu is up, so taps on the menu don't cancel the selection it acts on.
    @ObservationIgnored var isMenuVisible = false

    /// Menu paging (the chevron) dismisses and re-presents the menu, so taps stay ignored briefly after any visibility change.
    @ObservationIgnored var menuTapGraceUntil = Date.distantPast

    var ignoresCancelTaps: Bool { isMenuVisible || Date() < menuTapGraceUntil }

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

    func replaceRange(with range: CrossBlockSelectionRange, order: BlockOrder) {
        var backward = false
        if let anchor, let current, let forward = order.isOrdered(anchor, atOrBefore: current) {
            backward = !forward
        }
        anchor = backward ? range.end : range.start
        current = backward ? range.start : range.end
    }

    /// Keeps the opposite end of the range fixed and lets `extendSelection` move the grabbed one.
    func beginHandleDrag(_ handle: SelectionHandle, order: BlockOrder) {
        guard let range = range(order: order) else { return }
        switch handle {
        case .start:
            anchor = range.end
            current = range.start
        case .end:
            anchor = range.start
            current = range.end
        }
        isDragging = true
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
