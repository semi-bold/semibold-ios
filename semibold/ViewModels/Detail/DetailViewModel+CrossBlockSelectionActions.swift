import Foundation
import UIKit
import UniformTypeIdentifiers

extension DetailViewModel {
    struct ClipboardWrite {
        let payload: BlockClipboardPayload
        let markdown: String
    }

    @discardableResult
    func copySelectionToClipboard(
        range: CrossBlockSelectionRange,
        pasteboard: UIPasteboard = .general
    ) throws -> ClipboardWrite {
        let order = BlockOrder(blockIds: items.map(\.id))
        let listGroupsById = try resolveListGroups(touchedBy: range, order: order)

        let serialized = CrossBlockSelectionClipboardSerializer.serialize(
            range: range,
            order: order,
            documentTitle: document.title,
            items: items,
            textContentsByItemId: textContents,
            marksByItemId: marksByItemId,
            listGroupsById: listGroupsById
        )

        let payloadData = try BlockClipboardPayload.encode(
            items: serialized.payload.items,
            textContents: serialized.payload.textContents,
            listGroups: serialized.payload.listGroups,
            textMarks: serialized.payload.textMarks
        )
        pasteboard.items = [[
            BlockClipboardPayload.utType.identifier: payloadData,
            UTType.plainText.identifier: Data(serialized.markdown.utf8)
        ]]

        return ClipboardWrite(payload: serialized.payload, markdown: serialized.markdown)
    }

    @discardableResult
    func cutSelectionToClipboard(
        range: CrossBlockSelectionRange,
        pasteboard: UIPasteboard = .general
    ) throws -> ClipboardWrite {
        let write = try copySelectionToClipboard(range: range, pasteboard: pasteboard)
        deleteSelectedRange(range)
        return write
    }

    private func resolveListGroups(
        touchedBy range: CrossBlockSelectionRange,
        order: BlockOrder
    ) throws -> [String: ListGroup] {
        let touchedListGroupIds = Set(
            items
                .filter { range.isFullySelected(blockId: $0.id, order: order) || range.isBoundary(blockId: $0.id) }
                .compactMap(\.listGroupId)
        )
        var listGroupsById: [String: ListGroup] = [:]
        for listGroupId in touchedListGroupIds {
            if let group = try findListGroup(id: listGroupId) {
                listGroupsById[listGroupId] = group
            }
        }
        return listGroupsById
    }

    private func deleteSelectedRange(_ range: CrossBlockSelectionRange) {
        let order = BlockOrder(blockIds: items.map(\.id))
        let touchedItemIds = items
            .filter { range.isFullySelected(blockId: $0.id, order: order) || range.isBoundary(blockId: $0.id) }
            .map(\.id)

        var orphanedListGroupCandidates: Set<String> = []

        for itemId in touchedItemIds {
            guard let content = textContents[itemId] else { continue }
            guard let selected = range.selectedRange(
                blockId: itemId, textLength: content.plainText.utf16.count, order: order
            ) else { continue }

            if range.isFullySelected(blockId: itemId, order: order) {
                if let listGroupId = items.first(where: { $0.id == itemId })?.listGroupId {
                    orphanedListGroupCandidates.insert(listGroupId)
                }
                softDeleteBlockEntirely(itemId)
            } else {
                guard selected.length > 0 else { continue }
                var updated = content
                updated.plainText = Self.removingSubstring(at: selected, from: content.plainText)
                textContents[itemId] = updated
                cancelPendingSave(itemId)
                persistBlock(itemId)
            }
        }

        for listGroupId in orphanedListGroupCandidates {
            cleanUpListGroupIfOrphaned(listGroupId)
        }

        reconcileBoundaryBlocksAfterDeletion(range)
    }

    private func reconcileBoundaryBlocksAfterDeletion(_ range: CrossBlockSelectionRange) {
        guard range.start.blockId != range.end.blockId else { return }
        guard let upperIndex = items.firstIndex(where: { $0.id == range.start.blockId }),
              let lowerIndex = items.firstIndex(where: { $0.id == range.end.blockId }),
              lowerIndex == upperIndex + 1 else { return }
        reconcileAdjacentListBlocks(upperItemId: range.start.blockId, lowerItemId: range.end.blockId)
    }

    private static func removingSubstring(at nsRange: NSRange, from text: String) -> String {
        guard let range = Range(nsRange, in: text) else { return text }
        var mutable = text
        mutable.removeSubrange(range)
        return mutable
    }

    func selectAllBlocks(in tracker: CrossBlockSelectionTracker) {
        guard let first = items.first, let last = items.last else { return }
        let lastLength = textContents[last.id]?.plainText.utf16.count ?? 0

        tracker.beginSelection(at: DocumentTextLocation(blockId: first.id, offset: 0))
        tracker.extendSelection(to: DocumentTextLocation(blockId: last.id, offset: lastLength))
        tracker.endSelection()
    }
}
