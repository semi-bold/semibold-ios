import Testing
import UIKit

@testable import semibold

@MainActor
struct CrossBlockSelectionHitTesterTests {
    private func makeConfiguredTextView(text: String, frame: CGRect) -> UITextView {
        let textView = UITextView(frame: frame)
        textView.text = text
        textView.font = UIFont.systemFont(ofSize: 16)
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.layoutIfNeeded()
        return textView
    }

    // MARK: - Spike: closestPosition(to:) round-trips a known offset

    @Test("closestPosition(to:) resolves back to the exact offset a known UITextPosition's caret rect came from, with no window needed")
    func closestPositionRoundTripsKnownOffsets() throws {
        let text = "Hello world"
        let textView = makeConfiguredTextView(text: text, frame: CGRect(x: 0, y: 0, width: 200, height: 40))

        for offset in [0, 1, 5, 6, text.utf16.count] {
            let position = try #require(textView.position(from: textView.beginningOfDocument, offset: offset))
            let caretRect = textView.caretRect(for: position)
            let probePoint = CGPoint(x: caretRect.midX, y: caretRect.midY)

            let resolvedPosition = try #require(textView.closestPosition(to: probePoint))
            let resolvedOffset = textView.offset(from: textView.beginningOfDocument, to: resolvedPosition)

            #expect(resolvedOffset == offset, "offset \(offset) round-tripped to \(resolvedOffset)")
        }
    }

    @Test("closestPosition(to:) clamps an out-of-bounds point to the nearest valid offset instead of returning nil")
    func closestPositionClampsOutOfBoundsPoints() throws {
        let text = "Hello world"
        let textView = makeConfiguredTextView(text: text, frame: CGRect(x: 0, y: 0, width: 200, height: 40))

        let beforeStart = try #require(textView.closestPosition(to: CGPoint(x: -50, y: -50)))
        #expect(textView.offset(from: textView.beginningOfDocument, to: beforeStart) == 0)

        let afterEnd = try #require(textView.closestPosition(to: CGPoint(x: 1000, y: 1000)))
        #expect(textView.offset(from: textView.beginningOfDocument, to: afterEnd) == text.utf16.count)
    }

    // MARK: - Spike: converting a point across the block-list view hierarchy

    @Test("A point in a shared container's coordinate space converts correctly into a specific block's own text-view space, with no window needed")
    func pointConvertsAcrossViewHierarchyWithoutAWindow() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let textView = makeConfiguredTextView(text: "Block text", frame: CGRect(x: 20, y: 100, width: 260, height: 40))
        container.addSubview(textView)

        let pointInContainer = CGPoint(x: 30, y: 110)
        let pointInTextView = container.convert(pointInContainer, to: textView)

        #expect(pointInTextView == CGPoint(x: 10, y: 10))
    }

    // MARK: - Multi-block hit testing

    @Test("A point inside a block's own frame resolves to that block")
    func locationResolvesToBlockContainingPoint() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let blockA = makeConfiguredTextView(text: "Block A text", frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        let blockB = makeConfiguredTextView(text: "Block B text", frame: CGRect(x: 0, y: 50, width: 300, height: 40))
        container.addSubview(blockA)
        container.addSubview(blockB)
        let candidates = [(blockId: "A", textView: blockA), (blockId: "B", textView: blockB)]

        let locationInA = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: 20), in: container, candidates: candidates
        )
        #expect(locationInA?.blockId == "A")

        let locationInB = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: 60), in: container, candidates: candidates
        )
        #expect(locationInB?.blockId == "B")
    }

    @Test("A point in the gap between two blocks resolves to whichever block is vertically nearest")
    func locationInGapResolvesToNearestBlock() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let blockA = makeConfiguredTextView(text: "Block A text", frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        let blockB = makeConfiguredTextView(text: "Block B text", frame: CGRect(x: 0, y: 50, width: 300, height: 40))
        container.addSubview(blockA)
        container.addSubview(blockB)
        let candidates = [(blockId: "A", textView: blockA), (blockId: "B", textView: blockB)]

        let nearA = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: 44), in: container, candidates: candidates
        )
        #expect(nearA?.blockId == "A")

        let nearB = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: 47), in: container, candidates: candidates
        )
        #expect(nearB?.blockId == "B")
    }

    @Test("A point above the first block resolves to it; a point below the last mounted block resolves to it")
    func locationBeyondEdgesResolvesToNearestEndBlock() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let blockA = makeConfiguredTextView(text: "Block A text", frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        let blockB = makeConfiguredTextView(text: "Block B text", frame: CGRect(x: 0, y: 50, width: 300, height: 40))
        container.addSubview(blockA)
        container.addSubview(blockB)
        let candidates = [(blockId: "A", textView: blockA), (blockId: "B", textView: blockB)]

        let aboveAll = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: -20), in: container, candidates: candidates
        )
        #expect(aboveAll?.blockId == "A")

        let belowAll = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 10, y: 500), in: container, candidates: candidates
        )
        #expect(belowAll?.blockId == "B")
    }

    @Test("A point past a line's last character still resolves inside that block, not the next one — horizontal position never excludes a containing block")
    func locationPastLineEndStaysInContainingBlock() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))
        let blockA = makeConfiguredTextView(text: "Hi", frame: CGRect(x: 0, y: 0, width: 300, height: 40))
        let blockB = makeConfiguredTextView(text: "Block B text", frame: CGRect(x: 0, y: 50, width: 300, height: 40))
        container.addSubview(blockA)
        container.addSubview(blockB)
        let candidates = [(blockId: "A", textView: blockA), (blockId: "B", textView: blockB)]

        let location = CrossBlockSelectionHitTester.location(
            forPoint: CGPoint(x: 280, y: 20), in: container, candidates: candidates
        )
        #expect(location?.blockId == "A")
        #expect(location?.offset == 2)
    }

    @Test("No candidates resolves to nil")
    func noCandidatesResolvesToNil() {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 300, height: 600))

        let location = CrossBlockSelectionHitTester.location(forPoint: CGPoint(x: 10, y: 10), in: container, candidates: [])

        #expect(location == nil)
    }
}
