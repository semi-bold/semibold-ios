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
            selectionToApply: .constant(nil)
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

    @Test("a stale external push and restyle mid-composition leave the marked text intact")
    func compositionSurvivesStalePush() {
        let (tv, field, box) = makeSUT("**ab**")
        tv.selectedRange = NSRange(location: 6, length: 0)
        tv.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        #expect(tv.markedTextRange != nil)
        #expect(tv.text == "**ab**ㄱ")

        box.text = "**ab**"
        field.replaceText(in: tv, coordinator: box.coordinator)
        field.restyle(tv)
        #expect(tv.markedTextRange != nil)
        #expect(tv.text == "**ab**ㄱ")

        tv.setMarkedText("가", selectedRange: NSRange(location: 1, length: 0))
        #expect(tv.markedTextRange != nil)
        tv.setMarkedText("각", selectedRange: NSRange(location: 1, length: 0))
        tv.unmarkText()
        #expect(tv.markedTextRange == nil)
        #expect(box.coordinator?.deferredExternalText == nil)
        #expect(tv.text == "**ab**")
        #expect(box.text == "**ab**")
        #expect(isBold(tv, at: 3))
    }

    @Test("composition without a push commits the syllable and styles it")
    func compositionCommits() {
        let (tv, _, box) = makeSUT("**ab**")
        tv.selectedRange = NSRange(location: 6, length: 0)
        tv.setMarkedText("각", selectedRange: NSRange(location: 1, length: 0))
        tv.unmarkText()
        #expect(tv.text == "**ab**각")
        #expect(box.text == "**ab**각")
        #expect(tv.selectedRange == NSRange(location: 7, length: 0))
        #expect(!isBold(tv, at: 6))
        #expect(isBold(tv, at: 3))
    }

    @Test("an external push during composition is applied to view and binding once it ends")
    func deferredPush() {
        let (tv, field, box) = makeSUT("hello")
        tv.selectedRange = NSRange(location: 5, length: 0)
        tv.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        box.text = "**xy**"
        field.replaceText(in: tv, coordinator: box.coordinator)
        #expect(tv.text == "helloㄱ")
        tv.unmarkText()
        #expect(tv.text == "**xy**")
        #expect(box.text == "**xy**")
        #expect(isBold(tv, at: 3))
    }

    @Test("composing inside a bold span is styled bold once it commits")
    func compositionInsideSpan() {
        let (tv, field, _) = makeSUT("**ab**")
        tv.selectedRange = NSRange(location: 4, length: 0)
        tv.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        field.restyle(tv)
        tv.setMarkedText("가", selectedRange: NSRange(location: 1, length: 0))
        #expect(tv.markedTextRange != nil)
        tv.unmarkText()
        #expect(tv.text == "**ab가**")
        #expect(tv.selectedRange == NSRange(location: 5, length: 0))
        #expect(isBold(tv, at: 4))
        #expect(isBold(tv, at: 2))
    }

    @Test("an external push applies normally once composition has ended")
    func pushAfterComposition() {
        let (tv, field, box) = makeSUT("a")
        tv.selectedRange = NSRange(location: 1, length: 0)
        tv.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        tv.unmarkText()
        box.text = "zz"
        field.replaceText(in: tv)
        #expect(tv.text == "zz")
    }
}

@MainActor
struct ParagraphTextFieldRequestedSelectionTests {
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
            selectionToApply: .constant(nil)
        )
        let coordinator = field.makeCoordinator()
        let textView = IndentableTextView()
        box.coordinator = coordinator
        textView.delegate = coordinator
        textView.text = initial
        return (textView, field, box)
    }

    @Test("a requested selection lands on the same text after an external replace")
    func appliesAfterReplace() throws {
        let (tv, field, box) = makeSUT("x")
        tv.selectedRange = NSRange(location: 0, length: 1)
        box.text = "**x**"
        field.replaceText(in: tv, coordinator: box.coordinator)
        field.applyRequestedSelection(NSRange(location: 2, length: 1), to: tv, coordinator: try #require(box.coordinator))
        #expect(tv.selectedRange == NSRange(location: 2, length: 1))
    }

    @Test("a requested selection during composition is applied once the deferred text lands")
    func appliesAfterDeferredComposition() throws {
        let (tv, field, box) = makeSUT("x")
        let coordinator = try #require(box.coordinator)
        tv.selectedRange = NSRange(location: 1, length: 0)
        tv.setMarkedText("ㄱ", selectedRange: NSRange(location: 1, length: 0))
        box.text = "**x**"
        field.replaceText(in: tv, coordinator: coordinator)
        field.applyRequestedSelection(NSRange(location: 2, length: 1), to: tv, coordinator: coordinator)
        #expect(tv.text == "xㄱ")
        tv.unmarkText()
        #expect(tv.text == "**x**")
        #expect(tv.selectedRange == NSRange(location: 2, length: 1))
        #expect(coordinator.deferredSelection == nil)
    }

    @Test("an out-of-range request is clamped")
    func clamps() {
        let (tv, _, _) = makeSUT("ab")
        ParagraphTextField.applySelection(NSRange(location: 1, length: 9), to: tv)
        #expect(tv.selectedRange == NSRange(location: 1, length: 1))
    }

    @Test("a zero-length request places the caret like the old offset path")
    func zeroLengthCaret() throws {
        let (tv, field, box) = makeSUT("hello")
        field.applyRequestedSelection(NSRange(location: 3, length: 0), to: tv, coordinator: try #require(box.coordinator))
        #expect(tv.selectedRange == NSRange(location: 3, length: 0))
    }
}

@MainActor
struct IndentableTextViewBuiltInFormattingTests {
    @Test("built-in bold/italic/underline actions are unavailable on a text view ")
    func builtInTogglesUnavailable() {
        let tv = IndentableTextView()
        tv.text = "hello"
        #expect(!tv.allowsEditingTextAttributes)
        for action in [#selector(UIResponder.toggleBoldface(_:)), #selector(UIResponder.toggleItalics(_:)), #selector(UIResponder.toggleUnderline(_:))] {
            #expect(!tv.canPerformAction(action, withSender: nil))
        }
    }
}

@MainActor
struct NativeEditMenuSuppressionTests {
    @Test("the text view's delegate returns an empty menu so the system menu never shows")
    func emptyMenu() throws {
        let field = ParagraphTextField(
            blockId: "b", text: .constant("hi"), onTextChange: { _ in }, onEnter: { _ in },
            onBackspaceAtStart: {}, selectionToApply: .constant(nil)
        )
        let coordinator = field.makeCoordinator()
        let tv = IndentableTextView()
        let menu = coordinator.textView(tv, editMenuForTextIn: NSRange(location: 0, length: 2), suggestedActions: [UIAction(title: "x") { _ in }])
        #expect(try #require(menu).children.isEmpty)
    }

    @Test("copy stays available to keyboard shortcuts")
    func shortcutsStillAvailable() {
        let tv = IndentableTextView()
        tv.text = "hello"
        tv.selectedRange = NSRange(location: 0, length: 5)
        #expect(tv.canPerformAction(#selector(UIResponder.copy(_:)), withSender: nil))
    }
}
