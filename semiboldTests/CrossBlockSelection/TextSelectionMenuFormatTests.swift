import Foundation
import Testing

@testable import semibold

@MainActor
struct TextSelectionMenuFormatTests {
    private struct Fixture {
        let viewModel: DetailViewModel
        let ids: [String]
    }

    private func makeFixture(_ blocks: [(kind: String, text: String)]) throws -> Fixture {
        let store = try CoreDataTestStore()
        let document = try DocumentRepository(context: store.context).create(Document(title: "Notes"))
        let itemRepo = DocumentItemRepository(context: store.context)
        let textRepo = TextItemRepository(context: store.context)
        let groups = ListGroupRepository(context: store.context)
        let group = try groups.create(ListGroup(documentId: document.id, listType: TextItemKind.bulletedListItem))
        var ids: [String] = []
        var previous: String?
        for block in blocks {
            let key = OrderKey.between(previous, nil)
            let isList = block.kind == TextItemKind.bulletedListItem
            let item = try itemRepo.create(DocumentItem(
                documentId: document.id, depth: 0, listGroupId: isList ? group.id : nil, contentType: "text", orderKey: key
            ))
            _ = try textRepo.create(TextContent(itemId: item.id, textKind: block.kind, plainText: block.text))
            ids.append(item.id)
            previous = key
        }
        let viewModel = DetailViewModel(
            document: document,
            documentItemRepository: itemRepo,
            textItemRepository: textRepo,
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: groups,
            folderRepository: FolderRepository(context: store.context)
        )
        viewModel.load()
        return Fixture(viewModel: viewModel, ids: ids)
    }

    private func texts(_ f: Fixture) -> [String] { f.ids.map { f.viewModel.textContents[$0]?.plainText ?? "" } }

    private func native(_ f: Fixture, _ index: Int, _ location: Int, _ length: Int) -> TextSelectionMenuSelection {
        TextSelectionMenuSelection(
            range: TextSelectionMenuSelection.range(blockId: f.ids[index], native: NSRange(location: location, length: length)),
            nativeBlockId: f.ids[index]
        )
    }

    private func drag(_ f: Fixture, _ from: (Int, Int), _ to: (Int, Int)) -> (TextSelectionMenuSelection, CrossBlockSelectionTracker) {
        let tracker = CrossBlockSelectionTracker()
        let start = DocumentTextLocation(blockId: f.ids[from.0], offset: from.1)
        let end = DocumentTextLocation(blockId: f.ids[to.0], offset: to.1)
        tracker.beginSelection(at: start)
        tracker.extendSelection(to: end)
        tracker.endSelection()
        return (TextSelectionMenuSelection(range: CrossBlockSelectionRange(start: start, end: end), nativeBlockId: nil), tracker)
    }

    private let para = TextItemKind.paragraph
    private let bullet = TextItemKind.bulletedListItem

    @Test("native bold wraps the selected word and requests the same word selected")
    func nativeBold() throws {
        let f = try makeFixture([(para, "hello world")])
        f.viewModel.performSelectionMenuItem(.bold, selection: native(f, 0, 0, 5), tracker: CrossBlockSelectionTracker())
        #expect(texts(f) == ["**hello** world"])
        #expect(f.viewModel.pendingInlineSelection?.range == NSRange(location: 2, length: 5))
    }

    @Test("native italic wraps and a second italic removes it")
    func nativeItalicToggle() throws {
        let f = try makeFixture([(para, "hello world")])
        f.viewModel.performSelectionMenuItem(.italic, selection: native(f, 0, 6, 5), tracker: CrossBlockSelectionTracker())
        #expect(texts(f) == ["hello *world*"])
        let selected = try #require(f.viewModel.pendingInlineSelection?.range)
        f.viewModel.performSelectionMenuItem(.italic, selection: native(f, 0, selected.location, selected.length), tracker: CrossBlockSelectionTracker())
        #expect(texts(f) == ["hello world"])
        #expect(f.viewModel.pendingInlineSelection?.range == NSRange(location: 6, length: 5))
    }

    @Test("native bold over mixed text applies to all; over fully bold removes")
    func nativeMixedAndFull() throws {
        let f = try makeFixture([(para, "**a** b")])
        f.viewModel.performSelectionMenuItem(.bold, selection: native(f, 0, 0, 7), tracker: CrossBlockSelectionTracker())
        let after = texts(f)[0]
        #expect(after.hasPrefix("**") && after.hasSuffix("**"))
        let selected = try #require(f.viewModel.pendingInlineSelection?.range)
        f.viewModel.performSelectionMenuItem(.bold, selection: native(f, 0, selected.location, selected.length), tracker: CrossBlockSelectionTracker())
        #expect(texts(f) == ["a b"])
    }

    @Test("cross-block drag bold wraps boundary parts and whole middle, list items included")
    func crossBlockBold() throws {
        let f = try makeFixture([(para, "Hello world"), (bullet, "middle"), (bullet, "tail end")])
        let (selection, tracker) = drag(f, (0, 6), (2, 4))
        f.viewModel.performSelectionMenuItem(.bold, selection: selection, tracker: tracker)
        #expect(texts(f) == ["Hello **world**", "**middle**", "**tail** end"])
        let range = try #require(tracker.range(order: BlockOrder(blockIds: f.ids)))
        #expect(range.start == DocumentTextLocation(blockId: f.ids[0], offset: 8))
        #expect(range.end == DocumentTextLocation(blockId: f.ids[2], offset: 6))
    }

    @Test("cross-block drag italic toggles off when everything is formatted, then back on from the kept range")
    func crossBlockItalicToggle() throws {
        let f = try makeFixture([(para, "Hello *world*"), (bullet, "*middle*"), (bullet, "*tail* end")])
        let (selection, tracker) = drag(f, (0, 7), (2, 6))
        f.viewModel.performSelectionMenuItem(.italic, selection: selection, tracker: tracker)
        #expect(texts(f) == ["Hello world", "middle", "tail end"])
        let kept = try #require(tracker.range(order: BlockOrder(blockIds: f.ids)))
        f.viewModel.performSelectionMenuItem(
            .italic, selection: TextSelectionMenuSelection(range: kept, nativeBlockId: nil), tracker: tracker
        )
        #expect(texts(f) == ["Hello *world*", "*middle*", "*tail* end"])
    }

    @Test("cross-block drag bold applies to all when only some parts are bold")
    func crossBlockMixed() throws {
        let f = try makeFixture([(para, "Hello **world**"), (para, "middle")])
        let (selection, tracker) = drag(f, (0, 8), (1, 3))
        f.viewModel.performSelectionMenuItem(.bold, selection: selection, tracker: tracker)
        #expect(texts(f) == ["Hello **world**", "**mid**dle"])
    }

    @Test("Link is not a menu item")
    func noLink() {
        #expect(TextSelectionMenuConfiguration.selection.items == [.copy, .cut, .paste, .selectAll, .bold, .italic])
    }
}
