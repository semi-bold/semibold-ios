import SwiftUI
import UIKit

struct CrossBlockSelectionCancelCatcher: UIViewRepresentable {
    var tracker: CrossBlockSelectionTracker

    func makeUIView(context: Context) -> AnchorView {
        let view = AnchorView()
        view.coordinator = context.coordinator
        return view
    }

    func updateUIView(_ uiView: AnchorView, context: Context) {
        context.coordinator.tracker = tracker
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(tracker: tracker)
    }

    static func dismantleUIView(_ uiView: AnchorView, coordinator: Coordinator) {
        coordinator.detach()
    }

    final class AnchorView: UIView {
        weak var coordinator: Coordinator?

        override init(frame: CGRect) {
            super.init(frame: frame)
            isHidden = true
            isUserInteractionEnabled = false
            backgroundColor = .clear
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        override func didMoveToWindow() {
            super.didMoveToWindow()
            coordinator?.attach(to: window)
        }
    }

    @MainActor
    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var tracker: CrossBlockSelectionTracker

        private(set) weak var attachedWindow: UIWindow?

        private(set) var recognizer: UITapGestureRecognizer?

        init(tracker: CrossBlockSelectionTracker) {
            self.tracker = tracker
        }

        func attach(to window: UIWindow?) {
            detach()
            guard let window else { return }
            let recognizer = UITapGestureRecognizer(target: self, action: #selector(handleTap))
            recognizer.cancelsTouchesInView = false
            recognizer.delegate = self
            window.addGestureRecognizer(recognizer)
            self.recognizer = recognizer
            attachedWindow = window
        }

        func detach() {
            if let recognizer, let attachedWindow {
                attachedWindow.removeGestureRecognizer(recognizer)
            }
            recognizer = nil
            attachedWindow = nil
        }

        func gestureRecognizer(
            _ gestureRecognizer: UIGestureRecognizer,
            shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
        ) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            !touch.isOnSelectionHandle
        }

        @objc func handleTap() {
            guard tracker.isActive, !tracker.isDragging, !tracker.ignoresCancelTaps else { return }
            tracker.cancel()
        }
    }
}
