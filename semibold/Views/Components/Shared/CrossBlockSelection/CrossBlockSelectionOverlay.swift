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
        private let startHandle = SelectionHandleView()
        private let endHandle = SelectionHandleView()

        override init(frame: CGRect) {
            super.init(frame: frame)
            addSubview(startHandle)
            addSubview(endHandle)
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
                insertSubview(highlightView, belowSubview: startHandle)
                highlightViews.append(highlightView)
            }

            startHandle.isHidden = false
            startHandle.center = CGPoint(x: firstRect.minX, y: firstRect.minY)
            endHandle.isHidden = false
            endHandle.center = CGPoint(x: lastRect.maxX, y: lastRect.maxY)
            bringSubviewToFront(startHandle)
            bringSubviewToFront(endHandle)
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
        private weak var attachedScrollView: UIScrollView?

        private let autoScroller = CrossBlockSelectionAutoScroller()

        private var pressDownPoint: CGPoint?
        private var hasStartedDragging = false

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
            let candidates = parent.blockOrder.blockIds.compactMap { blockId -> (blockId: String, textView: UITextView)? in
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId) else { return nil }
                return (blockId, textView)
            }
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

        private func presentEmptyCaretMenu(expecting caret: EmptyCaretMenuTrigger.Caret) {
            guard let hostView, focusedCaret() == caret,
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

        private func scheduleEmptyCaretMenu(for caret: EmptyCaretMenuTrigger.Caret) {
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

        private func presentCaretMenuAfterLongPress(at point: CGPoint, in hostView: HostView) {
            guard EmptyCaretMenuTrigger.shouldPresentAfterLongPress(
                didDrag: false,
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

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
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
            guard let hostView, let recognizer, let tapRecognizer else { return }
            guard hostView.window != nil else {
                detachRecognizer()
                return
            }
            guard let scrollView = hostView.findEnclosingOrSiblingScrollView(),
                  scrollView !== attachedScrollView else { return }
            detachRecognizer()
            scrollView.addGestureRecognizer(recognizer)
            scrollView.addGestureRecognizer(tapRecognizer)
            attachedScrollView = scrollView
        }

        func detachRecognizer() {
            if let recognizer {
                attachedScrollView?.removeGestureRecognizer(recognizer)
            }
            if let tapRecognizer {
                attachedScrollView?.removeGestureRecognizer(tapRecognizer)
            }
            attachedScrollView = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        @objc func handleLongPress(_ recognizer: UILongPressGestureRecognizer) {
            guard let hostView else { return }
            let point = recognizer.location(in: hostView)

            switch recognizer.state {
            case .began:
                longPressRecognizedInTouch = true
                pressDownPoint = point
                hasStartedDragging = false

            case .changed:
                guard let pressDownPoint else { return }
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
                    parent.onSelectionBegan()
                }
                guard let currentLocation = resolveLocation(at: point, in: hostView) else { return }
                parent.tracker.extendSelection(to: currentLocation)
                refreshHighlights(in: hostView)
                updateAutoScroll(at: point, in: hostView)

            case .ended, .cancelled, .failed:
                if hasStartedDragging {
                    parent.tracker.endSelection()
                    presentMenuIfSelectionNonEmpty()
                } else if recognizer.state == .ended {
                    presentCaretMenuAfterLongPress(at: pressDownPoint ?? point, in: hostView)
                }
                pressDownPoint = nil
                hasStartedDragging = false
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
            let candidates = parent.blockOrder.blockIds.compactMap { blockId -> (blockId: String, textView: UITextView)? in
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId) else { return nil }
                return (blockId, textView)
            }
            let highlights = CrossBlockSelectionHighlightGeometry.highlights(
                for: range, order: parent.blockOrder, candidates: candidates, in: hostView
            )
            hostView.render(highlights: highlights)
        }

        private func resolveLocation(at point: CGPoint, in coordinateSpace: UIView) -> DocumentTextLocation? {
            let candidates = parent.blockOrder.blockIds.compactMap { blockId -> (blockId: String, textView: UITextView)? in
                guard let textView = BlockTextViewRegistry.shared.textView(for: blockId) else { return nil }
                return (blockId, textView)
            }
            return CrossBlockSelectionHitTester.location(forPoint: point, in: coordinateSpace, candidates: candidates)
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
            guard
                hasStartedDragging,
                let hostView,
                let recognizer,
                recognizer.state == .began || recognizer.state == .changed
            else { return false }

            let point = recognizer.location(in: hostView)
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

private final class SelectionHandleView: UIView {
    init() {
        let diameter: CGFloat = 14
        super.init(frame: CGRect(x: 0, y: 0, width: diameter, height: diameter))
        backgroundColor = UIColor(AppTheme.Colors.accent)
        layer.cornerRadius = diameter / 2
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
}
