import Foundation

enum CrossBlockSelectionPasteRewriter {
    struct Result {
        let items: [DocumentItem]
        let textContents: [TextContent]
        let listGroups: [ListGroup]
        let textMarks: [TextMark]
    }

    static func rewrite(
        payload: BlockClipboardPayload,
        targetDocumentId: String,
        orderKeys: [String]
    ) -> Result {
        let idByOriginalId = Dictionary(uniqueKeysWithValues: payload.items.map { ($0.id, UUID().uuidString) })

        var groupAssigner = ListGroupAssigner(payload: payload, targetDocumentId: targetDocumentId)
        let newItems = rewriteItems(
            payload: payload, idByOriginalId: idByOriginalId, orderKeys: orderKeys, groupAssigner: &groupAssigner
        )
        let newTextContents = rewriteTextContents(payload: payload, idByOriginalId: idByOriginalId)
        let newTextMarks = rewriteTextMarks(payload: payload, idByOriginalId: idByOriginalId)

        return Result(
            items: newItems,
            textContents: newTextContents,
            listGroups: groupAssigner.createdGroups,
            textMarks: newTextMarks
        )
    }

    private static func rewriteItems(
        payload: BlockClipboardPayload,
        idByOriginalId: [String: String],
        orderKeys: [String],
        groupAssigner: inout ListGroupAssigner
    ) -> [DocumentItem] {
        let depthShift = payload.items.first?.depth ?? 0
        return payload.items.enumerated().compactMap { index, original in
            guard let newId = idByOriginalId[original.id] else { return nil }
            let newListGroupId = original.listGroupId.map {
                groupAssigner.resolvedGroupId(forOldGroupId: $0, original: original)
            }
            return DocumentItem(
                id: newId,
                documentId: groupAssigner.targetDocumentId,
                depth: max(0, original.depth - depthShift),
                listGroupId: newListGroupId,
                contentType: original.contentType,
                orderKey: orderKeys[index]
            )
        }
    }

    private static func rewriteTextContents(
        payload: BlockClipboardPayload, idByOriginalId: [String: String]
    ) -> [TextContent] {
        payload.textContents.compactMap { original in
            guard let newId = idByOriginalId[original.itemId] else { return nil }
            return TextContent(
                itemId: newId,
                textKind: original.textKind,
                plainText: original.plainText,
                headingLevel: original.headingLevel,
                alignment: original.alignment,
                isChecked: original.isChecked,
                customStyleId: original.customStyleId
            )
        }
    }

    private static func rewriteTextMarks(
        payload: BlockClipboardPayload, idByOriginalId: [String: String]
    ) -> [TextMark] {
        payload.textMarks.compactMap { original in
            guard let newItemId = idByOriginalId[original.itemId] else { return nil }
            return TextMark(
                itemId: newItemId,
                startOffset: original.startOffset,
                endOffset: original.endOffset,
                markType: original.markType,
                valueMode: original.valueMode,
                valueText: original.valueText
            )
        }
    }

    private struct ListGroupAssigner {
        let targetDocumentId: String
        private let listTypeByOldGroupId: [String: String]
        private let textKindByOriginalId: [String: String]
        private var newGroupByOldGroupId: [String: ListGroup] = [:]
        private(set) var createdGroups: [ListGroup] = []

        init(payload: BlockClipboardPayload, targetDocumentId: String) {
            self.targetDocumentId = targetDocumentId
            listTypeByOldGroupId = Dictionary(uniqueKeysWithValues: payload.listGroups.map { ($0.id, $0.listType) })
            textKindByOriginalId = Dictionary(
                uniqueKeysWithValues: payload.textContents.map { ($0.itemId, $0.textKind) }
            )
        }

        mutating func resolvedGroupId(forOldGroupId oldGroupId: String, original: DocumentItem) -> String {
            if let existingGroup = newGroupByOldGroupId[oldGroupId] {
                return existingGroup.id
            }
            let listType = listTypeByOldGroupId[oldGroupId]
                ?? textKindByOriginalId[original.id]
                ?? TextItemKind.bulletedListItem
            let newGroup = ListGroup(documentId: targetDocumentId, listType: listType)
            newGroupByOldGroupId[oldGroupId] = newGroup
            createdGroups.append(newGroup)
            return newGroup.id
        }
    }
}
