import Foundation
import Testing

@testable import semibold

@MainActor
struct TextSelectionMenuEmptySelectionTests {
    private let order = BlockOrder(blockIds: ["a", "b", "c"])

    private func location(_ blockId: String, _ offset: Int) -> DocumentTextLocation {
        DocumentTextLocation(blockId: blockId, offset: offset)
    }

    private func resolve(_ tracker: CrossBlockSelectionTracker, native: [String: NSRange] = [:]) -> TextSelectionMenuSelection? {
        TextSelectionMenuSelection.resolve(
            trackerRange: tracker.range(order: order), order: order, nativeSelection: { native[$0] }
        )
    }

    @Test("a drag that ends back at its starting point shows no menu")
    func dragEndingAtStartShowsNoMenu() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("b", 3))
        tracker.extendSelection(to: location("c", 1))
        #expect(resolve(tracker) != nil)
        tracker.extendSelection(to: location("b", 3))
        tracker.endSelection()
        #expect(resolve(tracker) == nil)
    }

    @Test("a drag that never moved off its anchor shows no menu")
    func collapsedDragShowsNoMenu() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("a", 0))
        tracker.extendSelection(to: location("a", 0))
        tracker.endSelection()
        #expect(resolve(tracker) == nil)
    }

    @Test("a cancelled drag selection shows no menu")
    func cancelledDragShowsNoMenu() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("a", 1))
        tracker.extendSelection(to: location("b", 2))
        tracker.cancel()
        #expect(resolve(tracker) == nil)
    }

    @Test("a collapsed drag does not hide a real native selection, but an empty one still shows nothing")
    func collapsedDragFallsBackToNativeOnlyWhenNonEmpty() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("a", 1))
        tracker.extendSelection(to: location("a", 1))
        #expect(resolve(tracker, native: ["b": NSRange(location: 2, length: 0)]) == nil)
        #expect(resolve(tracker, native: ["b": NSRange(location: 2, length: 3)])?.nativeBlockId == "b")
    }

    @Test("a native selection that collapses before the delayed presentation resolves to nothing")
    func nativeSelectionCollapsingBeforePresentation() {
        var native = ["b": NSRange(location: 1, length: 4)]
        let tracker = CrossBlockSelectionTracker()
        #expect(resolve(tracker, native: native) != nil)
        native["b"] = NSRange(location: 5, length: 0)
        #expect(resolve(tracker, native: native) == nil)
    }

    @Test("a drag selection emptied before the delayed presentation resolves to nothing")
    func dragSelectionEmptiedBeforePresentation() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("a", 0))
        tracker.extendSelection(to: location("b", 4))
        #expect(resolve(tracker) != nil)
        tracker.cancel()
        #expect(resolve(tracker) == nil)
    }

    @Test("after cut leaves a caret, re-resolving the menu selection yields nothing")
    func cutLeavingEmptySelectionDoesNotReshowMenu() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: location("a", 1))
        tracker.extendSelection(to: location("b", 2))
        tracker.endSelection()
        tracker.cancel()
        #expect(resolve(tracker, native: ["a": NSRange(location: 1, length: 0)]) == nil)
    }
}
