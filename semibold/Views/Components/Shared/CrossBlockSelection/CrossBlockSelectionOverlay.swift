import SwiftUI
import UIKit

struct CrossBlockSelectionOverlay: UIViewRepresentable {
    var tracker: CrossBlockSelectionTracker
    var blockOrder: BlockOrder
    var onSelectionBegan: () -> Void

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
        return view
    }

    func updateUIView(_ uiView: HostView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.attachRecognizerIfNeeded()
        context.coordinator.refreshHighlights(in: uiView)
    }

    static func dismantleUIView(_ uiView: HostView, coordinator: Coordinator) {
        coordinator.detachRecognizer()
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
        private weak var attachedScrollView: UIScrollView?

        private let autoScroller = CrossBlockSelectionAutoScroller()

        private var pressDownPoint: CGPoint?
        private var hasStartedDragging = false

        let dragThreshold: CGFloat = 10

        init(_ parent: CrossBlockSelectionOverlay) {
            self.parent = parent
        }

        func attachRecognizerIfNeeded() {
            guard let hostView, let recognizer else { return }
            guard hostView.window != nil else {
                detachRecognizer()
                return
            }
            guard let scrollView = hostView.findEnclosingOrSiblingScrollView(),
                  scrollView !== attachedScrollView else { return }
            detachRecognizer()
            scrollView.addGestureRecognizer(recognizer)
            attachedScrollView = scrollView
        }

        func detachRecognizer() {
            if let recognizer {
                attachedScrollView?.removeGestureRecognizer(recognizer)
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
                pressDownPoint = point
                hasStartedDragging = false

            case .changed:
                guard let pressDownPoint else { return }
                if !hasStartedDragging {
                    let distance = hypot(point.x - pressDownPoint.x, point.y - pressDownPoint.y)
                    guard distance >= dragThreshold else { return }
                    hasStartedDragging = true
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
