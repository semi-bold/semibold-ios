import Testing
import SwiftUI
import UIKit
import UniformTypeIdentifiers

@testable import semibold

@MainActor
struct PlainTextClipboardTests {
    // A private pasteboard avoids the system paste-permission prompt and leaves the user's clipboard alone.
    private let pb = UIPasteboard.withUniqueName()

    private final class Box {
        var text = ""
        var coordinator: ParagraphTextField.Coordinator?
    }

    private func makeSUT(_ initial: String) -> (IndentableTextView, Box) {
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
        let textView = IndentableTextView()
        textView.pasteboard = pb
        box.coordinator = field.makeCoordinator()
        textView.delegate = box.coordinator
        textView.font = .systemFont(ofSize: 17)
        textView.text = initial
        field.restyle(textView)
        return (textView, box)
    }

    private func assertPlainOnly(_ expected: String) {
        let types = pb.types
        #expect(pb.string == expected)
        for forbidden in ["public.rtf", "com.apple.flat-rtfd", "com.apple.rtfd", "public.html",
                          "com.apple.uikit.attributedstring"] {
            #expect(!types.contains(forbidden))
        }
        #expect(types.allSatisfy { UTType($0)?.conforms(to: .plainText) == true })
    }

    @Test("copy over a styled span puts only delimited plain text on the pasteboard")
    func copyPlain() {
        let (tv, box) = makeSUT("x **bold** y")
        tv.selectedRange = NSRange(location: 2, length: 8)
        tv.copy(nil)
        assertPlainOnly("**bold**")
        #expect(box.text == "x **bold** y")
    }

    @Test("cut puts plain text on the pasteboard and removes the selection through the edit path")
    func cutPlain() {
        let (tv, box) = makeSUT("x **bold** y")
        tv.selectedRange = NSRange(location: 2, length: 8)
        tv.cut(nil)
        assertPlainOnly("**bold**")
        #expect(tv.text == "x  y")
        #expect(box.text == "x  y")
        #expect(tv.selectedRange == NSRange(location: 2, length: 0))
    }

    @Test("pasting rich text inserts plain text in the base style")
    func pasteRich() {
        let rich = NSAttributedString(string: "zz", attributes: [
            .font: UIFont(name: "Courier", size: 30)!, .foregroundColor: UIColor.red
        ])
        pb.setItems([[
            UTType.rtf.identifier: try! rich.data(
                from: NSRange(location: 0, length: 2),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]),
            UTType.utf8PlainText.identifier: "zz"
        ]])
        let (tv, box) = makeSUT("ab")
        tv.selectedRange = NSRange(location: 1, length: 0)
        tv.paste(nil)
        #expect(box.text == "azzb")
        let font = tv.textStorage.attribute(.font, at: 1, effectiveRange: nil) as? UIFont
        let base = tv.textStorage.attribute(.font, at: 0, effectiveRange: nil) as? UIFont
        #expect(font == base)
        #expect(tv.textStorage.attribute(.foregroundColor, at: 1, effectiveRange: nil) as? UIColor
                == tv.textStorage.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor)
    }
}
