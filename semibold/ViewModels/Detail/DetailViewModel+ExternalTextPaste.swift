import Foundation
import UIKit
import UniformTypeIdentifiers

extension DetailViewModel {
    @discardableResult
    func pasteExternalText(
        at location: DocumentTextLocation,
        pasteboard: UIPasteboard = .general
    ) throws -> [DocumentItem] {
        guard pasteboard.data(forPasteboardType: BlockClipboardPayload.utType.identifier) == nil else {
            return []
        }
        guard let text = pasteboard.string, !text.isEmpty else { return [] }
        guard let anchorIndex = items.firstIndex(where: { $0.id == location.blockId }) else { return [] }
        return insertExternalTextBlocks(text, at: location.offset <= 0 ? anchorIndex : anchorIndex + 1)
    }

    func insertExternalTextBlocks(_ text: String, at insertIndex: Int) -> [DocumentItem] {
        let lines = text.components(separatedBy: "\n")

        let lowerOrderKey = insertIndex > 0 ? items[insertIndex - 1].orderKey : nil
        let upperOrderKey = items.indices.contains(insertIndex) ? items[insertIndex].orderKey : nil
        let orderKeys = Self.sequentialOrderKeys(
            count: lines.count, lowerBound: lowerOrderKey, upperBound: upperOrderKey
        )

        let parsed = ExternalTextPasteParser.parse(lines: lines, targetDocumentId: document.id, orderKeys: orderKeys)
        guard !parsed.items.isEmpty else { return [] }

        do {
            try persistPastedBlocks(
                items: parsed.items, textContents: parsed.textContents, listGroups: parsed.listGroups, textMarks: []
            )
        } catch {
            errorMessage = AppErrorMessages.saveFailed
            return []
        }

        items.insert(contentsOf: parsed.items, at: insertIndex)
        for content in parsed.textContents {
            textContents[content.itemId] = content
        }

        reconcilePasteEdges(insertIndex: insertIndex, pastedCount: parsed.items.count)

        return parsed.items
    }
}
