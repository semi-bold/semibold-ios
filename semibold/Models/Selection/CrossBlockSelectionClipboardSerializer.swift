import Foundation

enum CrossBlockSelectionClipboardSerializer {
    struct Result {
        let payload: BlockClipboardPayload
        let markdown: String
    }

    static func serialize(
        range: CrossBlockSelectionRange,
        order: BlockOrder,
        documentTitle: String,
        items: [DocumentItem],
        textContentsByItemId: [String: TextContent],
        marksByItemId: [String: [TextMark]],
        listGroupsById: [String: ListGroup]
    ) -> Result {
        var selectedItems: [DocumentItem] = []
        var selectedTextContents: [TextContent] = []
        var selectedMarks: [TextMark] = []
        var referencedListGroupIds: Set<String> = []
        var textContentsForMarkdown: [String: TextContent] = [:]
        var marksForMarkdown: [String: [TextMark]] = [:]

        for item in items {
            guard let content = textContentsByItemId[item.id] else { continue }
            guard let selected = range.selectedRange(
                blockId: item.id,
                textLength: content.plainText.utf16.count,
                order: order
            ) else { continue }

            var slicedContent = content
            slicedContent.plainText = Self.substring(of: content.plainText, in: selected)

            let slicedMarks = Self.clip(marksByItemId[item.id] ?? [], to: selected)

            selectedItems.append(item)
            selectedTextContents.append(slicedContent)
            selectedMarks.append(contentsOf: slicedMarks)
            textContentsForMarkdown[item.id] = slicedContent
            marksForMarkdown[item.id] = slicedMarks

            if let listGroupId = item.listGroupId {
                referencedListGroupIds.insert(listGroupId)
            }
        }

        let selectedListGroups = referencedListGroupIds.compactMap { listGroupsById[$0] }

        let payload = BlockClipboardPayload(
            items: selectedItems,
            textContents: selectedTextContents,
            listGroups: selectedListGroups,
            textMarks: selectedMarks
        )
        let markdown = MarkdownExporter.render(
            documentTitle: documentTitle,
            items: selectedItems,
            textContents: textContentsForMarkdown,
            marksByItemId: marksForMarkdown
        )

        return Result(payload: payload, markdown: markdown)
    }

    private static func substring(of text: String, in nsRange: NSRange) -> String {
        guard let range = Range(nsRange, in: text) else { return text }
        return String(text[range])
    }

    private static func clip(_ marks: [TextMark], to nsRange: NSRange) -> [TextMark] {
        let lowerBound = nsRange.location
        let upperBound = nsRange.location + nsRange.length
        return marks.compactMap { mark -> TextMark? in
            let clippedStart = max(mark.startOffset, lowerBound)
            let clippedEnd = min(mark.endOffset, upperBound)
            guard clippedStart < clippedEnd else { return nil }
            var clipped = mark
            clipped.startOffset = clippedStart - lowerBound
            clipped.endOffset = clippedEnd - lowerBound
            return clipped
        }
    }
}
