import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import semibold

@MainActor
struct TextSelectionMenuClipboardTests {
    private struct Fixture {
        let viewModel: DetailViewModel
        let paragraph: DocumentItem
        let bulletOne: DocumentItem
        let bulletTwo: DocumentItem
        let group: ListGroup
    }

    private func makeFixture(paragraphText: String = "Hello world") throws -> Fixture {
        let store = try CoreDataTestStore()
        let documentItems = DocumentItemRepository(context: store.context)
        let textItems = TextItemRepository(context: store.context)
        let groups = ListGroupRepository(context: store.context)
        let document = try DocumentRepository(context: store.context).create(Document(title: "Notes"))
        let group = try groups.create(ListGroup(documentId: document.id, listType: TextItemKind.bulletedListItem))

        func make(_ prev: String?, depth: Int = 0, group: String? = nil, kind: String, text: String) throws -> DocumentItem {
            let item = try documentItems.create(DocumentItem(
                documentId: document.id, depth: depth, listGroupId: group, contentType: "text",
                orderKey: OrderKey.between(prev, nil)
            ))
            _ = try textItems.create(TextContent(itemId: item.id, textKind: kind, plainText: text))
            return item
        }
        let paragraph = try make(nil, kind: TextItemKind.paragraph, text: paragraphText)
        let one = try make(paragraph.orderKey, group: group.id, kind: TextItemKind.bulletedListItem, text: "item one")
        let two = try make(one.orderKey, depth: 1, group: group.id, kind: TextItemKind.bulletedListItem, text: "item two")

        let viewModel = DetailViewModel(
            document: document,
            documentItemRepository: documentItems,
            textItemRepository: textItems,
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: groups,
            folderRepository: FolderRepository(context: store.context)
        )
        viewModel.load()
        return Fixture(viewModel: viewModel, paragraph: paragraph, bulletOne: one, bulletTwo: two, group: group)
    }

    private func pasteboard(_ name: String) throws -> UIPasteboard {
        try #require(UIPasteboard(name: .init(name), create: true))
    }

    private func nativeSelection(_ blockId: String, _ location: Int, _ length: Int) -> TextSelectionMenuSelection {
        TextSelectionMenuSelection(
            range: TextSelectionMenuSelection.range(blockId: blockId, native: NSRange(location: location, length: length)),
            nativeBlockId: blockId
        )
    }

    private func dragSelection(_ fixture: Fixture) -> (TextSelectionMenuSelection, CrossBlockSelectionTracker) {
        let tracker = CrossBlockSelectionTracker()
        let start = DocumentTextLocation(blockId: fixture.paragraph.id, offset: 6)
        let end = DocumentTextLocation(blockId: fixture.bulletTwo.id, offset: 4)
        tracker.beginSelection(at: start)
        tracker.extendSelection(to: end)
        tracker.endSelection()
        return (TextSelectionMenuSelection(range: CrossBlockSelectionRange(start: start, end: end), nativeBlockId: nil), tracker)
    }

    @Test("native in-block copy puts the selected word on the pasteboard and leaves the text alone")
    func nativeCopy() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.nativeCopy")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.nativeCopy")) }

        fixture.viewModel.performSelectionMenuItem(
            .copy, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        let data = try #require(board.data(forPasteboardType: BlockClipboardPayload.utType.identifier))
        let payload = try BlockClipboardPayload.decode(data)
        #expect(payload.textContents.map(\.plainText) == ["world"])
        #expect(board.string == "world")
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello world")
    }

    @Test("select at a caret selects the word there; in whitespace or an empty block it does nothing")
    func selectWordAtCaret() throws {
        let fixture = try makeFixture()
        let tracker = CrossBlockSelectionTracker()

        fixture.viewModel.performSelectionMenuItem(.select, selection: nativeSelection(fixture.paragraph.id, 8, 0), tracker: tracker)
        #expect(fixture.viewModel.pendingInlineSelection == DetailViewModel.InlineSelectionRequest(
            blockId: fixture.paragraph.id, range: NSRange(location: 6, length: 5)
        ))

        fixture.viewModel.inlineSelectionHandled()
        fixture.viewModel.performSelectionMenuItem(.select, selection: nativeSelection("missing", 0, 0), tracker: tracker)
        #expect(fixture.viewModel.pendingInlineSelection == nil)
    }

    @Test("select at a caret in whitespace does nothing")
    func selectWordInWhitespace() throws {
        let spaced = try makeFixture(paragraphText: "Hello  world")
        spaced.viewModel.performSelectionMenuItem(
            .select, selection: nativeSelection(spaced.paragraph.id, 6, 0), tracker: CrossBlockSelectionTracker()
        )
        #expect(spaced.viewModel.pendingInlineSelection == nil)

        let empty = try makeFixture(paragraphText: "")
        empty.viewModel.performSelectionMenuItem(
            .select, selection: nativeSelection(empty.paragraph.id, 0, 0), tracker: CrossBlockSelectionTracker()
        )
        #expect(empty.viewModel.pendingInlineSelection == nil)
    }

    @Test("native in-block cut removes only the word and requests a caret at the cut start")
    func nativeCut() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.nativeCut")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.nativeCut")) }

        fixture.viewModel.performSelectionMenuItem(
            .cut, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(board.string == "world")
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello ")
        #expect(fixture.viewModel.items.count == 3)
        #expect(fixture.viewModel.pendingInlineSelection == DetailViewModel.InlineSelectionRequest(
            blockId: fixture.paragraph.id, range: NSRange(location: 6, length: 0)
        ))
    }

    @Test("native cut of a whole block's text keeps the (now empty) block")
    func nativeCutWholeText() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.nativeCutWhole")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.nativeCutWhole")) }

        fixture.viewModel.performSelectionMenuItem(
            .cut, selection: nativeSelection(fixture.bulletOne.id, 0, 8), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(fixture.viewModel.items.count == 3)
        #expect(fixture.viewModel.textContent(forItemId: fixture.bulletOne.id).plainText == "")
        #expect(board.string == "- item one")
        #expect(fixture.viewModel.pendingInlineSelection == DetailViewModel.InlineSelectionRequest(
            blockId: fixture.bulletOne.id, range: NSRange(location: 0, length: 0)
        ))
    }

    @Test("cross-block copy keeps the list structure in the app payload and the plain text")
    func crossBlockCopy() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.crossCopy")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.crossCopy")) }
        let (selection, tracker) = dragSelection(fixture)

        fixture.viewModel.performSelectionMenuItem(.copy, selection: selection, tracker: tracker, pasteboard: board)

        let payload = try BlockClipboardPayload.decode(
            try #require(board.data(forPasteboardType: BlockClipboardPayload.utType.identifier))
        )
        #expect(payload.textContents.map(\.plainText) == ["world", "item one", "item"])
        #expect(payload.textContents.map(\.textKind) == [
            TextItemKind.paragraph, TextItemKind.bulletedListItem, TextItemKind.bulletedListItem
        ])
        #expect(payload.items.map(\.depth) == [0, 0, 1])
        #expect(payload.listGroups.map(\.id) == [fixture.group.id])
        let plain = try #require(board.data(forPasteboardType: UTType.plainText.identifier).flatMap { String(data: $0, encoding: .utf8) })
        let expected = MarkdownExporter.render(
            documentTitle: "Notes",
            items: fixture.viewModel.items,
            textContents: [
                fixture.paragraph.id: TextContent(itemId: fixture.paragraph.id, textKind: TextItemKind.paragraph, plainText: "world"),
                fixture.bulletOne.id: TextContent(itemId: fixture.bulletOne.id, textKind: TextItemKind.bulletedListItem, plainText: "item one"),
                fixture.bulletTwo.id: TextContent(itemId: fixture.bulletTwo.id, textKind: TextItemKind.bulletedListItem, plainText: "item")
            ]
        )
        #expect(plain == expected)
        #expect(fixture.viewModel.items.count == 3)
    }

    @Test("cross-block cut deletes exactly the range: boundaries trimmed, middle removed, drag selection cleared")
    func crossBlockCut() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.crossCut")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.crossCut")) }
        let (selection, tracker) = dragSelection(fixture)

        fixture.viewModel.performSelectionMenuItem(.cut, selection: selection, tracker: tracker, pasteboard: board)

        #expect(fixture.viewModel.items.map(\.id) == [fixture.paragraph.id, fixture.bulletTwo.id])
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello ")
        #expect(fixture.viewModel.textContent(forItemId: fixture.bulletTwo.id).plainText == " two")
        #expect(tracker.range(order: BlockOrder(blockIds: fixture.viewModel.items.map(\.id))) == nil)
        #expect(fixture.viewModel.pendingInlineSelection == nil)
        #expect(board.data(forPasteboardType: BlockClipboardPayload.utType.identifier) != nil)
    }

    private func caret(_ blockId: String, _ offset: Int) -> DetailViewModel.InlineSelectionRequest {
        DetailViewModel.InlineSelectionRequest(blockId: blockId, range: NSRange(location: offset, length: 0))
    }

    @Test("paste of plain text over a native word selection replaces the word and puts the caret after it")
    func nativePastePlainText() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.pasteNativePlain")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteNativePlain")) }
        board.string = "there"

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(fixture.viewModel.items.count == 3)
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello there")
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.paragraph.id, 11))
    }

    @Test("paste of an app payload over a native selection removes the text, then inserts the blocks after the block")
    func nativePasteAppPayload() throws {
        let fixture = try makeFixture()
        let source = try pasteboard("TextSelectionMenuClipboardTests.pasteNativePayloadSource")
        let board = try pasteboard("TextSelectionMenuClipboardTests.pasteNativePayload")
        defer {
            UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteNativePayloadSource"))
            UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteNativePayload"))
        }
        let (copySelection, copyTracker) = dragSelection(fixture)
        fixture.viewModel.performSelectionMenuItem(.copy, selection: copySelection, tracker: copyTracker, pasteboard: source)
        board.items = source.items

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        let texts = fixture.viewModel.items.map { fixture.viewModel.textContent(forItemId: $0.id).plainText }
        #expect(texts == ["Hello ", "world", "item one", "item", "item one", "item two"])
        #expect(fixture.viewModel.items[1].listGroupId != fixture.group.id)
        #expect(fixture.viewModel.items[2].listGroupId == fixture.viewModel.items[3].listGroupId)
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.viewModel.items[3].id, 4))
    }

    @Test("paste of plain text over a cross-block selection removes the range, then inserts at the start")
    func crossBlockPastePlainText() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.pasteCrossPlain")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteCrossPlain")) }
        board.string = "X"
        let (selection, tracker) = dragSelection(fixture)

        fixture.viewModel.performSelectionMenuItem(.paste, selection: selection, tracker: tracker, pasteboard: board)

        #expect(fixture.viewModel.items.map(\.id) == [fixture.paragraph.id, fixture.bulletTwo.id])
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello X")
        #expect(fixture.viewModel.textContent(forItemId: fixture.bulletTwo.id).plainText == " two")
        #expect(tracker.range(order: BlockOrder(blockIds: fixture.viewModel.items.map(\.id))) == nil)
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.paragraph.id, 7))
    }

    @Test("paste of multi-line text over a cross-block selection inserts parsed blocks between the trimmed ends")
    func crossBlockPasteMultiLine() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.pasteCrossMulti")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteCrossMulti")) }
        board.string = "- a\n- b"
        let (selection, tracker) = dragSelection(fixture)

        fixture.viewModel.performSelectionMenuItem(.paste, selection: selection, tracker: tracker, pasteboard: board)

        let texts = fixture.viewModel.items.map { fixture.viewModel.textContent(forItemId: $0.id).plainText }
        #expect(texts == ["Hello ", "a", "b", " two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.viewModel.items[2].id, 1))
    }

    @Test("paste with an empty pasteboard changes nothing, selection text included")
    func pasteEmptyPasteboard() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.pasteEmpty")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.pasteEmpty")) }
        board.items = []

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(fixture.viewModel.items.count == 3)
        #expect(fixture.viewModel.textContent(forItemId: fixture.paragraph.id).plainText == "Hello world")
        #expect(fixture.viewModel.pendingInlineSelection == nil)
    }

    private func texts(_ fixture: Fixture) -> [String] {
        fixture.viewModel.items.map { fixture.viewModel.textContent(forItemId: $0.id).plainText }
    }

    private func copiedBoard(_ name: String, from fixture: Fixture, selection: TextSelectionMenuSelection, tracker: CrossBlockSelectionTracker) throws -> UIPasteboard {
        let board = try pasteboard(name)
        fixture.viewModel.performSelectionMenuItem(.copy, selection: selection, tracker: tracker, pasteboard: board)
        return board
    }

    @Test("a copied single paragraph pastes inline over a native selection, caret after it")
    func singleParagraphPayloadInline() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteSingleParagraph"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try copiedBoard(name, from: fixture, selection: nativeSelection(fixture.paragraph.id, 0, 5), tracker: CrossBlockSelectionTracker())
        #expect(board.data(forPasteboardType: BlockClipboardPayload.utType.identifier) != nil)

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.bulletOne.id, 0, 4), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello world", "Hello one", "item two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.bulletOne.id, 5))
    }

    @Test("a multi-block payload pasted over a mid-block selection splits the block around it")
    func multiBlockPayloadSplitsBlock() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteSplit"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let (copySelection, copyTracker) = dragSelection(fixture)
        let board = try copiedBoard(name, from: fixture, selection: copySelection, tracker: copyTracker)

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 3), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello ", "world", "item one", "item", "ld", "item one", "item two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.viewModel.items[3].id, 4))
    }

    @Test("a multi-line external paste at a mid-block caret splits the block")
    func multiLineAtCaret() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteCaretMulti"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.string = "a\nb"

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 5, 0), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello", "a", "b", " world", "item one", "item two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.viewModel.items[2].id, 1))
    }

    @Test("a single plain line at a collapsed caret is inserted inline")
    func collapsedCaretInline() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteCaretInline"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.string = ","

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 5, 0), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello, world", "item one", "item two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.paragraph.id, 6))
    }

    @Test("a cross-block selection replaced by an app payload inserts the blocks between the trimmed ends")
    func crossBlockPayload() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteCrossPayload"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let (copySelection, copyTracker) = dragSelection(fixture)
        let board = try copiedBoard(name, from: fixture, selection: copySelection, tracker: copyTracker)
        let (selection, tracker) = dragSelection(fixture)

        fixture.viewModel.performSelectionMenuItem(.paste, selection: selection, tracker: tracker, pasteboard: board)

        #expect(texts(fixture) == ["Hello ", "world", "item one", "item", " two"])
        #expect(fixture.viewModel.pendingInlineSelection == caret(fixture.viewModel.items[3].id, 4))
    }

    @Test("a markdown-prefixed single line over a native selection becomes a list block, not inline text")
    func markdownLineIsABlock() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteMarkdownLine"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.string = "- a"

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello ", "a", "item one", "item two"])
        #expect(fixture.viewModel.textContent(forItemId: fixture.viewModel.items[1].id).textKind == TextItemKind.bulletedListItem)
    }

    @Test("pasting over a fully selected block replaces it without leaving an empty block")
    func emptiedBlockIsRemoved() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteEmptied"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.string = "a\nb"

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 0, 11), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["a", "b", "item one", "item two"])
    }

    @Test("an undecodable app payload with no plain string is treated as empty and nothing is deleted")
    func corruptPayloadKeepsSelection() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteCorrupt"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.setData(Data("junk".utf8), forPasteboardType: BlockClipboardPayload.utType.identifier)

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello world", "item one", "item two"])
        #expect(fixture.viewModel.errorMessage == nil)
    }

    @Test("an undecodable app payload falls back to the plain string")
    func corruptPayloadFallsBackToText() throws {
        let fixture = try makeFixture()
        let name = "TextSelectionMenuClipboardTests.pasteCorruptFallback"
        defer { UIPasteboard.remove(withName: .init(name)) }
        let board = try pasteboard(name)
        board.items = [[
            BlockClipboardPayload.utType.identifier: Data("junk".utf8),
            UTType.plainText.identifier: Data("there".utf8)
        ]]

        fixture.viewModel.performSelectionMenuItem(
            .paste, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: CrossBlockSelectionTracker(), pasteboard: board
        )

        #expect(texts(fixture) == ["Hello there", "item one", "item two"])
    }

    @Test("taps are ignored by the selection cancel catcher while the menu is visible, so the menu action still finds the selection")
    func menuTapDoesNotCancelSelection() {
        let tracker = CrossBlockSelectionTracker()
        tracker.beginSelection(at: DocumentTextLocation(blockId: "a", offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: "b", offset: 2))
        tracker.endSelection()
        let coordinator = CrossBlockSelectionCancelCatcher.Coordinator(tracker: tracker)

        tracker.isMenuVisible = true
        coordinator.handleTap()
        #expect(tracker.isActive)

        tracker.isMenuVisible = false
        coordinator.handleTap()
        #expect(!tracker.isActive)
    }

    @Test("select all from a native in-block selection becomes a drag range over the whole document")
    func selectAllFromNative() throws {
        let fixture = try makeFixture()
        let tracker = CrossBlockSelectionTracker()
        fixture.viewModel.performSelectionMenuItem(
            .selectAll, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: tracker
        )
        let order = BlockOrder(blockIds: fixture.viewModel.items.map(\.id))
        let range = try #require(tracker.range(order: order))
        #expect(range.start == DocumentTextLocation(blockId: fixture.paragraph.id, offset: 0))
        #expect(range.end == DocumentTextLocation(blockId: fixture.bulletTwo.id, offset: 8))
    }

    @Test("select all from a drag selection replaces the old range with the whole document")
    func selectAllFromDrag() throws {
        let fixture = try makeFixture()
        let (selection, tracker) = dragSelection(fixture)
        fixture.viewModel.performSelectionMenuItem(.selectAll, selection: selection, tracker: tracker)
        let order = BlockOrder(blockIds: fixture.viewModel.items.map(\.id))
        let range = try #require(tracker.range(order: order))
        #expect(range.start == DocumentTextLocation(blockId: fixture.paragraph.id, offset: 0))
        #expect(range.end == DocumentTextLocation(blockId: fixture.bulletTwo.id, offset: 8))
    }

    @Test("copy after select all copies every block")
    func copyAfterSelectAll() throws {
        let fixture = try makeFixture()
        let board = try pasteboard("TextSelectionMenuClipboardTests.copyAfterSelectAll")
        defer { UIPasteboard.remove(withName: .init("TextSelectionMenuClipboardTests.copyAfterSelectAll")) }
        let tracker = CrossBlockSelectionTracker()
        fixture.viewModel.performSelectionMenuItem(
            .selectAll, selection: nativeSelection(fixture.paragraph.id, 6, 5), tracker: tracker
        )
        let order = BlockOrder(blockIds: fixture.viewModel.items.map(\.id))
        let full = TextSelectionMenuSelection(range: try #require(tracker.range(order: order)), nativeBlockId: nil)
        fixture.viewModel.performSelectionMenuItem(.copy, selection: full, tracker: tracker, pasteboard: board)
        let text = try #require(board.string)
        #expect(text.contains("Hello world") && text.contains("item two"))
    }
}
