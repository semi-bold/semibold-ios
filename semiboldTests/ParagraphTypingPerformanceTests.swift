import Testing
import SwiftUI
import UIKit

@testable import semibold

@MainActor
struct ParagraphTypingPerformanceTests {
    private final class Box {
        var text = ""
        var coordinator: ParagraphTextField.Coordinator?
    }

    private static let boldIndex = 8

    private static func longText(length: Int) -> String {
        let unit = "한글 문장 **굵은 글씨** and *italic* with `code` 그리고 [링크](https://example.com) plain text. "
        var result = ""
        while result.utf16.count < length { result += unit }
        return String(result.prefix(length))
    }

    private func makeTextView(_ initial: String) -> (IndentableTextView, Box) {
        let box = Box()
        box.text = initial
        let field = ParagraphTextField(
            blockId: "perf",
            text: Binding(get: { box.text }, set: { box.text = $0 }),
            onTextChange: { _ in },
            onEnter: { _ in },
            onBackspaceAtStart: {},
            cursorOffsetToApply: .constant(nil)
        )
        let coordinator = field.makeCoordinator()
        box.coordinator = coordinator
        let textView = IndentableTextView()
        textView.delegate = coordinator
        textView.frame = CGRect(x: 0, y: 0, width: 370, height: 800)
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        textView.font = field.baseFont
        textView.text = initial
        field.restyle(textView)
        return (textView, box)
    }

    private func millis(_ d: Duration) -> Double {
        Double(d.components.seconds) * 1000 + Double(d.components.attoseconds) / 1e15
    }

    private func isBold(_ tv: UITextView, at i: Int) -> Bool {
        let font = tv.textStorage.attribute(.font, at: i, effectiveRange: nil) as? UIFont
        return font?.fontDescriptor.symbolicTraits.contains(.traitBold) == true
    }

    private func typeKeystrokes(length: Int, middle: Bool, count: Int = 100) -> (mean: Double, max: Double) {
        let initial = Self.longText(length: length)
        let (tv, box) = makeTextView(initial)
        let clock = ContinuousClock()
        var samples: [Double] = []
        for i in 0..<count {
            let location = middle ? tv.text.utf16.count / 2 : tv.text.utf16.count
            tv.selectedRange = NSRange(location: location, length: 0)
            let t = clock.measure {
                tv.insertText(i % 3 == 0 ? "가" : "a")
                tv.layoutManager.ensureLayout(for: tv.textContainer)
            }
            samples.append(millis(t))
        }
        #expect(box.text.utf16.count == initial.utf16.count + count)
        #expect(isBold(tv, at: Self.boldIndex))
        return (samples.reduce(0, +) / Double(samples.count), samples.max() ?? 0)
    }

    @Test("per-keystroke cost, including layout, stays far below a frame on long blocks")
    func keystrokeCost() {
        for length in [500, 2000] {
            for middle in [false, true] {
                let r = typeKeystrokes(length: length, middle: middle)
                #expect(r.mean < 50)
            }
        }
    }
}
