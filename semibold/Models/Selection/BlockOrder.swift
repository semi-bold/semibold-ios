import Foundation

struct BlockOrder {
    let blockIds: [String]

    func index(of blockId: String) -> Int? {
        blockIds.firstIndex(of: blockId)
    }

    func isOrdered(_ a: DocumentTextLocation, atOrBefore b: DocumentTextLocation) -> Bool? {
        guard let indexA = index(of: a.blockId), let indexB = index(of: b.blockId) else { return nil }
        if indexA != indexB { return indexA < indexB }
        return a.offset <= b.offset
    }
}
