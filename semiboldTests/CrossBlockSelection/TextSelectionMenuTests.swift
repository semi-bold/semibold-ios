import Foundation
import Testing

@testable import semibold

struct TextSelectionMenuTests {
    private let order = BlockOrder(blockIds: ["a", "b", "c"])

    private func location(_ blockId: String, _ offset: Int) -> DocumentTextLocation {
        DocumentTextLocation(blockId: blockId, offset: offset)
    }

    @Test("selection menu lists copy, cut, paste, select all, bold, italic in Figma order")
    func selectionItemOrder() {
        #expect(TextSelectionMenuConfiguration.selection.items == [.copy, .cut, .paste, .selectAll, .bold, .italic])
    }

    @Test("empty-caret menu lists paste, select, select all")
    func emptyCaretItemOrder() {
        #expect(TextSelectionMenuConfiguration.emptyCaret.items == [.paste, .select, .selectAll])
    }

    @Test("a non-empty drag selection resolves with no native source")
    func trackerSelectionResolves() {
        let range = CrossBlockSelectionRange(start: location("a", 1), end: location("c", 2))
        let resolved = TextSelectionMenuSelection.resolve(trackerRange: range, order: order, nativeSelection: { _ in nil })
        #expect(resolved == TextSelectionMenuSelection(range: range, nativeBlockId: nil))
    }

    @Test("a collapsed drag selection and no native selection resolves to nothing")
    func collapsedResolvesToNothing() {
        let collapsed = CrossBlockSelectionRange(start: location("a", 1), end: location("a", 1))
        #expect(TextSelectionMenuSelection.resolve(trackerRange: collapsed, order: order, nativeSelection: { _ in nil }) == nil)
        #expect(TextSelectionMenuSelection.resolve(trackerRange: nil, order: order, nativeSelection: { _ in nil }) == nil)
    }

    @Test("a native caret (zero length) does not resolve")
    func nativeCaretDoesNotResolve() {
        let resolved = TextSelectionMenuSelection.resolve(
            trackerRange: nil, order: order, nativeSelection: { $0 == "b" ? NSRange(location: 3, length: 0) : nil }
        )
        #expect(resolved == nil)
    }

    @Test("a native in-block selection becomes the same range type the clipboard actions take")
    func nativeSelectionAdapts() {
        let resolved = TextSelectionMenuSelection.resolve(
            trackerRange: nil, order: order, nativeSelection: { $0 == "b" ? NSRange(location: 2, length: 4) : nil }
        )
        #expect(resolved?.range == CrossBlockSelectionRange(start: location("b", 2), end: location("b", 6)))
        #expect(resolved?.nativeBlockId == "b")
    }
}

@MainActor
struct MenuTapGraceTests {
    @Test("cancel taps are ignored while the menu is up or just changed visibility")
    func ignoresCancelTapsDuringMenuPaging() {
        let tracker = CrossBlockSelectionTracker()
        #expect(!tracker.ignoresCancelTaps)
        tracker.menuTapGraceUntil = Date().addingTimeInterval(1)
        #expect(tracker.ignoresCancelTaps)
        tracker.menuTapGraceUntil = .distantPast
        tracker.isMenuVisible = true
        #expect(tracker.ignoresCancelTaps)
    }
}
