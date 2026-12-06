import Foundation
import UniformTypeIdentifiers

struct BlockClipboardPayload: Codable, Hashable {
    var schemaVersion: Int
    var items: [DocumentItem]
    var textContents: [TextContent]
    var listGroups: [ListGroup]
    var textMarks: [TextMark]

    init(
        schemaVersion: Int = BlockClipboardPayload.currentSchemaVersion,
        items: [DocumentItem],
        textContents: [TextContent],
        listGroups: [ListGroup],
        textMarks: [TextMark]
    ) {
        self.schemaVersion = schemaVersion
        self.items = items
        self.textContents = textContents
        self.listGroups = listGroups
        self.textMarks = textMarks
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try container.decode(Int.self, forKey: .schemaVersion)
        items = try container.decodeIfPresent([DocumentItem].self, forKey: .items) ?? []
        textContents = try container.decodeIfPresent([TextContent].self, forKey: .textContents) ?? []
        listGroups = try container.decodeIfPresent([ListGroup].self, forKey: .listGroups) ?? []
        textMarks = try container.decodeIfPresent([TextMark].self, forKey: .textMarks) ?? []
    }
}

extension BlockClipboardPayload {
    static let currentSchemaVersion = 1

    static let utType = UTType(exportedAs: "com.semibold.blocks-payload")

    static func encode(
        items: [DocumentItem],
        textContents: [TextContent],
        listGroups: [ListGroup],
        textMarks: [TextMark]
    ) throws -> Data {
        let payload = BlockClipboardPayload(
            items: items,
            textContents: textContents,
            listGroups: listGroups,
            textMarks: textMarks
        )
        return try JSONEncoder().encode(payload)
    }

    static func decode(_ data: Data) throws -> BlockClipboardPayload {
        try JSONDecoder().decode(BlockClipboardPayload.self, from: data)
    }
}
