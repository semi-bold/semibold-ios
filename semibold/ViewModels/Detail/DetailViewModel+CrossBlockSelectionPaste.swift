import Foundation
import UIKit
import UniformTypeIdentifiers

extension DetailViewModel {
    @discardableResult
    func pasteFromClipboard(
        at location: DocumentTextLocation,
        pasteboard: UIPasteboard = .general
    ) throws -> [DocumentItem] {
        guard let data = pasteboard.data(forPasteboardType: BlockClipboardPayload.utType.identifier) else {
            return []
        }
        let payload = try BlockClipboardPayload.decode(data)
        guard let anchorIndex = items.firstIndex(where: { $0.id == location.blockId }) else { return [] }
        return insertPayloadBlocks(payload, at: location.offset <= 0 ? anchorIndex : anchorIndex + 1)
    }

    func insertPayloadBlocks(_ payload: BlockClipboardPayload, at insertIndex: Int) -> [DocumentItem] {
        guard !payload.items.isEmpty else { return [] }
        let lowerOrderKey = insertIndex > 0 ? items[insertIndex - 1].orderKey : nil
        let upperOrderKey = items.indices.contains(insertIndex) ? items[insertIndex].orderKey : nil
        let orderKeys = Self.sequentialOrderKeys(
            count: payload.items.count, lowerBound: lowerOrderKey, upperBound: upperOrderKey
        )

        let rewritten = CrossBlockSelectionPasteRewriter.rewrite(
            payload: payload, targetDocumentId: document.id, orderKeys: orderKeys
        )
        guard !rewritten.items.isEmpty else { return [] }

        do {
            try persistPastedBlocks(
                items: rewritten.items,
                textContents: rewritten.textContents,
                listGroups: rewritten.listGroups,
                textMarks: rewritten.textMarks
            )
        } catch {
            errorMessage = AppErrorMessages.saveFailed
            return []
        }

        items.insert(contentsOf: rewritten.items, at: insertIndex)
        for content in rewritten.textContents {
            textContents[content.itemId] = content
        }
        recordPastedMarks(rewritten.textMarks)

        reconcilePasteEdges(insertIndex: insertIndex, pastedCount: rewritten.items.count)

        return rewritten.items
    }

    static func sequentialOrderKeys(count: Int, lowerBound: String?, upperBound: String?) -> [String] {
        guard count > 0 else { return [] }
        var keys: [String] = []
        var lower = lowerBound
        for _ in 0..<count {
            let key = OrderKey.between(lower, upperBound)
            keys.append(key)
            lower = key
        }
        return keys
    }

    func reconcilePasteEdges(insertIndex: Int, pastedCount: Int) {
        guard pastedCount > 0 else { return }

        if insertIndex > 0, items.indices.contains(insertIndex) {
            reconcileAdjacentListBlocks(upperItemId: items[insertIndex - 1].id, lowerItemId: items[insertIndex].id)
        }

        let lastPastedIndex = insertIndex + pastedCount - 1
        let afterPastedIndex = lastPastedIndex + 1
        if items.indices.contains(lastPastedIndex), items.indices.contains(afterPastedIndex) {
            reconcileAdjacentListBlocks(
                upperItemId: items[lastPastedIndex].id, lowerItemId: items[afterPastedIndex].id
            )
        }
    }
}
