import Foundation
import Testing
import UIKit

@testable import semibold

@MainActor
struct IndentableTextViewSelectionBroadcastTests {
    @Test("selection broadcasts only when the range changes, and again after the text is replaced")
    func broadcastsOnlyOnChange() {
        let textView = IndentableTextView()
        textView.text = "hello world"
        var count = 0
        let observer = NotificationCenter.default.addObserver(
            forName: .blockTextSelectionDidChange, object: textView, queue: nil
        ) { _ in count += 1 }
        defer { NotificationCenter.default.removeObserver(observer) }

        textView.selectedTextRange = textView.textRange(from: textView.position(from: textView.beginningOfDocument, offset: 2)!, to: textView.position(from: textView.beginningOfDocument, offset: 5)!)
        #expect(count == 1)
        textView.selectedTextRange = textView.textRange(from: textView.position(from: textView.beginningOfDocument, offset: 2)!, to: textView.position(from: textView.beginningOfDocument, offset: 5)!)
        #expect(count == 1)
        textView.selectedTextRange = textView.textRange(from: textView.position(from: textView.beginningOfDocument, offset: 1)!, to: textView.position(from: textView.beginningOfDocument, offset: 5)!)
        #expect(count == 2)

        textView.text = "hello world"
        textView.selectedTextRange = textView.textRange(from: textView.position(from: textView.beginningOfDocument, offset: 1)!, to: textView.position(from: textView.beginningOfDocument, offset: 5)!)
        #expect(count == 3)
    }
}
