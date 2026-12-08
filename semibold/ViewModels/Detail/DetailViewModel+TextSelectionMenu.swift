import Foundation
import UIKit

extension DetailViewModel {
    func performSelectionMenuItem(
        _ item: TextSelectionMenuItem,
        selection: TextSelectionMenuSelection,
        tracker: CrossBlockSelectionTracker,
        pasteboard: UIPasteboard = .general
    ) {
        let range = selection.range
        switch item {
        case .copy:
            runClipboardAction { try copySelectionToClipboard(range: range, pasteboard: pasteboard) }
        case .cut:
            runClipboardAction { try cutSelectionToClipboard(range: range, pasteboard: pasteboard) }
            tracker.cancel()
            if let blockId = selection.nativeBlockId {
                requestInlineSelection(blockId: blockId, range: NSRange(location: range.start.offset, length: 0))
            }
        case .paste:
            pasteReplacingSelection(selection, pasteboard: pasteboard)
            tracker.cancel()
        case .selectAll:
            selectAllBlocks(in: tracker)
        case .bold:
            applyFormatShortcut(.bold, focusedBlockId: selection.nativeBlockId, tracker: tracker) { _ in
                Self.nativeRange(of: selection)
            }
        case .italic:
            applyFormatShortcut(.italic, focusedBlockId: selection.nativeBlockId, tracker: tracker) { _ in
                Self.nativeRange(of: selection)
            }
        case .select:
            guard let blockId = selection.nativeBlockId,
                  let text = textContents[blockId]?.plainText,
                  let word = TextWordRange.word(at: range.start.offset, in: text) else { return }
            requestInlineSelection(blockId: blockId, range: word)
        }
    }

    private func runClipboardAction(_ action: () throws -> ClipboardWrite) {
        do { _ = try action() } catch { errorMessage = AppErrorMessages.saveFailed }
    }

    private enum ClipboardContent {
        case blocks(BlockClipboardPayload)
        case text(String)

        var inlineText: String? {
            switch self {
            case .blocks(let payload):
                guard payload.items.count == 1, let content = payload.textContents.first,
                      content.textKind == TextItemKind.paragraph, !content.plainText.contains("\n") else { return nil }
                return content.plainText
            case .text(let text):
                return text
            }
        }
    }

    /// An undecodable or empty app payload counts as no content, so a plain string alongside it is used instead.
    private static func clipboardContent(of pasteboard: UIPasteboard) -> ClipboardContent? {
        if let data = pasteboard.data(forPasteboardType: BlockClipboardPayload.utType.identifier),
           let payload = try? BlockClipboardPayload.decode(data), !payload.items.isEmpty {
            return .blocks(payload)
        }
        if let text = pasteboard.string, !text.isEmpty { return .text(text) }
        return nil
    }

    /// Replaces the selection with the clipboard (like iOS). Deleting and inserting blocks are
    /// separate transactions; a single-line paste over a native in-block selection is a single save.
    private func pasteReplacingSelection(_ selection: TextSelectionMenuSelection, pasteboard: UIPasteboard) {
        guard let content = Self.clipboardContent(of: pasteboard) else { return }
        let range = selection.range
        let start = range.start
        let inline = content.inlineText.flatMap { isInlineText($0) || isParagraphPayload(content) ? $0 : nil }

        if let text = inline, range.start.blockId == range.end.blockId, !range.isCollapsed {
            let length = range.end.offset - start.offset
            let caret = spliceText(text, replacing: NSRange(location: start.offset, length: length), in: start.blockId)
            requestInlineSelection(blockId: start.blockId, range: NSRange(location: caret, length: 0))
            return
        }

        if !range.isCollapsed { deleteSelectedRange(range) }
        guard items.contains(where: { $0.id == start.blockId }) else { return }

        if let text = inline {
            let caret = spliceText(text, replacing: NSRange(location: start.offset, length: 0), in: start.blockId)
            requestInlineSelection(blockId: start.blockId, range: NSRange(location: caret, length: 0))
            return
        }

        do {
            let insertIndex = try prepareInsertIndex(at: start)
            let pasted: [DocumentItem]
            switch content {
            case .blocks(let payload): pasted = insertPayloadBlocks(payload, at: insertIndex)
            case .text(let text): pasted = insertExternalTextBlocks(text, at: insertIndex)
            }
            guard let last = pasted.last else {
                if !range.isCollapsed { errorMessage = AppErrorMessages.saveFailed }
                return
            }
            removeBlockIfEmpty(start.blockId)
            let length = textContents[last.id]?.plainText.utf16.count ?? 0
            requestInlineSelection(blockId: last.id, range: NSRange(location: length, length: 0))
        } catch {
            errorMessage = AppErrorMessages.saveFailed
        }
    }

    private func isParagraphPayload(_ content: ClipboardContent) -> Bool {
        if case .blocks = content { return true }
        return false
    }

    /// Splits the anchor block when the spot is mid-text so pasted blocks land exactly there.
    private func prepareInsertIndex(at location: DocumentTextLocation) throws -> Int {
        guard let index = items.firstIndex(where: { $0.id == location.blockId }) else { return items.count }
        let content = textContent(forItemId: location.blockId)
        let ns = content.plainText as NSString
        guard location.offset > 0, location.offset < ns.length else {
            return location.offset <= 0 ? index : index + 1
        }

        var tailItem = items[index]
        tailItem.id = UUID().uuidString
        tailItem.orderKey = OrderKey.between(
            items[index].orderKey, items.indices.contains(index + 1) ? items[index + 1].orderKey : nil
        )
        var tailContent = content
        tailContent.itemId = tailItem.id
        tailContent.plainText = ns.substring(from: location.offset)
        if tailContent.isChecked != nil { tailContent.isChecked = false }

        var headContent = content
        headContent.plainText = ns.substring(to: location.offset)
        textContents[location.blockId] = headContent
        cancelPendingSave(location.blockId)
        persistBlock(location.blockId)

        try persistPastedBlocks(items: [tailItem], textContents: [tailContent], listGroups: [], textMarks: [])
        items.insert(tailItem, at: index + 1)
        textContents[tailItem.id] = tailContent
        return index + 1
    }

    private func removeBlockIfEmpty(_ blockId: String) {
        guard items.count > 1, textContents[blockId]?.plainText.isEmpty == true,
              let index = items.firstIndex(where: { $0.id == blockId }) else { return }
        let listGroupId = items[index].listGroupId
        softDeleteBlockEntirely(blockId)
        if let listGroupId { cleanUpListGroupIfOrphaned(listGroupId) }
        if index > 0, items.indices.contains(index) {
            reconcileAdjacentListBlocks(upperItemId: items[index - 1].id, lowerItemId: items[index].id)
        }
    }

    private func isInlineText(_ text: String) -> Bool {
        guard !text.contains("\n") else { return false }
        let parsed = ExternalTextPasteParser.parse(lines: [text], targetDocumentId: document.id, orderKeys: ["a"])
        return parsed.textContents.first.map { $0.textKind == TextItemKind.paragraph && $0.plainText == text } ?? false
    }

    /// Returns the caret offset after the inserted text.
    private func spliceText(_ text: String, replacing nsRange: NSRange, in blockId: String) -> Int {
        var content = textContent(forItemId: blockId)
        let ns = content.plainText as NSString
        let location = min(max(nsRange.location, 0), ns.length)
        let length = min(max(nsRange.length, 0), ns.length - location)
        content.plainText = ns.replacingCharacters(in: NSRange(location: location, length: length), with: text)
        textContents[blockId] = content
        cancelPendingSave(blockId)
        persistBlock(blockId)
        return location + (text as NSString).length
    }

    private static func nativeRange(of selection: TextSelectionMenuSelection) -> NSRange? {
        guard selection.nativeBlockId != nil else { return nil }
        let range = selection.range
        return NSRange(location: range.start.offset, length: range.end.offset - range.start.offset)
    }
}
