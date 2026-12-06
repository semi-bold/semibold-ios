import Testing
import UIKit

@testable import semibold

@MainActor
struct CrossBlockSelectionDragTests {
    // MARK: - Tracker state transitions

    @Test("A fresh tracker has no active selection")
    func freshTrackerIsInactive() {
        let tracker = CrossBlockSelectionTracker()

        #expect(tracker.isActive == false)
        #expect(tracker.isDragging == false)
        #expect(tracker.anchor == nil)
        #expect(tracker.current == nil)
    }

    @Test("beginSelection(at:) sets both anchor and current to the same location, and starts dragging")
    func beginSelectionSetsAnchorAndCurrent() {
        let tracker = CrossBlockSelectionTracker()
        let location = DocumentTextLocation(blockId: "a", offset: 3)

        tracker.beginSelection(at: location)

        #expect(tracker.anchor == location)
        #expect(tracker.current == location)
        #expect(tracker.isActive == true)
        #expect(tracker.isDragging == true)
    }

    @Test("A2: extendSelection(to:) within the same block updates current without moving anchor")
    func extendSelectionWithinSameBlock() {
        let tracker = CrossBlockSelectionTracker()
        let anchor = DocumentTextLocation(blockId: "a", offset: 2)
        tracker.beginSelection(at: anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 7))

        #expect(tracker.anchor == anchor)
        #expect(tracker.current == DocumentTextLocation(blockId: "a", offset: 7))
    }

    @Test("A3: extendSelection(to:) into a different block is the exact same call as A2 — no branching for crossing a boundary")
    func extendSelectionAcrossBlockBoundary() {
        let tracker = CrossBlockSelectionTracker()
        let anchor = DocumentTextLocation(blockId: "a", offset: 2)
        tracker.beginSelection(at: anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 3))

        #expect(tracker.anchor == anchor)
        #expect(tracker.current == DocumentTextLocation(blockId: "b", offset: 3))
    }

    @Test("extendSelection(to:) before beginSelection is a no-op — the tracker stays inactive")
    func extendSelectionBeforeBeginIsNoOp() {
        let tracker = CrossBlockSelectionTracker()

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 1))

        #expect(tracker.isActive == false)
    }

    @Test("endSelection() stops dragging but keeps the selection (anchor/current) around")
    func endSelectionKeepsSelectionVisible() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 2))

        tracker.endSelection()

        #expect(tracker.isDragging == false)
        #expect(tracker.isActive == true)
        #expect(tracker.current == DocumentTextLocation(blockId: "b", offset: 2))
    }

    @Test("cancel() clears the selection entirely")
    func cancelClearsSelection() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 2))

        tracker.cancel()

        #expect(tracker.isActive == false)
        #expect(tracker.isDragging == false)
        #expect(tracker.anchor == nil)
        #expect(tracker.current == nil)
    }

    @Test("range(order:) returns nil while inactive")
    func rangeIsNilWhileInactive() {
        let tracker = CrossBlockSelectionTracker()
        let order = BlockOrder(blockIds: ["a", "b"])

        #expect(tracker.range(order: order) == nil)
    }

    @Test("range(order:) normalizes anchor/current the same way regardless of drag direction")
    func rangeNormalizesRegardlessOfDirection() throws {
        let tracker = CrossBlockSelectionTracker()
        let order = BlockOrder(blockIds: ["a", "b", "c"])
        tracker.beginSelection(at: DocumentTextLocation(blockId: "c", offset: 4))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 1))

        let range = try #require(tracker.range(order: order))

        #expect(range.start == DocumentTextLocation(blockId: "a", offset: 1))
        #expect(range.end == DocumentTextLocation(blockId: "c", offset: 4))
    }

    // MARK: - A4 (시작점보다 문서상 앞으로 드래그 → 자동 정규화) — dedicated coverage

    @Test("A4: reversing a drag past the anchor into an earlier block, then forward past it again, re-normalizes start/end every time (not just once)")
    func a4DynamicReversalAcrossBlocksRepeatedly() throws {
        let tracker = CrossBlockSelectionTracker()
        let order = BlockOrder(blockIds: ["a", "b", "c"])
        let anchor = DocumentTextLocation(blockId: "b", offset: 5)
        tracker.beginSelection(at: anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "c", offset: 2))
        var range = try #require(tracker.range(order: order))
        #expect(range.start == anchor)
        #expect(range.end == DocumentTextLocation(blockId: "c", offset: 2))

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 3))
        range = try #require(tracker.range(order: order))
        #expect(range.start == DocumentTextLocation(blockId: "a", offset: 3))
        #expect(range.end == anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "c", offset: 7))
        range = try #require(tracker.range(order: order))
        #expect(range.start == anchor)
        #expect(range.end == DocumentTextLocation(blockId: "c", offset: 7))
    }

    @Test("A4: the same repeated-reversal normalization holds for a drag that never leaves the anchor's own block")
    func a4DynamicReversalWithinSameBlockRepeatedly() throws {
        let tracker = CrossBlockSelectionTracker()
        let order = BlockOrder(blockIds: ["a"])
        let anchor = DocumentTextLocation(blockId: "a", offset: 5)
        tracker.beginSelection(at: anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 9))
        var range = try #require(tracker.range(order: order))
        #expect(range.start == anchor)
        #expect(range.end.offset == 9)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 1))
        range = try #require(tracker.range(order: order))
        #expect(range.start.offset == 1)
        #expect(range.end == anchor)

        tracker.extendSelection(to: DocumentTextLocation(blockId: "a", offset: 8))
        range = try #require(tracker.range(order: order))
        #expect(range.start == anchor)
        #expect(range.end.offset == 8)
    }

    // MARK: - End-to-end: hit-test → tracker → highlight geometry, across a block boundary (A3)

    private func makeTwoBlockFixture() -> (
        container: UIView, blockAId: String, blockBId: String, blockA: UITextView, blockB: UITextView, cleanup: () -> Void
    ) {
        let blockAId = "drag-test-a-\(UUID().uuidString)"
        let blockBId = "drag-test-b-\(UUID().uuidString)"
        let width: CGFloat = 300

        let container = UIView(frame: CGRect(x: 0, y: 0, width: width, height: 600))

        let blockA = makeTightlyFitTextView(text: "Hello world", width: width)
        let blockB = makeTightlyFitTextView(text: "Second block", width: width)
        blockB.frame.origin.y = blockA.frame.maxY

        container.addSubview(blockA)
        container.addSubview(blockB)
        container.layoutIfNeeded()

        BlockTextViewRegistry.shared.register(blockId: blockAId, textView: blockA)
        BlockTextViewRegistry.shared.register(blockId: blockBId, textView: blockB)

        let cleanup = {
            BlockTextViewRegistry.shared.unregister(blockId: blockAId)
            BlockTextViewRegistry.shared.unregister(blockId: blockBId)
        }
        return (container, blockAId, blockBId, blockA, blockB, cleanup)
    }

    private func makeTightlyFitTextView(text: String, width: CGFloat) -> UITextView {
        let textView = UITextView()
        textView.text = text
        textView.font = UIFont.systemFont(ofSize: 16)
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        let fittedSize = textView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        textView.frame = CGRect(x: 0, y: 0, width: width, height: fittedSize.height)
        textView.layoutIfNeeded()
        return textView
    }

    @Test("A3 end-to-end: a drag that starts in one block and ends in the next produces a two-block highlight — a boundary block plus another boundary block, no 'fully selected' middle block needed for just two blocks")
    func dragAcrossBlockBoundaryProducesTwoBlockHighlight() throws {
        let fixture = makeTwoBlockFixture()
        defer { fixture.cleanup() }

        let order = BlockOrder(blockIds: [fixture.blockAId, fixture.blockBId])
        let tracker = CrossBlockSelectionTracker()

        let anchorLocation = try #require(
            CrossBlockSelectionHitTester.location(
                forPoint: CGPoint(x: 10, y: fixture.blockA.frame.midY),
                in: fixture.container,
                candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)]
            )
        )
        #expect(anchorLocation.blockId == fixture.blockAId)
        tracker.beginSelection(at: anchorLocation)

        let currentLocation = try #require(
            CrossBlockSelectionHitTester.location(
                forPoint: CGPoint(x: 10, y: fixture.blockB.frame.midY),
                in: fixture.container,
                candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)]
            )
        )
        #expect(currentLocation.blockId == fixture.blockBId)
        tracker.extendSelection(to: currentLocation)

        let range = try #require(tracker.range(order: order))
        #expect(range.start.blockId == fixture.blockAId)
        #expect(range.end.blockId == fixture.blockBId)

        let highlights = CrossBlockSelectionHighlightGeometry.highlights(
            for: range,
            order: order,
            candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)],
            in: fixture.container
        )

        let highlightedBlockIds = Set(highlights.map(\.blockId))
        #expect(highlightedBlockIds == Set([fixture.blockAId, fixture.blockBId]))
        #expect(highlights.allSatisfy { !$0.rects.isEmpty })
    }

    @Test("A2 end-to-end: a drag that stays within one block produces exactly one block's highlight")
    func dragWithinOneBlockProducesSingleBlockHighlight() throws {
        let fixture = makeTwoBlockFixture()
        defer { fixture.cleanup() }

        let order = BlockOrder(blockIds: [fixture.blockAId, fixture.blockBId])
        let tracker = CrossBlockSelectionTracker()

        let anchorLocation = try #require(
            CrossBlockSelectionHitTester.location(
                forPoint: CGPoint(x: 5, y: fixture.blockA.frame.midY),
                in: fixture.container,
                candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)]
            )
        )
        tracker.beginSelection(at: anchorLocation)

        let currentLocation = try #require(
            CrossBlockSelectionHitTester.location(
                forPoint: CGPoint(x: 60, y: fixture.blockA.frame.midY),
                in: fixture.container,
                candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)]
            )
        )
        tracker.extendSelection(to: currentLocation)

        let range = try #require(tracker.range(order: order))
        #expect(range.start.blockId == fixture.blockAId)
        #expect(range.end.blockId == fixture.blockAId)

        let highlights = CrossBlockSelectionHighlightGeometry.highlights(
            for: range,
            order: order,
            candidates: [(fixture.blockAId, fixture.blockA), (fixture.blockBId, fixture.blockB)],
            in: fixture.container
        )

        #expect(highlights.map(\.blockId) == [fixture.blockAId])
    }
}
