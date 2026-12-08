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

    private func makeFixture() throws -> Fixture {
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
        let paragraph = try make(nil, kind: TextItemKind.paragraph, text: "Hello world")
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
}
