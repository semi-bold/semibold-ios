import Foundation

@MainActor
enum ExternalTextPasteParser {
    struct Result {
        let items: [DocumentItem]
        let textContents: [TextContent]
        let listGroups: [ListGroup]
    }

    static func parse(lines: [String], targetDocumentId: String, orderKeys: [String]) -> Result {
        var items: [DocumentItem] = []
        var textContents: [TextContent] = []
        var listGroups: [ListGroup] = []
        var runningGroup: (id: String, kind: String)?

        for (index, line) in lines.enumerated() {
            let classified = classify(line: line)
            let itemId = UUID().uuidString

            let listGroupId = resolvedListGroupId(
                forClassifiedKind: classified.textKind,
                targetDocumentId: targetDocumentId,
                runningGroup: &runningGroup,
                createdGroups: &listGroups
            )

            items.append(DocumentItem(
                id: itemId,
                documentId: targetDocumentId,
                depth: 0,
                listGroupId: listGroupId,
                contentType: "text",
                orderKey: orderKeys[index]
            ))
            textContents.append(TextContent(
                itemId: itemId,
                textKind: classified.textKind,
                plainText: classified.plainText,
                headingLevel: classified.headingLevel,
                isChecked: classified.isChecked
            ))
        }

        return Result(items: items, textContents: textContents, listGroups: listGroups)
    }

    private static func resolvedListGroupId(
        forClassifiedKind kind: String,
        targetDocumentId: String,
        runningGroup: inout (id: String, kind: String)?,
        createdGroups: inout [ListGroup]
    ) -> String? {
        guard TextItemKind.listKinds.contains(kind) else {
            runningGroup = nil
            return nil
        }
        if let runningGroup, runningGroup.kind == kind {
            return runningGroup.id
        }
        let group = ListGroup(documentId: targetDocumentId, listType: kind)
        createdGroups.append(group)
        runningGroup = (id: group.id, kind: kind)
        return group.id
    }

    private struct ClassifiedLine {
        let textKind: String
        let plainText: String
        let headingLevel: Int?
        let isChecked: Bool?
    }

    private static func classify(line: String) -> ClassifiedLine {
        if let heading = DetailViewModel.headingConversion(forTypedText: line) {
            return ClassifiedLine(
                textKind: TextItemKind.heading, plainText: heading.text, headingLevel: heading.level, isChecked: nil
            )
        }
        if let checklist = DetailViewModel.checklistConversion(forTypedText: line) {
            return ClassifiedLine(
                textKind: TextItemKind.checklist, plainText: checklist.text, headingLevel: nil,
                isChecked: checklist.checked
            )
        }
        if let list = DetailViewModel.listConversion(forTypedText: line) {
            return ClassifiedLine(textKind: list.textKind, plainText: list.text, headingLevel: nil, isChecked: nil)
        }
        if let blockquote = DetailViewModel.blockquoteConversion(forTypedText: line) {
            return ClassifiedLine(
                textKind: TextItemKind.quote, plainText: blockquote.text, headingLevel: nil, isChecked: nil
            )
        }
        if let codeBlock = DetailViewModel.codeBlockConversion(forTypedText: line) {
            return ClassifiedLine(
                textKind: TextItemKind.codeBlock, plainText: codeBlock.code, headingLevel: nil, isChecked: nil
            )
        }
        if DetailViewModel.isDividerTrigger(forTypedText: line) {
            return ClassifiedLine(textKind: TextItemKind.divider, plainText: line, headingLevel: nil, isChecked: nil)
        }
        return ClassifiedLine(textKind: TextItemKind.paragraph, plainText: line, headingLevel: nil, isChecked: nil)
    }
}
