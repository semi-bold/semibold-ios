import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers

@testable import semibold

@MainActor
struct CrossBlockPasteDepthClampTests {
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
            DocumentItem(
                documentId: documentId, depth: depth, listGroupId: listGroupId, contentType: "text", orderKey: orderKey
            )
        )
        _ = try textItemRepository.create(TextContent(itemId: item.id, textKind: textKind, plainText: plainText))
        return item
    }

    private func seedPasteboard(_ pasteboard: UIPasteboard, with payload: BlockClipboardPayload) throws {
        let data = try BlockClipboardPayload.encode(
            items: payload.items,
            textContents: payload.textContents,
            listGroups: payload.listGroups,
            textMarks: payload.textMarks
        )
        pasteboard.items = [[BlockClipboardPayload.utType.identifier: data]]
    }

    // MARK: - ListBlock/README.md common invariant 6 — trailing-edge numeric depth clamp

    @Test("Pasting a shallow range right before a deeply nested block clamps the pre-existing block's depth down")
    func pasteBeforeDeeplyNestedBlockClampsTrailingEdgeDepth() throws {
        let store = try makeStore()
        let documentRepository = DocumentRepository(context: store.context)
        let documentItemRepository = DocumentItemRepository(context: store.context)
        let textItemRepository = TextItemRepository(context: store.context)

        let document = try documentRepository.create(Document(title: "Notes"))
        let after = try createItem(
            documentId: document.id, orderKey: OrderKey.between(nil, nil), depth: 3, listGroupId: nil,
            textKind: TextItemKind.bulletedListItem, plainText: "after",
            documentItemRepository: documentItemRepository, textItemRepository: textItemRepository
        )

        let viewModel = makeViewModel(document: document, store: store)
        viewModel.load()

        let payload = BlockClipboardPayload(
            items: [
                DocumentItem(
                    id: "src-1", documentId: "other-doc", depth: 0, listGroupId: "g1",
                    contentType: "text", orderKey: "01"
                ),
                DocumentItem(
                    id: "src-2", documentId: "other-doc", depth: 1, listGroupId: "g1",
                    contentType: "text", orderKey: "02"
                )
            ],
            textContents: [
                TextContent(itemId: "src-1", textKind: TextItemKind.bulletedListItem, plainText: "shallow"),
                TextContent(itemId: "src-2", textKind: TextItemKind.bulletedListItem, plainText: "deeper")
            ],
            listGroups: [ListGroup(id: "g1", documentId: "other-doc", listType: TextItemKind.bulletedListItem)],
            textMarks: []
        )
        let pasteboard = makeTestPasteboard(name: "CrossBlockPasteDepthClampTests.trailingEdgeClamp")
        defer {
            UIPasteboard.remove(withName: .init("CrossBlockPasteDepthClampTests.trailingEdgeClamp"))
        }
        try seedPasteboard(pasteboard, with: payload)

        let pasted = try viewModel.pasteFromClipboard(
            at: DocumentTextLocation(blockId: after.id, offset: 0), pasteboard: pasteboard
        )

        #expect(pasted.count == 2)
        #expect(viewModel.items.map(\.id) == [pasted[0].id, pasted[1].id, after.id])

        #expect(pasted[0].depth == 0)
        #expect(pasted[1].depth == 1)

        #expect(viewModel.depth(forItemId: after.id) == 2)
        #expect(abs(viewModel.depth(forItemId: pasted[1].id) - viewModel.depth(forItemId: after.id)) <= 1)

        #expect(try documentItemRepository.find(id: after.id)?.depth == 2)
    }
}
