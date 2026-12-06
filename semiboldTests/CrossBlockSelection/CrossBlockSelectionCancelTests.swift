import Testing
import UIKit

@testable import semibold

@MainActor
struct CrossBlockSelectionCancelTests {
    // MARK: - A6: a tap cancels an active selection

    @Test("A6: a tap while a selection is active (drag already ended) cancels it")
    func tapCancelsActiveSelection() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 3))
        tracker.endSelection()
        #expect(tracker.isActive == true)

        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker)
        coordinator.handleTap()

        #expect(tracker.isActive == false)
        #expect(tracker.anchor == nil)
        #expect(tracker.current == nil)
    }

    @Test("A6: a tap with no active selection is a harmless no-op")
    func tapWithNoActiveSelectionIsNoOp() {
        let tracker = CrossBlockSelectionTracker()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker)

        coordinator.handleTap()

        #expect(tracker.isActive == false)
        #expect(tracker.isDragging == false)
    }

    @Test("A6: a tap that lands mid-drag (isDragging still true) does not cancel the selection it's part of")
    func tapDuringLiveDragDoesNotCancel() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 3))
        #expect(tracker.isDragging == true)

        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker)
        coordinator.handleTap()

        #expect(tracker.isActive == true)
        #expect(tracker.isDragging == true)
    }

    // swiftlint:disable:next line_length
    @Test("A6-a: canceling a selection (a tap on a different block) leaves the tracker ready for a brand-new drag right away")
    func cancelThenNewSelectionStartsCleanly() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 3))
        tracker.endSelection()

        CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker).handleTap()
        #expect(tracker.isActive == false)

        tracker.beginSelection(at: DocumentTextLocation(blockId: "c", offset: 1))
        #expect(tracker.anchor == DocumentTextLocation(blockId: "c", offset: 1))
        #expect(tracker.current == DocumentTextLocation(blockId: "c", offset: 1))
    }

    // MARK: - Window-ancestor attachment (`Coordinator.attach(to:)`/`detach()`)

    private func isAttached(_ recognizer: UITapGestureRecognizer?, to window: UIWindow) -> Bool {
        guard let recognizer else { return false }
        return window.gestureRecognizers?.contains { $0 === recognizer } ?? false
    }

    @Test("attach(to:) puts this coordinator's own recognizer on the given window")
    func attachAddsOneRecognizerToWindow() {
        let window = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())

        coordinator.attach(to: window)

        #expect(coordinator.recognizer != nil)
        #expect(isAttached(coordinator.recognizer, to: window))
        #expect(coordinator.attachedWindow === window)
    }

    @Test("attach(to:) replaces its own previous recognizer rather than leaving stale ones behind")
    func attachIsIdempotentForTheSameWindow() {
        let window = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())

        coordinator.attach(to: window)
        let firstRecognizer = coordinator.recognizer

        coordinator.attach(to: window)
        coordinator.attach(to: window)
        let finalRecognizer = coordinator.recognizer

        #expect(firstRecognizer !== finalRecognizer)
        #expect(!isAttached(firstRecognizer, to: window))
        #expect(isAttached(finalRecognizer, to: window))
    }

    @Test("attach(to:) moves the recognizer off a previous window when the marker reaches a new one")
    func attachMovesRecognizerToNewWindow() {
        let firstWindow = UIWindow()
        let secondWindow = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())

        coordinator.attach(to: firstWindow)
        let firstRecognizer = coordinator.recognizer
        #expect(isAttached(firstRecognizer, to: firstWindow))

        coordinator.attach(to: secondWindow)

        #expect(!isAttached(firstRecognizer, to: firstWindow))
        #expect(isAttached(coordinator.recognizer, to: secondWindow))
        #expect(coordinator.attachedWindow === secondWindow)
    }

    @Test("attach(to: nil) — the marker left every window — leaves no recognizer attached anywhere")
    func attachToNilWindowLeavesNothingAttached() {
        let window = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())
        coordinator.attach(to: window)
        let previousRecognizer = coordinator.recognizer

        coordinator.attach(to: nil)

        #expect(!isAttached(previousRecognizer, to: window))
        #expect(coordinator.recognizer == nil)
        #expect(coordinator.attachedWindow == nil)
    }

    @Test("detach() removes the recognizer from its window and clears attachedWindow")
    func detachRemovesRecognizerFromWindow() {
        let window = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())
        coordinator.attach(to: window)
        let previousRecognizer = coordinator.recognizer

        coordinator.detach()

        #expect(!isAttached(previousRecognizer, to: window))
        #expect(coordinator.recognizer == nil)
        #expect(coordinator.attachedWindow == nil)
    }

    @Test("detach() with nothing attached is a harmless no-op")
    func detachWithNothingAttachedIsNoOp() {
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())

        coordinator.detach()

        #expect(coordinator.attachedWindow == nil)
    }

    // swiftlint:disable:next line_length
    @Test("A marker view nested several levels deep under a UIWindow still resolves `.window` to that same window — the ancestor relationship `AnchorView.didMoveToWindow()` relies on")
    func deeplyNestedMarkerResolvesToTopWindow() {
        let window = UIWindow()
        let navBarContainer = UIView()
        let titleContainer = UIView()
        let marker = CrossBlockSelectionCancelCatcher.AnchorView()

        window.addSubview(navBarContainer)
        navBarContainer.addSubview(titleContainer)
        titleContainer.addSubview(marker)

        #expect(marker.window === window)
    }

    @Test("A marker view with no window anywhere above it resolves `.window` to nil")
    func unmountedMarkerHasNoWindow() {
        let container = UIView()
        let marker = CrossBlockSelectionCancelCatcher.AnchorView()
        container.addSubview(marker)

        #expect(marker.window == nil)
    }

    // swiftlint:disable:next line_length
    @Test("End-to-end wiring: adding a coordinator-linked marker to a window attaches the recognizer there; removing it detaches")
    func markerAndCoordinatorWireUpOnWindowChanges() {
        let window = UIWindow()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: CrossBlockSelectionTracker())
        let marker = CrossBlockSelectionCancelCatcher.AnchorView()
        marker.coordinator = coordinator

        window.addSubview(marker)
        #expect(isAttached(coordinator.recognizer, to: window))
        #expect(coordinator.attachedWindow === window)
        let attachedRecognizer = coordinator.recognizer

        marker.removeFromSuperview()
        #expect(!isAttached(attachedRecognizer, to: window))
        #expect(coordinator.recognizer == nil)
        #expect(coordinator.attachedWindow == nil)
    }

    // MARK: - Invariant 2, both directions together

    @MainActor
    private final class EditingFocusStub {
        var focusedBlockId: String?
        let tracker = CrossBlockSelectionTracker()

        func beginDragSelection(at location: DocumentTextLocation) {
            tracker.beginSelection(at: location)
            focusedBlockId = nil
        }

        func tapBlock(_ blockId: String) {
            CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker).handleTap()
            focusedBlockId = blockId
        }

        func tapOutsideAnyBlock() {
            CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker).handleTap()
        }

        var bothModesActiveAtOnce: Bool {
            focusedBlockId != nil && tracker.isActive
        }
    }

    @Test("Invariant 2: starting a drag-selection while a block is focused clears that focus")
    func beginningSelectionClearsEditingFocus() {
        let stub = EditingFocusStub()
        stub.focusedBlockId = "a"

        stub.beginDragSelection(at: DocumentTextLocation(blockId: "a", offset: 2))

        #expect(stub.focusedBlockId == nil)
        #expect(stub.tracker.isActive == true)
        #expect(stub.bothModesActiveAtOnce == false)
    }

    // swiftlint:disable:next line_length
    @Test("Invariant 2: tapping a different block while a selection is active cancels the selection as focus moves (A6-a)")
    func tappingAnotherBlockCancelsSelectionAsFocusMoves() {
        let stub = EditingFocusStub()
        stub.focusedBlockId = "a"
        stub.beginDragSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        stub.tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 2))
        stub.tracker.endSelection()
        #expect(stub.tracker.isActive == true)
        #expect(stub.focusedBlockId == nil)

        stub.tapBlock("c")

        #expect(stub.tracker.isActive == false)
        #expect(stub.focusedBlockId == "c")
        #expect(stub.bothModesActiveAtOnce == false)
    }

    // swiftlint:disable:next line_length
    @Test("Invariant 2: tapping outside any block (nav bar, title area, blank space) cancels the selection without creating new focus (A6-b/c)")
    func tappingOutsideAnyBlockCancelsSelectionWithNoNewFocus() {
        let stub = EditingFocusStub()
        stub.beginDragSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        stub.tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 2))
        stub.tracker.endSelection()
        #expect(stub.tracker.isActive == true)

        stub.tapOutsideAnyBlock()

        #expect(stub.tracker.isActive == false)
        #expect(stub.focusedBlockId == nil)
        #expect(stub.bothModesActiveAtOnce == false)
    }

    // swiftlint:disable:next line_length
    @Test("Invariant 2: repeating begin-selection → cancel-by-tap → begin-selection again never lets both modes hold at once")
    func repeatedCycleNeverOverlapsBothModes() {
        let stub = EditingFocusStub()
        stub.focusedBlockId = "a"

        stub.beginDragSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        #expect(stub.bothModesActiveAtOnce == false)

        stub.tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 1))
        stub.tracker.endSelection()
        #expect(stub.bothModesActiveAtOnce == false)

        stub.tapBlock("b")
        #expect(stub.bothModesActiveAtOnce == false)

        stub.beginDragSelection(at: DocumentTextLocation(blockId: "b", offset: 0))
        #expect(stub.bothModesActiveAtOnce == false)
        stub.tracker.endSelection()

        stub.tapOutsideAnyBlock()
        #expect(stub.bothModesActiveAtOnce == false)
        #expect(stub.tracker.isActive == false)
    }
}
