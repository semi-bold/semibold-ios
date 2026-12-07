import Testing
import SwiftUI
import UIKit

@testable import semibold

@MainActor
struct ParagraphTextFieldCaretTests {
    private final class Box {
        var text = ""
        var coordinator: ParagraphTextField.Coordinator?
    }

    private func makeSUT(_ initial: String) -> (IndentableTextView, ParagraphTextField, Box) {
        let box = Box()
        box.text = initial
        let field = ParagraphTextField(
            blockId: "b",
            text: Binding(get: { box.text }, set: { box.text = $0 }),
            onTextChange: { _ in },
            onEnter: { _ in },
            onBackspaceAtStart: {},
            cursorOffsetToApply: .constant(nil)
        )
        let coordinator = field.makeCoordinator()
        let textView = IndentableTextView()
        box.coordinator = coordinator
        textView.delegate = coordinator
        textView.font = .systemFont(ofSize: 17)
        textView.text = initial
        field.restyle(textView)
        return (textView, field, box)
    }

    private func isBold(_ tv: UITextView, at i: Int) -> Bool {
        let font = tv.textStorage.attribute(.font, at: i, effectiveRange: nil) as? UIFont
        return font?.fontDescriptor.symbolicTraits.contains(.traitBold) == true
    }

    private func type(_ tv: UITextView, _ s: String, at location: Int) {
        tv.selectedRange = NSRange(location: location, length: 0)
        tv.insertText(s)
    }

    @Test("typing before a bold span keeps the caret after the typed text and the span bold")
    func typeBefore() {
        let (tv, _, box) = makeSUT("**ab**")
        type(tv, "x", at: 0)
        #expect(tv.selectedRange == NSRange(location: 1, length: 0))
        #expect(box.text == "x**ab**")
        #expect(!isBold(tv, at: 0))
        #expect(isBold(tv, at: 3))
    }

    @Test("typing inside a bold span keeps the caret and the new character bold")
    func typeInside() {
        let (tv, _, _) = makeSUT("**ab**")
        type(tv, "x", at: 3)
        #expect(tv.selectedRange == NSRange(location: 4, length: 0))
        #expect(isBold(tv, at: 3))
    }

    @Test("typing after a bold span is not bold and the caret stays")
    func typeAfter() {
        let (tv, _, _) = makeSUT("**ab**")
        type(tv, "x", at: 6)
        #expect(tv.selectedRange == NSRange(location: 7, length: 0))
        #expect(!isBold(tv, at: 6))
        tv.insertText("y")
        #expect(tv.selectedRange == NSRange(location: 8, length: 0))
        #expect(!isBold(tv, at: 7))
    }

    @Test("typing the closing delimiter bolds the content immediately")
    func closeSpan() {
        let (tv, _, _) = makeSUT("**ab*")
        #expect(!isBold(tv, at: 2))
        type(tv, "*", at: 5)
        #expect(tv.selectedRange == NSRange(location: 6, length: 0))
        #expect(isBold(tv, at: 2))
    }

    @Test("deleting a delimiter un-bolds and deleting in the middle keeps the caret")
    func deleteEdits() {
        let (tv, _, box) = makeSUT("**ab**")
        tv.selectedRange = NSRange(location: 6, length: 0)
        tv.deleteBackward()
        #expect(box.text == "**ab*")
        #expect(tv.selectedRange == NSRange(location: 5, length: 0))
        #expect(!isBold(tv, at: 2))

        tv.insertText("*")
        #expect(isBold(tv, at: 2))
        tv.selectedRange = NSRange(location: 3, length: 0)
        tv.deleteBackward()
        #expect(box.text == "**b**")
        #expect(tv.selectedRange == NSRange(location: 2, length: 0))
        #expect(isBold(tv, at: 2))
    }

    @Test("an external text push keeps the caret in place, clamped to the new length")
    func updateKeepsCaret() {
        let (tv, field, box) = makeSUT("hello")
        tv.selectedRange = NSRange(location: 2, length: 0)
        box.text = "hello!"
        field.replaceText(in: tv)
        #expect(tv.selectedRange == NSRange(location: 2, length: 0))
        box.text = "h"
        field.replaceText(in: tv)
        #expect(tv.selectedRange == NSRange(location: 1, length: 0))
    }
}
