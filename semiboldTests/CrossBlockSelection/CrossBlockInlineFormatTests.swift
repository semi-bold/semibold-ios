import Foundation
import Testing

@testable import semibold

@MainActor
struct CrossBlockInlineFormatTests {
    private struct Fixture {
        let store: CoreDataTestStore
        let viewModel: DetailViewModel
        let ids: [String]
    }

    private func makeFixture(
        _ blocks: [(kind: String, text: String)],
        extra: (Int, inout TextContent) -> Void = { _, _ in },
        marksOn: Int? = nil
    ) throws -> Fixture {
        let store = try CoreDataTestStore()
        let document = try DocumentRepository(context: store.context).create(Document(title: "Notes"))
        let itemRepo = DocumentItemRepository(context: store.context)
        let textRepo = TextItemRepository(context: store.context)
        var ids: [String] = []
        var previous: String?
        for block in blocks {
            let key = OrderKey.between(previous, nil)
            let item = try itemRepo.create(DocumentItem(documentId: document.id, depth: 0, contentType: "text", orderKey: key))
            var content = TextContent(itemId: item.id, textKind: block.kind, plainText: block.text)
            extra(ids.count, &content)
            _ = try textRepo.create(content)
            if marksOn == ids.count {
                _ = try TextMarkRepository(context: store.context).create(
                    TextMark(itemId: item.id, startOffset: 0, endOffset: 1, markType: "underline")
                )
            }
            ids.append(item.id)
            previous = key
        }
        let viewModel = DetailViewModel(
            document: document,
            documentItemRepository: itemRepo,
            textItemRepository: textRepo,
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: ListGroupRepository(context: store.context),
            folderRepository: FolderRepository(context: store.context)
        )
        viewModel.load()
        return Fixture(store: store, viewModel: viewModel, ids: ids)
    }

    private func range(_ f: Fixture, _ from: (Int, Int), _ to: (Int, Int)) -> CrossBlockSelectionRange {
        CrossBlockSelectionRange(
            start: DocumentTextLocation(blockId: f.ids[from.0], offset: from.1),
            end: DocumentTextLocation(blockId: f.ids[to.0], offset: to.1)
        )
    }

    private func texts(_ f: Fixture) -> [String] { f.ids.map { f.viewModel.textContents[$0]?.plainText ?? "" } }

    private func persisted(_ f: Fixture) throws -> [String] {
        let repo = TextItemRepository(context: f.store.context)
        return try f.ids.map { try #require(try repo.find(itemId: $0)).plainText }
    }

    private let para = TextItemKind.paragraph

    @Test func wrapsBoundaryPartsAndWholeMiddle() throws {
        let f = try makeFixture([(para, "Hello world"), (para, "middle"), (para, "tail end")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 6), (2, 4))))
        let expected = ["Hello **world**", "**middle**", "**tail** end"]
        #expect(texts(f) == expected)
        #expect(try persisted(f) == expected)
        #expect(result.changedBlockIds == f.ids)
    }

    @Test func unwrapsWhenEverythingIsFormatted() throws {
        let f = try makeFixture([(para, "Hello **world**"), (para, "**middle**"), (para, "**tail** end")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 6), (2, 8))))
        #expect(texts(f) == ["Hello world", "middle", "tail end"])
        #expect(try persisted(f) == ["Hello world", "middle", "tail end"])
        #expect(result.changedBlockIds == f.ids)
    }

    @Test func mixedStateWrapsEverywhere() throws {
        let f = try makeFixture([(para, "**Hello**"), (para, "middle"), (para, "tail")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 0), (2, 4))))
        #expect(texts(f) == ["**Hello**", "**middle**", "**tail**"])
        #expect(result.changedBlockIds == [f.ids[1], f.ids[2]])
    }

    @Test func skipsEmptyAndCodeBlocks() throws {
        let f = try makeFixture([
            (para, "one"), (para, ""), (TextItemKind.codeBlock, "let x"), (TextItemKind.divider, ""), (para, "two")
        ])
        f.viewModel.toggleInlineFormat(.italic, across: range(f, (0, 0), (4, 3)))
        #expect(texts(f) == ["*one*", "", "let x", "", "*two*"])
        #expect(try persisted(f) == ["*one*", "", "let x", "", "*two*"])
    }

    @Test func correctsSelectionOffsets() throws {
        let f = try makeFixture([(para, "Hello world"), (para, "middle"), (para, "tail end")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 6), (2, 4))))
        let startText = texts(f)[0] as NSString
        let endText = texts(f)[2] as NSString
        #expect(startText.substring(from: result.selection.start.offset).hasPrefix("world"))
        #expect(endText.substring(to: result.selection.end.offset).hasSuffix("tail"))
        #expect(result.selection.start.blockId == f.ids[0])
        #expect(result.selection.end.blockId == f.ids[2])
    }

    @Test func returnsNilAndKeepsTextWhenNothingApplies() throws {
        let f = try makeFixture([(TextItemKind.codeBlock, "a"), (TextItemKind.codeBlock, "b")])
        #expect(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 0), (1, 1))) == nil)
        #expect(texts(f) == ["a", "b"])
    }

    @Test func sameBlockSelectionCorrectsBothOffsets() throws {
        let f = try makeFixture([(para, "Hello world there")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 6), (0, 11))))
        #expect(texts(f) == ["Hello **world** there"])
        #expect(result.selection.start.offset == 8)
        #expect(result.selection.end.offset == 13)
    }

    @Test func reversedSameBlockOffsetsAreNormalized() throws {
        let f = try makeFixture([(para, "Hello world there")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 11), (0, 6))))
        #expect(texts(f) == ["Hello **world** there"])
        #expect(result.selection.start.offset == 8)
        #expect(result.selection.end.offset == 13)
    }

    @Test func skippedStartBlockKeepsItsOffset() throws {
        let f = try makeFixture([(TextItemKind.codeBlock, "let x = 1"), (para, "tail end")])
        let result = try #require(f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 4), (1, 4))))
        #expect(texts(f) == ["let x = 1", "**tail** end"])
        #expect(result.selection.start.offset == 4)
        #expect(result.selection.end.offset == 6)
    }

    @Test func preservesHeadingLevelAndCheckedState() throws {
        let f = try makeFixture(
            [(TextItemKind.heading, "Title"), (TextItemKind.checklist, "todo")],
            extra: { index, content in
                if index == 0 { content.headingLevel = 2 } else { content.isChecked = true }
            }
        )
        f.viewModel.toggleInlineFormat(.italic, across: range(f, (0, 0), (1, 4)))
        let heading = try #require(f.viewModel.textContents[f.ids[0]])
        let check = try #require(f.viewModel.textContents[f.ids[1]])
        #expect(heading.plainText == "*Title*" && heading.headingLevel == 2)
        #expect(check.plainText == "*todo*" && check.isChecked == true)
        let repo = TextItemRepository(context: f.store.context)
        #expect(try repo.find(itemId: f.ids[0])?.headingLevel == 2)
        #expect(try repo.find(itemId: f.ids[1])?.isChecked == true)
    }

    @Test func clearsMarksAndBumpsRevisionOnlyForChangedBlocks() throws {
        let f = try makeFixture([(para, "one"), (para, "**two**"), (para, "three")], marksOn: 0)
        let itemRepo = DocumentItemRepository(context: f.store.context)
        let before = try f.ids.map { try #require(try itemRepo.find(id: $0)).revision }
        // Only blocks 0 and 2 change: block 1 is already bold but the selection is mixed, so it stays as is.
        f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 0), (2, 5)))
        let after = try f.ids.map { try #require(try itemRepo.find(id: $0)).revision }
        #expect(after == [before[0] + 1, before[1], before[2] + 1])
        #expect(try TextMarkRepository(context: f.store.context).marks(itemId: f.ids[0]).isEmpty)
        #expect(f.viewModel.marksByItemId[f.ids[0]] == nil)
    }

    @Test func saveFailureLeavesEverythingUntouched() throws {
        let f = try makeFixture([(para, "one"), (para, "two"), (para, "three")])
        let before = texts(f)
        try f.store.simulateStoreFailure()
        let result = f.viewModel.toggleInlineFormat(.bold, across: range(f, (0, 0), (2, 5)))
        #expect(result == nil)
        #expect(texts(f) == before)
        #expect(f.viewModel.errorMessage == AppErrorMessages.saveFailed)
    }

    @Test func consecutiveToggleRecordsCorrectedSelection() throws {
        let f = try makeFixture([(para, "x")])
        let id = f.ids[0]
        let first = try #require(f.viewModel.toggleInlineFormat(.bold, onBlock: id, range: NSRange(location: 0, length: 1)))
        #expect(first == NSRange(location: 2, length: 1))
        #expect(f.viewModel.pendingInlineSelection == .init(blockId: id, range: first))
        f.viewModel.inlineSelectionHandled()
        #expect(f.viewModel.pendingInlineSelection == nil)

        let second = try #require(f.viewModel.toggleInlineFormat(.italic, onBlock: id, range: first))
        #expect(texts(f) == ["***x***"])
        #expect(second == NSRange(location: 3, length: 1))
        #expect(f.viewModel.pendingInlineSelection == .init(blockId: id, range: second))
    }

    @Test func linkToggleRecordsPendingSelection() throws {
        let f = try makeFixture([(para, "word")])
        let range = try #require(f.viewModel.toggleLink(onBlock: f.ids[0], range: NSRange(location: 0, length: 4)))
        #expect(f.viewModel.pendingInlineSelection == .init(blockId: f.ids[0], range: range))
    }

    @Test func trackerFollowsCorrectedCrossBlockRange() throws {
        let f = try makeFixture([(para, "Hello world"), (para, "tail end")])
        let tracker = CrossBlockSelectionTracker()
        let selected = range(f, (0, 6), (1, 4))
        tracker.beginSelection(at: selected.start)
        tracker.extendSelection(to: selected.end)
        let result = try #require(f.viewModel.applyInlineFormat(.bold, across: selected, tracker: tracker))
        let order = BlockOrder(blockIds: f.ids)
        #expect(tracker.range(order: order) == result.selection)
        #expect(result.selection != selected)
    }

    @Test func trackerKeepsBackwardDragDirection() throws {
        let f = try makeFixture([(para, "Hello world"), (para, "tail end")])
        let tracker = CrossBlockSelectionTracker()
        let selected = range(f, (0, 6), (1, 4))
        tracker.beginSelection(at: selected.end)
        tracker.extendSelection(to: selected.start)
        let result = try #require(f.viewModel.applyInlineFormat(.bold, across: selected, tracker: tracker))
        #expect(tracker.anchor == result.selection.end)
        #expect(tracker.current == result.selection.start)
    }
}
