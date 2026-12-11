import SwiftUI
import UIKit

struct CrossBlockSelectionOverlay: UIViewRepresentable {
    var tracker: CrossBlockSelectionTracker
    var blockOrder: BlockOrder
    var onSelectionBegan: () -> Void
    var onCaretRequested: (String, Int) -> Void
    var onMenuItem: (TextSelectionMenuItem, TextSelectionMenuSelection) -> Void

    func makeUIView(context: Context) -> HostView {
        let view = HostView()
        view.backgroundColor = .clear

        let recognizer = UILongPressGestureRecognizer(
            target: context.coordinator, action: #selector(Coordinator.handleLongPress(_:))
        )
        recognizer.minimumPressDuration = 0.5
        recognizer.cancelsTouchesInView = false
        recognizer.delegate = context.coordinator
        view.coordinator = context.coordinator
        context.coordinator.hostView = view
        context.coordinator.recognizer = recognizer
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        tap.cancelsTouchesInView = false
        tap.delegate = context.coordinator
        context.coordinator.tapRecognizer = tap
        context.coordinator.installMenu(on: view)
        context.coordinator.installHandleRecognizers(on: view)
        context.coordinator.installNativeObserver()
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attachRecognizerIfNeeded()
        context.coordinator.refreshHighlights(in: uiView)
    }

    static func dismantleUIView(_ uiView: HostView, coordinator: Coordinator) {
        coordinator.detachRecognizer()
        coordinator.removeMenu()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    final class HostView: UIView {
        weak var coordinator: Coordinator?
        private var highlightViews: [UIView] = []
        let startHandle = SelectionHandleView()
        let endHandle = SelectionHandleView()

        /// Lives inside the scroll view so highlights and handles scroll with the text.
        let contentLayer = HandleHitTestingView()

        let keyboardHolder = KeyboardHolderView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(keyboardHolder)
            addSubview(contentLayer)
            contentLayer.addSubview(startHandle)
            contentLayer.addSubview(endHandle)
            contentLayer.handles = [startHandle, endHandle]
            startHandle.isHidden = true
            endHandle.isHidden = true
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        // 그리기 전용. 터치는 아래 블록(UITextView)으로 통과시키고,
        // 드래그 제스처는 블록 목록의 스크롤 뷰에 붙여 관찰만 한다.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            nil
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attachRecognizerIfNeeded()
        }

        func moveContentLayer(to scrollView: UIScrollView?) {
            guard let scrollView else {
                if contentLayer.superview !== self { addSubview(contentLayer) }
                return
            }
            if contentLayer.superview !== scrollView { scrollView.addSubview(contentLayer) }
            scrollView.bringSubviewToFront(contentLayer)
            contentLayer.frame = CGRect(origin: .zero, size: scrollView.contentSize)
        }

        func clearHighlights() {
            highlightViews.forEach { $0.removeFromSuperview() }
            highlightViews = []
            startHandle.isHidden = true
            endHandle.isHidden = true
        }

        func render(highlights: [BlockSelectionHighlight]) {
            highlightViews.forEach { $0.removeFromSuperview() }
            highlightViews = []

            let allRects = highlights.flatMap(\.rects)
            guard let firstRect = allRects.first, let lastRect = allRects.last else {
                startHandle.isHidden = true
                endHandle.isHidden = true
                return
            }

            for rect in allRects {
                let highlightView = UIView(frame: rect)
                highlightView.backgroundColor = UIColor(AppTheme.Colors.accent).withAlphaComponent(0.28)
                highlightView.layer.cornerRadius = 3
                highlightView.isUserInteractionEnabled = false
                contentLayer.insertSubview(highlightView, belowSubview: startHandle)
                highlightViews.append(highlightView)
            }

            startHandle.isHidden = false
            startHandle.center = CGPoint(x: firstRect.minX, y: firstRect.minY)
            endHandle.isHidden = false
            endHandle.center = CGPoint(x: lastRect.maxX, y: lastRect.maxY)
            contentLayer.bringSubviewToFront(startHandle)
            contentLayer.bringSubviewToFront(endHandle)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var parent: CrossBlockSelectionOverlay
        weak var hostView: HostView?
        var recognizer: UILongPressGestureRecognizer?
        var tapRecognizer: UITapGestureRecognizer?
        private var caretBeforeTouch: EmptyCaretMenuTrigger.Caret?
        private var menuVisibleBeforeTouch = false
        private var pendingCaretMenu: DispatchWorkItem?
        private var pendingTapMenu: DispatchWorkItem?
        private var longPressRecognizedInTouch = false
        weak var attachedScrollView: UIScrollView?
        private var offsetObservation: NSKeyValueObservation?
        private var resumeMenuAfterScroll = false
        private var scrollSettleWork: DispatchWorkItem?

        private let autoScroller = CrossBlockSelectionAutoScroller()

        private var pressDownPoint: CGPoint?
        private var hasStartedDragging = false
        private var holdIsCaretPositioning = false
        private var handleDragActive = false
        private var dragPoint: (() -> CGPoint?)?
        private var nativeObserver: NativeHandleTouchObserver?
        private var nativeDrag: NativeSelectionHandleDrag?
        private var switchedNativeDrag: NativeSelectionHandleDrag?
        private var nativeDragSwitched = false
        private var scrollWasEnabled = true
        private var grabOffset = CGVector.zero

        let dragThreshold: CGFloat = 10

        private var menuPresenter: TextSelectionMenuPresenter?
        private var selectionObserver: NSObjectProtocol?
        private var menuVisibilityGeneration = 0
        private var presentedSelection: TextSelectionMenuSelection?
        private var textEditObserver: NSObjectProtocol?
        private var pendingNativeMenu: DispatchWorkItem?
        private var ignoreNativeSelectionUntil = Date.distantPast

        init(_ parent: CrossBlockSelectionOverlay) {
            self.parent = parent
        }

        // MARK: - Selection menu

        func installMenu(on hostView: HostView) {
            let presenter = TextSelectionMenuPresenter(host: hostView)
            presenter.onSelect = { [weak self] item in self?.perform(item) }
            presenter.onVisibilityChange = { [weak self] visible in self?.menuVisibilityChanged(visible) }
            menuPresenter = presenter
            selectionObserver = NotificationCenter.default.addObserver(
                forName: .blockTextSelectionDidChange, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.nativeSelectionDidChange() }
            }
            textEditObserver = NotificationCenter.default.addObserver(
                forName: UITextView.textDidChangeNotification, object: nil, queue: .main
            ) { [weak self] note in
                guard let textView = note.object as? UITextView, BlockTextViewRegistry.shared.contains(textView) else { return }
                MainActor.assumeIsolated {
                    self?.pendingNativeMenu?.cancel()
                    self?.pendingCaretMenu?.cancel()
                    self?.pendingTapMenu?.cancel()
                    self?.scrollSettleWork?.cancel()
                    self?.resumeMenuAfterScroll = false
                    self?.menuPresenter?.dismiss()
                }
            }
        }

        // Dismissal fires before the same tap reaches the window-level cancel recognizer, so clear late.
        private func menuVisibilityChanged(_ visible: Bool) {
            let delay = AppTheme.Timing.nativeSelectionMenuDelay
            parent.tracker.menuTapGraceUntil = Date().addingTimeInterval(delay * 2)
            menuVisibilityGeneration += 1
            if visible {
                parent.tracker.isMenuVisible = true
            } else {
                let generation = menuVisibilityGeneration
                DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                    guard let self, generation == menuVisibilityGeneration else { return }
                    parent.tracker.isMenuVisible = false
                }
            }
        }

        func removeMenu() {
            pendingNativeMenu?.cancel()
            pendingCaretMenu?.cancel()
            pendingTapMenu?.cancel()
            if let selectionObserver { NotificationCenter.default.removeObserver(selectionObserver) }
            selectionObserver = nil
            if let textEditObserver { NotificationCenter.default.removeObserver(textEditObserver) }
            textEditObserver = nil
            menuPresenter?.dismiss()
            menuPresenter = nil
        }

        private func currentMenuSelection() -> TextSelectionMenuSelection? {
            TextSelectionMenuSelection.resolve(
                trackerRange: parent.tracker.range(order: parent.blockOrder),
                order: parent.blockOrder,
                nativeSelection: { blockId in
                    guard let textView = BlockTextViewRegistry.shared.textView(for: blockId),
                          textView.isFirstResponder else { return nil }
                    return textView.selectedRange
                }
            )
        }

        private func presentMenuIfSelectionNonEmpty() {
            guard let hostView, let selection = currentMenuSelection() else {
                presentedSelection = nil
                menuPresenter?.dismiss()
                return
            }
            let candidates = onScreenTextViews()
            let rects = CrossBlockSelectionHighlightGeometry.highlights(
                for: selection.range, order: parent.blockOrder, candidates: candidates, in: hostView
            ).flatMap(\.rects)
            let union = rects.dropFirst().reduce(rects.first ?? .null) { $0.union($1) }
            let visible = union.intersection(hostView.bounds)
            guard !visible.isNull else {
                menuPresenter?.dismiss()
                return
            }
            presentedSelection = selection
            menuPresenter?.present(.selection, at: visible)
        }

        private func focusedCaret() -> EmptyCaretMenuTrigger.Caret? {
            guard parent.tracker.range(order: parent.blockOrder).map({ !$0.isCollapsed }) != true else { return nil }
            for blockId in parent.blockOrder.blockIds {
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId), textView.isFirstResponder else { continue }
                let range = textView.selectedRange
                return range.length == 0 ? EmptyCaretMenuTrigger.Caret(blockId: blockId, offset: range.location) : nil
            }
            return nil
        }

        /// `nil` means wherever the caret settles, since the loupe nudges it after release.
        private func presentEmptyCaretMenu(expecting expected: EmptyCaretMenuTrigger.Caret?) {
            guard let caret = focusedCaret(), expected == nil || expected == caret, let hostView,
                  let textView = BlockTextViewRegistry.shared.textView(for: caret.blockId),
                  let end = textView.selectedTextRange?.end else { return }
            let rect = textView.convert(textView.caretRect(for: end), to: hostView)
            guard rect.intersects(hostView.bounds) else { return }
            presentedSelection = TextSelectionMenuSelection(
                range: CrossBlockSelectionRange(
                    start: DocumentTextLocation(blockId: caret.blockId, offset: caret.offset),
                    end: DocumentTextLocation(blockId: caret.blockId, offset: caret.offset)
                ),
                nativeBlockId: caret.blockId
            )
            menuPresenter?.present(.emptyCaret, at: rect)
        }

        private func scheduleEmptyCaretMenu(for caret: EmptyCaretMenuTrigger.Caret?) {
            pendingCaretMenu?.cancel()
            let work = DispatchWorkItem { [weak self] in self?.presentEmptyCaretMenu(expecting: caret) }
            pendingCaretMenu = work
            DispatchQueue.main.asyncAfter(deadline: .now() + AppTheme.Timing.nativeSelectionMenuDelay, execute: work)
        }

        private func blockOffset(at point: CGPoint, in hostView: HostView) -> EmptyCaretMenuTrigger.Caret? {
            guard let location = resolveLocation(at: point, in: hostView),
                  let textView = BlockTextViewRegistry.shared.textView(for: location.blockId),
                  textView.convert(textView.bounds, to: hostView).contains(point) else { return nil }
            return EmptyCaretMenuTrigger.Caret(blockId: location.blockId, offset: location.offset)
        }

        // A hold inside the focused block belongs to the text view's loupe, so the caret ends up where the finger left it.
        private func isInsideFocusedBlock(_ point: CGPoint, in hostView: HostView) -> Bool {
            parent.blockOrder.blockIds.contains { blockId in
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId), textView.isFirstResponder else { return false }
                return textView.convert(textView.bounds, to: hostView).contains(point)
            }
        }

        private func presentCaretMenuAfterLongPress(at point: CGPoint, in hostView: HostView) {
            guard EmptyCaretMenuTrigger.shouldPresentAfterLongPress(
                hasRangeSelection: parent.tracker.range(order: parent.blockOrder).map { !$0.isCollapsed } ?? false
            ), let target = blockOffset(at: point, in: hostView) else { return }
            if focusedCaret() != target {
                parent.onCaretRequested(target.blockId, target.offset)
            }
            scheduleEmptyCaretMenu(for: target)
        }

        @objc func handleTap(_ recognizer: UITapGestureRecognizer) {
            // A held press is also a tap to UIKit; the long-press path owns it.
            guard recognizer.state == .ended, !longPressRecognizedInTouch else { return }
            let before = caretBeforeTouch
            let wasVisible = menuVisibleBeforeTouch
            let work = DispatchWorkItem { [weak self] in
                guard let self else { return }
                let after = focusedCaret()
                guard EmptyCaretMenuTrigger.shouldPresentAfterTap(before: before, after: after, menuWasVisible: wasVisible),
                      let after else { return }
                presentEmptyCaretMenu(expecting: after)
            }
            pendingTapMenu?.cancel()
            pendingTapMenu = work
            DispatchQueue.main.asyncAfter(deadline: .now() + AppTheme.Timing.nativeSelectionMenuDelay, execute: work)
        }

        var isDraggingSelection: Bool { hasStartedDragging || handleDragActive || nativeDragSwitched }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            if touch.isOnSelectionHandle { return false }
            if gestureRecognizer === tapRecognizer {
                longPressRecognizedInTouch = false
                caretBeforeTouch = focusedCaret()
                menuVisibleBeforeTouch = parent.tracker.isMenuVisible
            }
            return true
        }

        private func nativeSelectionDidChange() {
            pendingNativeMenu?.cancel()
            guard currentMenuSelection() != nil else {
                menuPresenter?.dismiss()
                return
            }
            guard Date() >= ignoreNativeSelectionUntil else { return }
            guard parent.tracker.range(order: parent.blockOrder).map({ !$0.isCollapsed }) != true else { return }
            let work = DispatchWorkItem { [weak self] in self?.presentMenuIfSelectionNonEmpty() }
            pendingNativeMenu = work
            DispatchQueue.main.asyncAfter(deadline: .now() + AppTheme.Timing.nativeSelectionMenuDelay, execute: work)
        }

        private func perform(_ item: TextSelectionMenuItem) {
            guard let selection = currentMenuSelection() ?? presentedSelection else { return }
            ignoreNativeSelectionUntil = Date().addingTimeInterval(AppTheme.Timing.nativeSelectionMenuDelay * 2)
            if item == .selectAll { parent.onSelectionBegan() }
            parent.onMenuItem(item, selection)
            presentedSelection = nil
            if item == .selectAll || item == .select {
                DispatchQueue.main.asyncAfter(deadline: .now() + AppTheme.Timing.nativeSelectionMenuDelay) { [weak self] in
                    self?.presentMenuIfSelectionNonEmpty()
                }
            }
        }

        func attachRecognizerIfNeeded() {
            guard let hostView, let recognizer, let tapRecognizer, let nativeObserver else { return }
            guard hostView.window != nil else {
                detachRecognizer()
                return
            }
            guard let scrollView = hostView.findEnclosingOrSiblingScrollView(),
                  scrollView !== attachedScrollView else { return }
            detachRecognizer()
            scrollView.addGestureRecognizer(recognizer)
            scrollView.addGestureRecognizer(tapRecognizer)
            scrollView.addGestureRecognizer(nativeObserver)
            attachedScrollView = scrollView
            hostView.moveContentLayer(to: scrollView)
            offsetObservation = scrollView.observe(\.contentOffset, options: [.new]) { [weak self] scrollView, _ in
                MainActor.assumeIsolated { self?.scrollViewDidScroll(scrollView) }
            }
        }

        // Highlights follow the text natively; only blocks newly realized by the lazy list need a refresh, and the menu waits out the scroll.
        private func scrollViewDidScroll(_ scrollView: UIScrollView) {
            guard let hostView else { return }
            if parent.tracker.isActive { refreshHighlights(in: hostView) }
            if parent.tracker.isMenuVisible, !isDraggingSelection {
                resumeMenuAfterScroll = true
                pendingNativeMenu?.cancel()
                menuPresenter?.dismiss()
            }
            guard resumeMenuAfterScroll else { return }
            scrollSettleWork?.cancel()
            let work = DispatchWorkItem { [weak self, weak scrollView] in
                guard let self, let scrollView else { return }
                guard !scrollView.isDragging, !scrollView.isDecelerating else {
                    scrollViewDidScroll(scrollView)
                    return
                }
                resumeMenuAfterScroll = false
                resumeMenu()
            }
            scrollSettleWork = work
            DispatchQueue.main.asyncAfter(deadline: .now() + AppTheme.Timing.nativeSelectionMenuDelay, execute: work)
        }

        private func resumeMenu() {
            if let selection = presentedSelection, selection.range.isCollapsed {
                if let caret = focusedCaret() { presentEmptyCaretMenu(expecting: caret) }
            } else {
                presentMenuIfSelectionNonEmpty()
            }
        }

        func detachRecognizer() {
            abortDrag()
            if let recognizer {
                attachedScrollView?.removeGestureRecognizer(recognizer)
            }
            if let tapRecognizer {
                attachedScrollView?.removeGestureRecognizer(tapRecognizer)
            }
            if let nativeObserver {
                attachedScrollView?.removeGestureRecognizer(nativeObserver)
            }
            offsetObservation = nil
            scrollSettleWork?.cancel()
            hostView?.moveContentLayer(to: nil)
            attachedScrollView = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        // UIKit's loupe on an unfocused block would take focus mid-press and drop the keyboard, shifting the text under the finger.
        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldBeRequiredToFailBy otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            gestureRecognizer === recognizer
                && otherGestureRecognizer is UILongPressGestureRecognizer
                && (otherGestureRecognizer.view as? UITextView)?.isFirstResponder == false
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let hostView else { return }
            let point = recognizer.location(in: hostView)

            switch recognizer.state {
            case .began:
                longPressRecognizedInTouch = true
                // A hold on a selection knob belongs to the knob drag.
                guard nativeDrag == nil, !nativeDragSwitched else { return }
                pressDownPoint = point
                hasStartedDragging = false
                holdIsCaretPositioning = isInsideFocusedBlock(point, in: hostView)

            case .changed:
                guard let pressDownPoint, !holdIsCaretPositioning else { return }
                if !hasStartedDragging {
                    let distance = hypot(point.x - pressDownPoint.x, point.y - pressDownPoint.y)
                    guard distance >= dragThreshold else { return }
                    hasStartedDragging = true
                    pendingNativeMenu?.cancel()
                    menuPresenter?.dismiss()
                    guard let anchorLocation = resolveLocation(at: pressDownPoint, in: hostView) else {
                        hasStartedDragging = false
                        return
                    }
                    parent.tracker.beginSelection(at: anchorLocation)
                    holdKeyboard()
                    beginAppDrag { [weak recognizer, weak hostView] in
                        guard let recognizer, let hostView,
                              recognizer.state == .began || recognizer.state == .changed else { return nil }
                        return recognizer.location(in: hostView)
                    }
                }
                guard let currentLocation = resolveLocation(at: point, in: hostView) else { return }
                parent.tracker.extendSelection(to: currentLocation)
                refreshHighlights(in: hostView)
                updateAutoScroll(at: point, in: hostView)

            case .ended, .cancelled, .failed:
                if hasStartedDragging {
                    parent.tracker.endSelection()
                    parent.onSelectionBegan()
                    abortDrag()
                    presentMenuIfSelectionNonEmpty()
                } else if holdIsCaretPositioning {
                    if recognizer.state == .ended { scheduleEmptyCaretMenu(for: nil) }
                } else if recognizer.state == .ended, let pressDownPoint {
                    presentCaretMenuAfterLongPress(at: pressDownPoint, in: hostView)
                }
                pressDownPoint = nil
                hasStartedDragging = false
                holdIsCaretPositioning = false
                autoScroller.stop()

            default:
                break
            }
        }

        func refreshHighlights(in hostView: HostView) {
            guard let range = parent.tracker.range(order: parent.blockOrder) else {
                hostView.clearHighlights()
                if currentMenuSelection() == nil { menuPresenter?.dismiss() }
                return
            }
            let candidates = onScreenTextViews()
            hostView.moveContentLayer(to: attachedScrollView)
            let highlights = CrossBlockSelectionHighlightGeometry.highlights(
                for: range, order: parent.blockOrder, candidates: candidates, in: hostView.contentLayer
            )
            hostView.render(highlights: highlights)
        }

        // The lazy list keeps recycled rows registered off-window, and their stale frames would still claim on-screen points.
        private func onScreenTextViews() -> [(blockId: String, textView: UITextView)] {
            parent.blockOrder.blockIds.compactMap { blockId in
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId), textView.window != nil else { return nil }
                return (blockId, textView)
            }
        }

        private func resolveLocation(at point: CGPoint, in coordinateSpace: UIView) -> DocumentTextLocation? {
            let candidates = onScreenTextViews()
            return CrossBlockSelectionHitTester.location(forPoint: point, in: coordinateSpace, candidates: candidates)
        }


        // MARK: - Dragging the selection handles

        func installHandleRecognizers(on hostView: HostView) {
            for handle in [hostView.startHandle, hostView.endHandle] {
                let recognizer = HandleDragRecognizer(target: self, action: #selector(handleHandleDrag(_:)))
                recognizer.cancelsTouchesInView = true
                handle.addGestureRecognizer(recognizer)
            }
        }

        @objc func handleHandleDrag(_ recognizer: HandleDragRecognizer) {
            guard let hostView else { return }
            let point = recognizer.location(in: hostView)
            switch recognizer.state {
            case .began:
                let handle: SelectionHandle = recognizer.view === hostView.startHandle ? .start : .end
                guard parent.tracker.range(order: parent.blockOrder) != nil else { return }
                parent.tracker.beginHandleDrag(handle, order: parent.blockOrder)
                let grabbed = recognizer.view?.center ?? .zero
                let touch = recognizer.location(in: hostView.contentLayer)
                grabOffset = CGVector(dx: grabbed.x - touch.x, dy: grabbed.y - touch.y)
                let offset = grabOffset
                beginAppDrag { [weak recognizer, weak hostView] in
                    guard let recognizer, let hostView,
                          recognizer.state == .began || recognizer.state == .changed else { return nil }
                    let point = recognizer.location(in: hostView)
                    return CGPoint(x: point.x + offset.dx, y: point.y + offset.dy)
                }
                handleDragActive = true
            case .changed:
                guard handleDragActive else { return }
                trackAppDrag(to: CGPoint(x: point.x + grabOffset.dx, y: point.y + grabOffset.dy), in: hostView)
            case .ended, .cancelled, .failed:
                guard handleDragActive else { return }
                handleDragActive = false
                endAppDrag()
            default:
                break
            }
        }

        func beginAppDrag(pointProvider: @escaping () -> CGPoint?) {
            pendingNativeMenu?.cancel()
            menuPresenter?.dismiss()
            if dragPoint == nil, let scrollView = attachedScrollView {
                scrollWasEnabled = scrollView.isScrollEnabled
                scrollView.isScrollEnabled = false
            }
            dragPoint = pointProvider
        }

        /// Idempotent: drops any in-flight handle drag so a torn-down overlay can't leave scrolling disabled.
        func abortDrag() {
            if handleDragActive || nativeDragSwitched { parent.tracker.endSelection() }
            handleDragActive = false
            nativeDragSwitched = false
            hasStartedDragging = false
            nativeDrag = nil
            switchedNativeDrag = nil
            grabOffset = .zero
            autoScroller.stop()
            if dragPoint != nil { attachedScrollView?.isScrollEnabled = scrollWasEnabled }
            dragPoint = nil
            if let holder = hostView?.keyboardHolder, holder.isFirstResponder { _ = holder.resignFirstResponder() }
        }

        private func trackAppDrag(to point: CGPoint, in hostView: HostView) {
            if let location = resolveLocation(at: point, in: hostView) {
                parent.tracker.extendSelection(to: location)
                refreshHighlights(in: hostView)
            }
            updateAutoScroll(at: point, in: hostView)
        }

        private func endAppDrag() {
            parent.tracker.endSelection()
            let ended = dragPoint != nil
            abortDrag()
            if ended { presentMenuIfSelectionNonEmpty() }
        }

        // MARK: - Native handle drag leaving its block

        func installNativeObserver() {
            let observer = NativeHandleTouchObserver()
            observer.delegate = self
            observer.coordinateView = hostView
            observer.onBegan = { [weak self] point in self?.nativeTouchBegan(at: point) }
            observer.onMoved = { [weak self] point in self?.nativeTouchMoved(to: point) }
            observer.onEnded = { [weak self] in self?.nativeTouchEnded() }
            nativeObserver = observer
        }

        private func focusedTextView() -> (blockId: String, textView: UITextView)? {
            for blockId in parent.blockOrder.blockIds {
                if let textView = BlockTextViewRegistry.shared.textView(for: blockId), textView.isFirstResponder {
                    return (blockId, textView)
                }
            }
            return nil
        }

        private func nativeTouchBegan(at point: CGPoint) {
            nativeDrag = nil
            guard let hostView, !parent.tracker.isActive, !nativeDragSwitched,
                  let (blockId, textView) = focusedTextView(),
                  let range = textView.selectedTextRange, !range.isEmpty else { return }
            nativeDrag = NativeSelectionHandleDrag.begin(
                touch: point,
                blockId: blockId,
                selectedRange: textView.selectedRange,
                startCaret: textView.convert(textView.caretRect(for: range.start), to: hostView),
                endCaret: textView.convert(textView.caretRect(for: range.end), to: hostView),
                touchTarget: AppTheme.SelectionHandleMetrics.touchTarget
            )
            if let nativeDrag {
                grabOffset = CGVector(dx: nativeDrag.grabbedCaret.x - point.x, dy: nativeDrag.grabbedCaret.y - point.y)
            }
        }

        private func nativeTouchMoved(to point: CGPoint) {
            guard let hostView else { return }
            let target = CGPoint(x: point.x + grabOffset.dx, y: point.y + grabOffset.dy)
            if nativeDragSwitched {
                trackAppDrag(to: target, in: hostView)
                return
            }
            guard let drag = nativeDrag, let textView = BlockTextViewRegistry.shared.textView(for: drag.blockId) else { return }
            switchToAppSelection(drag, textView: textView, at: target, in: hostView)
        }

        private func switchToAppSelection(_ drag: NativeSelectionHandleDrag, textView: UITextView, at point: CGPoint, in hostView: HostView) {
            nativeDragSwitched = true
            nativeDrag = nil
            switchedNativeDrag = drag
            pendingNativeMenu?.cancel()
            parent.tracker.beginSelection(at: drag.anchor)
            cancelNativeTouches(in: textView)
            holdKeyboard()
            let offset = grabOffset
            beginAppDrag { [weak self] in
                self?.nativeObserver?.lastPoint.map { CGPoint(x: $0.x + offset.dx, y: $0.y + offset.dy) }
            }
            trackAppDrag(to: point, in: hostView)
        }

        // The focused row can scroll away mid-drag and the lazy list would drop it, closing the keyboard and shifting the text
        // under the finger; a stand-in input keeps the keyboard up until the drag ends.
        private func holdKeyboard() {
            guard focusedTextView() != nil, let holder = hostView?.keyboardHolder else { return }
            holder.becomeFirstResponder()
        }

        // Cycling the recognizers cancels the in-flight native handle gesture so it can't take focus back.
        private func cancelNativeTouches(in textView: UITextView) {
            for recognizer in textView.gestureRecognizers ?? [] where recognizer.isEnabled {
                recognizer.isEnabled = false
                recognizer.isEnabled = true
            }
        }

        private func nativeTouchEnded() {
            nativeDrag = nil
            guard nativeDragSwitched, let drag = switchedNativeDrag else { return }
            let textView = BlockTextViewRegistry.shared.textView(for: drag.blockId)
            if let range = parent.tracker.range(order: parent.blockOrder),
               let nativeRange = drag.nativeRange(for: range), let textView, textView.window != nil {
                parent.tracker.cancel()
                textView.becomeFirstResponder()
                textView.selectedRange = nativeRange
            } else {
                parent.onSelectionBegan()
            }
            endAppDrag()
        }

        // MARK: - A5: auto-scroll near the viewport edge

        private func updateAutoScroll(at point: CGPoint, in hostView: HostView) {
            let zone = CrossBlockSelectionAutoScrollZone.resolve(
                touchY: point.y,
                viewportHeight: hostView.bounds.height
            )
            guard zone.isActive else {
                autoScroller.stop()
                return
            }
            guard !autoScroller.isRunning else { return }
            autoScroller.start { [weak self] in
                self?.performAutoScrollTick() ?? false
            }
        }

        private func performAutoScrollTick() -> Bool {
            guard isDraggingSelection, let hostView, let point = dragPoint?() else { return false }

            let zone = CrossBlockSelectionAutoScrollZone.resolve(
                touchY: point.y,
                viewportHeight: hostView.bounds.height
            )
            guard zone.isActive else { return false }

            if let scrollView = hostView.findEnclosingOrSiblingScrollView() {
                scrollView.applyCrossBlockSelectionAutoScrollDelta(zone.contentOffsetDelta)
            }

            if let location = resolveLocation(at: point, in: hostView) {
                parent.tracker.extendSelection(to: location)
                refreshHighlights(in: hostView)
            }
            return true
        }
    }
}

/// Takes keyboard focus during a selection drag and ignores typing.
final class KeyboardHolderView: UIView, UIKeyInput {
    override var canBecomeFirstResponder: Bool { true }
    override var inputAccessoryView: UIView? { AccessoryToolbarCoordinator.shared.accessoryView }
    var hasText: Bool { false }
    func insertText(_ text: String) {}
    func deleteBackward() {}
}

/// Passes touches through except over a visible selection handle.
final class HandleHitTestingView: UIView {
    var handles: [UIView] = []

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        handles
            .filter { !$0.isHidden && $0.frame.contains(point) }
            .min { hypot($0.center.x - point.x, $0.center.y - point.y) < hypot($1.center.x - point.x, $1.center.y - point.y) }
    }
}

extension UITouch {
    var isOnSelectionHandle: Bool { view is SelectionHandleView }
}

final class SelectionHandleView: UIView {
    init() {
        let target = AppTheme.SelectionHandleMetrics.touchTarget
        let diameter = AppTheme.SelectionHandleMetrics.dotDiameter
        super.init(frame: CGRect(x: 0, y: 0, width: target, height: target))
        let dot = UIView(frame: CGRect(x: (target - diameter) / 2, y: (target - diameter) / 2, width: diameter, height: diameter))
        dot.backgroundColor = UIColor(AppTheme.Colors.accent)
        dot.layer.cornerRadius = diameter / 2
        dot.isUserInteractionEnabled = false
        addSubview(dot)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}

/// Claims the touch the moment it lands so the scroll view and text views beneath don't also act on it.
final class HandleDragRecognizer: UIGestureRecognizer {
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .possible, touches.count == 1 else { return }
        state = .began
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed else { return }
        state = .changed
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed else { return }
        state = .ended
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard state == .began || state == .changed else { return }
        state = .cancelled
    }
}

/// Watches one finger without ever recognizing, so native text interaction is untouched.
final class NativeHandleTouchObserver: UIGestureRecognizer {
    var onBegan: ((CGPoint) -> Void)?
    var onMoved: ((CGPoint) -> Void)?
    var onEnded: (() -> Void)?
    private(set) var lastPoint: CGPoint?
    private(set) var trackedTouch: UITouch?

    weak var coordinateView: UIView?

    private func point(of touch: UITouch) -> CGPoint? {
        coordinateView.map { touch.location(in: $0) }
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        guard trackedTouch == nil, touches.count == 1, let touch = touches.first, let point = point(of: touch) else { return }
        trackedTouch = touch
        lastPoint = point
        onBegan?(point)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let touch = trackedTouch, touches.contains(touch), let point = point(of: touch) else { return }
        lastPoint = point
        onMoved?(point)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        finishIfTracked(in: touches)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        finishIfTracked(in: touches)
    }

    override func reset() {
        super.reset()
        trackedTouch = nil
        lastPoint = nil
    }

    private func finishIfTracked(in touches: Set<UITouch>) {
        guard let touch = trackedTouch, touches.contains(touch) else { return }
        onEnded?()
        trackedTouch = nil
        lastPoint = nil
        state = .failed
    }
}
