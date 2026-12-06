import UIKit

enum CrossBlockSelectionAutoScrollZone: Equatable {
    case none
    case top(speed: CGFloat)
    case bottom(speed: CGFloat)

    var isActive: Bool { self != .none }

    static let defaultEdgeThickness: CGFloat = AppTheme.Spacing.xxl

    static let defaultMaxSpeed: CGFloat = 14

    static func resolve(
        touchY: CGFloat,
        viewportHeight: CGFloat,
        edgeThickness: CGFloat = defaultEdgeThickness,
        maxSpeed: CGFloat = defaultMaxSpeed
    ) -> CrossBlockSelectionAutoScrollZone {
        guard viewportHeight > 0, edgeThickness > 0, maxSpeed > 0 else { return .none }

        if touchY < 0 { return .top(speed: maxSpeed) }
        if touchY > viewportHeight { return .bottom(speed: maxSpeed) }

        if touchY <= edgeThickness {
            let depth = (edgeThickness - touchY) / edgeThickness
            return .top(speed: maxSpeed * depth)
        }
        if touchY >= viewportHeight - edgeThickness {
            let depth = (touchY - (viewportHeight - edgeThickness)) / edgeThickness
            return .bottom(speed: maxSpeed * depth)
        }
        return .none
    }

    var contentOffsetDelta: CGFloat {
        switch self {
        case .none: return 0
        case .top(let speed): return -speed
        case .bottom(let speed): return speed
        }
    }
}

extension UIScrollView {
    func applyCrossBlockSelectionAutoScrollDelta(_ delta: CGFloat) {
        guard delta != 0 else { return }
        let maxOffsetY = max(0, contentSize.height - bounds.height)
        let newOffsetY = min(max(contentOffset.y + delta, 0), maxOffsetY)
        guard newOffsetY != contentOffset.y else { return }
        setContentOffset(CGPoint(x: contentOffset.x, y: newOffsetY), animated: false)
    }
}

@MainActor
final class CrossBlockSelectionAutoScroller {
    static let tickInterval: Duration = .milliseconds(33) // ~30 ticks/sec

    private var loopTask: Task<Void, Never>?

    var isRunning: Bool { loopTask != nil }

    func start(tickInterval: Duration = tickInterval, onTick: @escaping () -> Bool) {
        guard loopTask == nil else { return }
        loopTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                guard onTick() else { break }
                try? await Task.sleep(for: tickInterval)
            }
            self?.loopTask = nil
        }
    }

    func stop() {
        loopTask?.cancel()
        loopTask = nil
    }
}

extension UIView {
    func findEnclosingOrSiblingScrollView(maxAncestorHops: Int = 8) -> UIScrollView? {
        var candidate: UIView? = self
        var hopsRemaining = maxAncestorHops
        while let current = candidate, hopsRemaining > 0 {
            if let found = current.firstScrollViewInSubtree() {
                return found
            }
            candidate = current.superview
            hopsRemaining -= 1
        }
        return nil
    }

    private func firstScrollViewInSubtree() -> UIScrollView? {
        if let scrollView = self as? UIScrollView, !(self is UITextView) { return scrollView }
        for subview in subviews {
            if let found = subview.firstScrollViewInSubtree() {
                return found
            }
        }
        return nil
    }
}
