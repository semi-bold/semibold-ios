import UIKit

enum CrossBlockSelectionHitTester {
    static func location(
        forPoint point: CGPoint,
        in coordinateSpace: UIView,
        candidates: [(blockId: String, textView: UITextView)]
    ) -> DocumentTextLocation? {
        guard !candidates.isEmpty else { return nil }

        let framedCandidates = candidates.map { candidate in
            (
                blockId: candidate.blockId,
                textView: candidate.textView,
                frame: candidate.textView.convert(candidate.textView.bounds, to: coordinateSpace)
            )
        }

        let containingBlock = framedCandidates.first { point.y >= $0.frame.minY && point.y <= $0.frame.maxY }
        let chosenBlock = containingBlock ?? framedCandidates.min(by: {
            verticalDistance(from: point, to: $0.frame) < verticalDistance(from: point, to: $1.frame)
        })
        guard let chosenBlock else { return nil }

        let localPoint = coordinateSpace.convert(point, to: chosenBlock.textView)
        let clampedPoint = CGPoint(
            x: min(max(localPoint.x, 0), max(chosenBlock.textView.bounds.width, 0)),
            y: min(max(localPoint.y, 0), max(chosenBlock.textView.bounds.height, 0))
        )

        guard let position = chosenBlock.textView.closestPosition(to: clampedPoint) else { return nil }
        let offset = chosenBlock.textView.offset(from: chosenBlock.textView.beginningOfDocument, to: position)
        return DocumentTextLocation(blockId: chosenBlock.blockId, offset: offset)
    }

    private static func verticalDistance(from point: CGPoint, to frame: CGRect) -> CGFloat {
        if point.y < frame.minY { return frame.minY - point.y }
        if point.y > frame.maxY { return point.y - frame.maxY }
        return 0
    }
}
