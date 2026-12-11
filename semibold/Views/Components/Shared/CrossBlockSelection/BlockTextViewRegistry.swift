import UIKit

final class BlockTextViewRegistry {
    static let shared = BlockTextViewRegistry()

    private init() {}

    private var textViewsByBlockId: [String: WeakTextViewBox] = [:]

    func register(blockId: String, textView: UITextView) {
        textViewsByBlockId[blockId] = WeakTextViewBox(textView)
    }

    func unregister(blockId: String) {
        textViewsByBlockId.removeValue(forKey: blockId)
    }

    func contains(_ textView: UITextView) -> Bool {
        textViewsByBlockId.values.contains { $0.textView === textView }
    }

    func textView(for blockId: String) -> UITextView? {
        textViewsByBlockId[blockId]?.textView
    }
}

private final class WeakTextViewBox {
    weak var textView: UITextView?
    init(_ textView: UITextView) { self.textView = textView }
}
