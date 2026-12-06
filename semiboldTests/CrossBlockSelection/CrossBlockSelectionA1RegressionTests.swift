import Testing
import UIKit

@testable import semibold

@MainActor
struct CrossBlockSelectionA1RegressionTests {
    private func makeBlockTextView(text: String = "Hello world") -> IndentableTextView {
        let textView = IndentableTextView()
        textView.text = text
        textView.isScrollEnabled = false
        textView.textContainerInset = .zero
        textView.textContainer.lineFragmentPadding = 0
        return textView
    }

    @Test("A block's text view is both selectable and editable — required for a native long-press to place a caret at all")
    func blockTextViewIsSelectableAndEditable() {
        let textView = makeBlockTextView()

        #expect(textView.isSelectable == true)
        #expect(textView.isEditable == true)
    }

    @Test("IndentableTextView installs no extra gesture recognizers beyond plain UITextView's own — nothing intercepts the native long-press-to-caret gesture before UIKit sees it")
    func indentableTextViewAddsNoExtraGestureRecognizers() {
        let plainTextView = UITextView()
        plainTextView.text = "Hello world"

        let blockTextView = makeBlockTextView()

        let plainRecognizerTypes = (plainTextView.gestureRecognizers ?? [])
            .map { String(describing: type(of: $0)) }
            .sorted()
        let blockRecognizerTypes = (blockTextView.gestureRecognizers ?? [])
            .map { String(describing: type(of: $0)) }
            .sorted()

        #expect(!plainRecognizerTypes.isEmpty) // sanity check the comparison below is non-vacuous
        #expect(blockRecognizerTypes == plainRecognizerTypes)
    }
}
