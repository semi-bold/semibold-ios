import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import semibold

@MainActor
struct CrossBlockCutListReconciliationTests {
    private func makeStore() throws -> CoreDataTestStore {
        try CoreDataTestStore()
    }

    private func makeViewModel(document: Document, store: CoreDataTestStore) -> DetailViewModel {
        DetailViewModel(
            document: document,
            documentItemRepository: DocumentItemRepository(context: store.context),
            textItemRepository: TextItemRepository(context: store.context),
            textMarkRepository: TextMarkRepository(context: store.context),
            mediaItemRepository: MediaItemRepository(context: store.context),
            listGroupRepository: ListGroupRepository(context: store.context),
            folderRepository: FolderRepository(context: store.context)
        )
    }

    private func makeTestPasteboard(name: String) -> UIPasteboard {
        guard let pasteboard = UIPasteboard(name: .init(name), create: true) else {
            Issue.record("Could not create a throwaway test pasteboard")
            return .general
        }
        return pasteboard
    }

    @discardableResult
    private func createItem(
        documentId: String,
        orderKey: String,
        depth: Int = 0,
        listGroupId: String? = nil,
        textKind: String,
        plainText: String,
        documentItemRepository: DocumentItemRepository,
        textItemRepository: TextItemRepository
    ) throws -> DocumentItem {
        let item = try documentItemRepository.create(
            DocumentItem(documentId: documentId, depth: depth, listGroupId: listGroupId, contentType: "text", orderKey: orderKey)
        )
        _ = try textItemRepository.create(TextContent(itemId: item.id, textKind: textKind, plainText: plainText))
        return item
    }

    // MARK: - Depth reconciliation for newly adjacent blocks after a cut

    @Test("Cut across depth 0→1→2→3→2 reconciles newly-adjacent blocks (ListBlock/README.md invariant 6)")
    func cutAcrossNestedListReconcilesNewlyAdjacentDepths() throws {
        let store = try makeStore()
        let documentRepository = DocumentRepository(context: store.context)
        let documentItemRepository = DocumentItemRepository(context: store.context)
        let textItemRepository = TextItemRepository(context: store.context)
        let listGroupRepository = ListGroupRepository(context: store.context)

        let document = try documentRepository.create(Document(title: "Nested"))
        let group = try listGroupRepository.create(ListGroup(documentId: document.id, listType: TextItemKind.bulletedListItem))

        let nodeA = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nil, nil), depth: 0, listGroupId: group.id,
            textKind: TextItemKind.bulletedListItem, plainText: "zero",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )
        let nodeB = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nodeA.orderKey, nil), depth: 1, listGroupId: group.id,
            textKind: TextItemKind.bulletedListItem, plainText: "one",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )
        let nodeC = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nodeB.orderKey, nil), depth: 2, listGroupId: group.id,
            textKind: TextItemKind.bulletedListItem, plainText: "two",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )
        let nodeD = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nodeC.orderKey, nil), depth: 3, listGroupId: group.id,
            textKind: TextItemKind.bulletedListItem, plainText: "three",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )
        let nodeE = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nodeD.orderKey, nil), depth: 2, listGroupId: group.id,
            textKind: TextItemKind.bulletedListItem, plainText: "four",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )

        let viewModel = makeViewModel(document: document, store: store)
        viewModel.load()

        let range = CrossBlockSelectionRange(
            start: DocumentTextLocation(blockId: nodeA.id, offset: 2),
            end: DocumentTextLocation(blockId: nodeE.id, offset: 2)
        )
        let pasteboard = makeTestPasteboard(name: "CrossBlockCutListReconciliationTests.nestedListDepthGap")
        defer { UIPasteboard.remove(withName: .init("CrossBlockCutListReconciliationTests.nestedListDepthGap")) }

        try viewModel.cutSelectionToClipboard(range: range, pasteboard: pasteboard)

        #expect(viewModel.items.map(\.id) == [nodeA.id, nodeE.id])
        #expect(viewModel.textContent(forItemId: nodeA.id).plainText == "ze")
        #expect(viewModel.textContent(forItemId: nodeE.id).plainText == "ur")

        #expect(viewModel.depth(forItemId: nodeA.id) == 0)
        #expect(viewModel.depth(forItemId: nodeE.id) == 1)

        #expect(abs(viewModel.depth(forItemId: nodeE.id) - viewModel.depth(forItemId: nodeA.id)) <= 1)

        #expect(try listGroupRepository.find(id: group.id) != nil)
        #expect(try documentItemRepository.find(id: nodeA.id)?.listGroupId == group.id)
        #expect(try documentItemRepository.find(id: nodeE.id)?.listGroupId == group.id)
        #expect(try documentItemRepository.find(id: nodeE.id)?.depth == 1)
    }

    // MARK: - TextMark clipping coverage for a boundary block

    @Test("Copy clips a boundary block's TextMarks: inside rebased, straddling trimmed, outside dropped")
    func copyClipsBoundaryBlockTextMarksToSelectedRange() throws {
        let store = try makeStore()
        let documentRepository = DocumentRepository(context: store.context)
        let documentItemRepository = DocumentItemRepository(context: store.context)
        let textItemRepository = TextItemRepository(context: store.context)
        let textMarkRepository = TextMarkRepository(context: store.context)

        let document = try documentRepository.create(Document(title: "Marks"))

        let itemA = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nil, nil), textKind: TextItemKind.paragraph,
            plainText: "Hello world", documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )
        let itemB = try createItem(
            documentId: document.id, orderKey: OrderKey.between(itemA.orderKey, nil), textKind: TextItemKind.paragraph,
            plainText: "Second block", documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )

        let markOutside = try textMarkRepository.create(
            TextMark(itemId: itemA.id, startOffset: 0, endOffset: 4, markType: "bold")
        )
        let markStraddling = try textMarkRepository.create(
            TextMark(itemId: itemA.id, startOffset: 3, endOffset: 8, markType: "italic")
        )
        let markInside = try textMarkRepository.create(
            TextMark(itemId: itemA.id, startOffset: 6, endOffset: 11, markType: "underline")
        )

        let viewModel = makeViewModel(document: document, store: store)
        viewModel.load()

        let range = CrossBlockSelectionRange(
            start: DocumentTextLocation(blockId: itemA.id, offset: 6),
            end: DocumentTextLocation(blockId: itemB.id, offset: 0)
        )
        let pasteboard = makeTestPasteboard(name: "CrossBlockCutListReconciliationTests.markClipping")
        defer { UIPasteboard.remove(withName: .init("CrossBlockCutListReconciliationTests.markClipping")) }

        let write = try viewModel.copySelectionToClipboard(range: range, pasteboard: pasteboard)
        let marksByType = Dictionary(uniqueKeysWithValues: write.payload.textMarks.map { ($0.markType, $0) })

        #expect(marksByType["bold"] == nil)
        #expect(write.payload.textMarks.contains { $0.id == markOutside.id } == false)

        let straddlingResult = try #require(marksByType["italic"])
        #expect(straddlingResult.id == markStraddling.id)
        #expect(straddlingResult.startOffset == 0)
        #expect(straddlingResult.endOffset == 2)

        let insideResult = try #require(marksByType["underline"])
        #expect(insideResult.id == markInside.id)
        #expect(insideResult.startOffset == 0)
        #expect(insideResult.endOffset == 5)
    }
}
