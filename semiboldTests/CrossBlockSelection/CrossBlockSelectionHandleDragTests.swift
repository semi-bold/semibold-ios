import Testing
import UIKit

@testable import semibold

@MainActor
struct CrossBlockSelectionHandleDragTests {
    private let order = BlockOrder(blockIds: ["a", "b", "c"])

    private func loc(_ block: String, _ offset: Int) -> DocumentTextLocation {
        DocumentTextLocation(blockId: block, offset: offset)
    }

    private func tracker(anchor: DocumentTextLocation, current: DocumentTextLocation) -> CrossBlockSelectionTracker {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: anchor)
        tracker.extendSelection(to: current)
        tracker.endSelection()
        return tracker
    }

    @Test("dragging the end handle keeps the range start fixed")
    func endHandleFixesStart() {
        let tracker = tracker(anchor: loc("a", 1), current: loc("b", 4))
        tracker.beginHandleDrag(.end, order: order)
        tracker.extendSelection(to: loc("c", 2))

        #expect(tracker.range(order: order) == CrossBlockSelectionRange(start: loc("a", 1), end: loc("c", 2)))
        #expect(tracker.isDragging)
    }

    @Test("dragging the start handle keeps the range end fixed")
    func startHandleFixesEnd() {
        let tracker = tracker(anchor: loc("a", 0), current: loc("c", 5))
        tracker.beginHandleDrag(.start, order: order)
        tracker.extendSelection(to: loc("b", 3))

        #expect(tracker.range(order: order) == CrossBlockSelectionRange(start: loc("b", 3), end: loc("c", 5)))
    }

    @Test("a backward drag selection (anchor after current) maps handles by document position, not by anchor")
    func backwardSelectionHandles() {
        let tracker = tracker(anchor: loc("c", 5), current: loc("a", 1))
        tracker.beginHandleDrag(.end, order: order)
        #expect(tracker.anchor == loc("a", 1))
        tracker.extendSelection(to: loc("b", 2))

        #expect(tracker.range(order: order) == CrossBlockSelectionRange(start: loc("a", 1), end: loc("b", 2)))
    }

    @Test("dragging a handle past the fixed end flips the range instead of collapsing it")
    func dragPastFixedEnd() {
        let tracker = tracker(anchor: loc("a", 0), current: loc("b", 3))
        tracker.beginHandleDrag(.end, order: order)
        tracker.extendSelection(to: loc("a", 0))
        tracker.extendSelection(to: loc("c", 1))
        tracker.endSelection()
        tracker.beginHandleDrag(.start, order: order)
        tracker.extendSelection(to: loc("c", 4))

        #expect(tracker.range(order: order) == CrossBlockSelectionRange(start: loc("c", 1), end: loc("c", 4)))
    }

    @Test("handle drag without a selection is a no-op")
    func noSelection() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginHandleDrag(.start, order: order)
        #expect(!tracker.isActive)
        #expect(!tracker.isDragging)
    }

    // MARK: - Native handle

    private let startCaret = CGRect(x: 20, y: 100, width: 2, height: 20)
    private let endCaret = CGRect(x: 200, y: 140, width: 2, height: 20)
    private let selected = NSRange(location: 3, length: 9)

    private func begin(at point: CGPoint, range: NSRange? = nil) -> NativeSelectionHandleDrag? {
        NativeSelectionHandleDrag.begin(
            touch: point, blockId: "a", selectedRange: range ?? selected,
            startCaret: startCaret, endCaret: endCaret, touchTarget: AppTheme.SelectionHandleMetrics.touchTarget
        )
    }

    @Test("touching the start handle fixes the selection's end")
    func nativeStartHandle() {
        #expect(begin(at: CGPoint(x: 21, y: 98))?.fixedOffset == 12)
        #expect(begin(at: CGPoint(x: 21, y: 98))?.anchor == loc("a", 12))
    }

    @Test("touching the end handle fixes the selection's start")
    func nativeEndHandle() {
        #expect(begin(at: CGPoint(x: 201, y: 162))?.fixedOffset == 3)
    }

    @Test("a touch away from both handles is not a handle drag")
    func nativeMiss() {
        #expect(begin(at: CGPoint(x: 100, y: 130)) == nil)
    }

    @Test("a collapsed native selection has no handles")
    func nativeCollapsed() {
        #expect(begin(at: CGPoint(x: 21, y: 98), range: NSRange(location: 3, length: 0)) == nil)
    }

    @Test("when both handles are in reach the nearer one wins")
    func nativeNearer() {
        let result = NativeSelectionHandleDrag.begin(
            touch: CGPoint(x: 31, y: 119), blockId: "a", selectedRange: NSRange(location: 0, length: 4),
            startCaret: CGRect(x: 20, y: 100, width: 2, height: 20),
            endCaret: CGRect(x: 40, y: 100, width: 2, height: 20),
            touchTarget: AppTheme.SelectionHandleMetrics.touchTarget
        )
        #expect(result?.fixedOffset == 0)
    }

    @Test("the switch to an app selection happens only once the finger leaves the block vertically")
    func leavingBlock() {
        let frame = CGRect(x: 0, y: 100, width: 300, height: 80)
        #expect(!NativeSelectionHandleDrag.hasLeftBlock(touch: CGPoint(x: 500, y: 140), blockFrame: frame))
        #expect(!NativeSelectionHandleDrag.hasLeftBlock(touch: CGPoint(x: 10, y: 180), blockFrame: frame))
        #expect(NativeSelectionHandleDrag.hasLeftBlock(touch: CGPoint(x: 10, y: 181), blockFrame: frame))
        #expect(NativeSelectionHandleDrag.hasLeftBlock(touch: CGPoint(x: 10, y: 99), blockFrame: frame))
    }

    @Test("a native switch anchors at the fixed end and extends into the next block, forward or backward")
    func nativeSwitchRange() {
        let tracker = CrossBlockSelectionTracker()
        let forward = begin(at: CGPoint(x: 201, y: 162))!
        tracker.beginSelection(at: forward.anchor)
        tracker.extendSelection(to: loc("b", 2))
        #expect(tracker.range(order: order) == CrossBlockSelectionRange(start: loc("a", 3), end: loc("b", 2)))

        let backward = begin(at: CGPoint(x: 21, y: 98))!
        let up = CrossBlockSelectionTracker()
        up.beginSelection(at: backward.anchor)
        up.extendSelection(to: loc("a", 0))
        #expect(up.range(order: order) == CrossBlockSelectionRange(start: loc("a", 0), end: loc("a", 12)))
    }

    @Test("leaving the block switches only if the native handle already moved the selection")
    func switchRequiresSelectionChange() {
        let frame = CGRect(x: 0, y: 100, width: 300, height: 80)
        #expect(!NativeSelectionHandleDrag.shouldSwitch(touch: CGPoint(x: 10, y: 300), blockFrame: frame, selectionChanged: false))
        #expect(NativeSelectionHandleDrag.shouldSwitch(touch: CGPoint(x: 10, y: 300), blockFrame: frame, selectionChanged: true))
        #expect(!NativeSelectionHandleDrag.shouldSwitch(touch: CGPoint(x: 10, y: 140), blockFrame: frame, selectionChanged: true))
    }

    // MARK: - Drag lifecycle

    private func coordinator() -> CrossBlockSelectionOverlay.Coordinator {
        let overlay = CrossBlockSelectionOverlay(
            tracker: CrossBlockSelectionTracker(), blockOrder: order,
            onSelectionBegan: {}, onCaretRequested: { _, _ in }, onMenuItem: { _, _ in }
        )
        return CrossBlockSelectionOverlay.Coordinator(overlay)
    }

    @Test("abortDrag restores scrolling, and a second drag start never records the disabled state")
    func abortRestoresScrolling() {
        let coordinator = coordinator()
        let scrollView = UIScrollView()
        coordinator.attachedScrollView = scrollView

        coordinator.beginAppDrag { nil }
        coordinator.beginAppDrag { nil }
        #expect(!scrollView.isScrollEnabled)

        coordinator.abortDrag()
        #expect(scrollView.isScrollEnabled)
        coordinator.abortDrag()
        #expect(scrollView.isScrollEnabled)
        #expect(!coordinator.isDraggingSelection)
    }

    @Test("abortDrag leaves a scroll view that was already disabled disabled")
    func abortKeepsPriorDisabled() {
        let coordinator = coordinator()
        let scrollView = UIScrollView()
        scrollView.isScrollEnabled = false
        coordinator.attachedScrollView = scrollView

        coordinator.beginAppDrag { nil }
        coordinator.abortDrag()
        #expect(!scrollView.isScrollEnabled)
    }

    @Test("the hit test picks the nearer handle when two targets overlap")
    func overlappingHandles() {
        let layer = HandleHitTestingView()
        let first = SelectionHandleView(), second = SelectionHandleView()
        first.center = CGPoint(x: 100, y: 100)
        second.center = CGPoint(x: 110, y: 100)
        layer.handles = [first, second]
        layer.addSubview(first)
        layer.addSubview(second)

        #expect(layer.hitTest(CGPoint(x: 101, y: 100), with: nil) === first)
        #expect(layer.hitTest(CGPoint(x: 109, y: 100), with: nil) === second)
        #expect(layer.hitTest(CGPoint(x: 400, y: 400), with: nil) == nil)
    }
}
