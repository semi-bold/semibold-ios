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
            paste(after: range.end, pasteboard: pasteboard)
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
            break
        }
    }

    private func runClipboardAction(_ action: () throws -> ClipboardWrite) {
        do { _ = try action() } catch { errorMessage = AppErrorMessages.saveFailed }
    }

    private func paste(after location: DocumentTextLocation, pasteboard: UIPasteboard) {
        do {
            if pasteboard.data(forPasteboardType: BlockClipboardPayload.utType.identifier) != nil {
                try pasteFromClipboard(at: location, pasteboard: pasteboard)
            } else {
                try pasteExternalText(at: location, pasteboard: pasteboard)
            }
        } catch {
            errorMessage = AppErrorMessages.saveFailed
        }
    }

    private static func nativeRange(of selection: TextSelectionMenuSelection) -> NSRange? {
        guard selection.nativeBlockId != nil else { return nil }
        let range = selection.range
        return NSRange(location: range.start.offset, length: range.end.offset - range.start.offset)
    }
}
