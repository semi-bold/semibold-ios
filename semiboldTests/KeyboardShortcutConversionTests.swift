import Foundation
import Testing

@testable import semibold

/// Cmd+B / Cmd+I / Cmd+K routing to selection-scoped formatting.
@MainActor
struct KeyboardShortcutConversionTests {
    private func makeStore() throws -> CoreDataTestStore {
        try CoreDataTestStore()
    }

    private func makeViewModel(
        document: Document,
        store: CoreDataTestStore,
        autosaveDebounceInterval: Duration = .milliseconds(500)
    ) -> DetailViewModel {
        DetailViewModel(
            document: document,
            documentItemRepository: DocumentItemRepository(context: store.context),
            textItemRepository: TextItemRepository(context: store.context),
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: ListGroupRepository(context: store.context),
            folderRepository: FolderRepository(context: store.context),
            autosaveDebounceInterval: autosaveDebounceInterval
        )
    }

    private struct Fixture {
        let store: CoreDataTestStore
        let viewModel: DetailViewModel
        let ids: [String]
        let tracker: CrossBlockSelectionTracker
    }

    private func makeFixture(_ texts: [String]) throws -> Fixture {
        let store = try makeStore()
        let document = try DocumentRepository(context: store.context).create(Document(title: "Diary"))
        let itemRepo = DocumentItemRepository(context: store.context)
        let textRepo = TextItemRepository(context: store.context)
        var ids: [String] = []
        var previous: String?
        for text in texts {
            let key = OrderKey.between(previous, nil)
            let item = try itemRepo.create(DocumentItem(documentId: document.id, depth: 0, contentType: "text", orderKey: key))
            _ = try textRepo.create(TextContent(itemId: item.id, textKind: TextItemKind.paragraph, plainText: text))
            ids.append(item.id)
            previous = key
        }
        let viewModel = makeViewModel(document: document, store: store)
        viewModel.load()
        return Fixture(store: store, viewModel: viewModel, ids: ids, tracker: CrossBlockSelectionTracker())
    }

    @Test("Cmd+B on a selection wraps only that range")
    func boldAppliesToSelection() throws {
        let f = try makeFixture(["hello big world"])
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 6, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "hello **big** world")
    }

    @Test("Cmd+I on a selection wraps only that range")
    func italicAppliesToSelection() throws {
        let f = try makeFixture(["hello big world"])
        f.viewModel.applyFormatShortcut(.italic, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 6, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "hello *big* world")
    }

    @Test("Cmd+B with a caret inserts empty delimiters with the caret between them")
    func boldAtCaret() throws {
        let f = try makeFixture(["ab"])
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 1, length: 0) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "a****b")
        #expect(f.viewModel.pendingInlineSelection == .init(blockId: f.ids[0], range: NSRange(location: 3, length: 0)))
    }

    @Test("Toolbar buttons toggle bold/italic/code on the selected range", arguments: [
        (InlineFormatKind.bold, "hello **big** world"),
        (InlineFormatKind.italic, "hello *big* world"),
        (InlineFormatKind.inlineCode, "hello `big` world")
    ])
    func toolbarFormatsSelection(kind: InlineFormatKind, expected: String) throws {
        let f = try makeFixture(["hello big world"])
        f.viewModel.applyFormatShortcut(.init(kind), focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 6, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == expected)
        #expect(f.viewModel.pendingInlineSelection?.blockId == f.ids[0])
    }

    @Test("Toolbar code button at a caret inserts empty backticks with the caret between")
    func toolbarCodeAtCaret() throws {
        let f = try makeFixture(["ab"])
        f.viewModel.applyFormatShortcut(.init(.inlineCode), focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 1, length: 0) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "a``b")
        #expect(f.viewModel.pendingInlineSelection == .init(blockId: f.ids[0], range: NSRange(location: 2, length: 0)))
    }

    @Test("Toolbar button toggles an already formatted selection off")
    func toolbarTogglesOff() throws {
        let f = try makeFixture(["hello **big** world"])
        f.viewModel.applyFormatShortcut(.init(.bold), focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 8, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "hello big world")
    }

    @Test("Cmd+K on a selection links only that range")
    func linkAppliesToSelection() throws {
        let f = try makeFixture(["hello big world"])
        f.viewModel.applyFormatShortcut(.link, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 6, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "hello [big]() world")
    }

    @Test("a shortcut with no focused block or no text view does nothing")
    func noFocusDoesNothing() throws {
        let f = try makeFixture(["abc"])
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: nil, tracker: f.tracker) { _ in NSRange(location: 0, length: 3) }
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in nil }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "abc")
    }

    private func selectAcross(_ f: Fixture) {
        f.tracker.beginSelection(at: DocumentTextLocation(blockId: f.ids[0], offset: 6))
        f.tracker.extendSelection(to: DocumentTextLocation(blockId: f.ids[1], offset: 4))
    }

    @Test("Cmd+B / Cmd+I with a cross-block selection format across blocks and ignore the text view range")
    func crossBlockFormats() throws {
        let f = try makeFixture(["Hello world", "tail end"])
        selectAcross(f)
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: nil, tracker: f.tracker) { _ in NSRange(location: 0, length: 1) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "Hello **world**")
        #expect(f.viewModel.textContent(forItemId: f.ids[1]).plainText == "**tail** end")
        f.viewModel.applyFormatShortcut(.italic, focusedBlockId: nil, tracker: f.tracker) { _ in nil }
        #expect(f.viewModel.textContent(forItemId: f.ids[1]).plainText.contains("*"))
        #expect(f.viewModel.textContent(forItemId: f.ids[1]).plainText != "**tail** end")
    }

    @Test("a stale cross-block range is ignored and cleared when a block is focused")
    func staleTrackerIgnoredWhenFocused() throws {
        let f = try makeFixture(["Hello world", "tail end"])
        selectAcross(f)
        f.viewModel.applyFormatShortcut(.bold, focusedBlockId: f.ids[0], tracker: f.tracker) { _ in NSRange(location: 0, length: 5) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "**Hello** world")
        #expect(f.viewModel.textContent(forItemId: f.ids[1]).plainText == "tail end")
        #expect(!f.tracker.isActive)
    }

    @Test("Cmd+K with a cross-block selection does nothing")
    func crossBlockLinkNoOp() throws {
        let f = try makeFixture(["Hello world", "tail end"])
        selectAcross(f)
        f.viewModel.applyFormatShortcut(.link, focusedBlockId: nil, tracker: f.tracker) { _ in NSRange(location: 0, length: 3) }
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "Hello world")
        #expect(f.viewModel.textContent(forItemId: f.ids[1]).plainText == "tail end")
    }

    @Test("toggleLink(onBlock:range:) links only the selection, saves, and returns the selection")
    func toggleLinkOnSelectionSavesAndReturnsSelection() throws {
        let f = try makeFixture(["hello big world"])
        let selection = f.viewModel.toggleLink(onBlock: f.ids[0], range: NSRange(location: 6, length: 3))
        #expect(selection == NSRange(location: 7, length: 3))
        #expect(f.viewModel.textContent(forItemId: f.ids[0]).plainText == "hello [big]() world")
        #expect(f.viewModel.toggleLink(onBlock: "missing", range: NSRange(location: 0, length: 1)) == nil)
    }
}
