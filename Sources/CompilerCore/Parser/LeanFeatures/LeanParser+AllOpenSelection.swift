extension LeanParser {
    private static func appendAllOpenU64(_ bytes: inout [UInt8], _ value: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: value >> UInt64(shift)))
        }
    }

    private static func appendAllOpenString(_ bytes: inout [UInt8], _ string: String) {
        let stringBytes = [UInt8](string.utf8)
        appendAllOpenU64(&bytes, UInt64(stringBytes.count))
        bytes.append(contentsOf: stringBytes)
    }

    /// Selects class/member entity indexes that all-open must mark open.
    static func allOpenSelection(
        triggers: [String],
        entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])]
    ) -> [Int]? {
        var input: [UInt8] = []
        appendAllOpenU64(&input, UInt64(triggers.count))
        for trigger in triggers { appendAllOpenString(&input, trigger) }
        appendAllOpenU64(&input, UInt64(entities.count))
        for entity in entities {
            appendAllOpenU64(&input, entity.kind)
            appendAllOpenU64(&input, entity.parentPlusOne)
            appendAllOpenU64(&input, entity.isPrivate ? 1 : 0)
            appendAllOpenU64(&input, entity.flags)
            appendAllOpenU64(&input, UInt64(entity.annotations.count))
            for annotation in entity.annotations { appendAllOpenString(&input, annotation) }
        }
        guard let result = runScan(AllOpenSelectionInput(bytes: input), capacityBoost: entities.count + 2),
              let count = result.words.first,
              count <= UInt64(entities.count),
              result.words.count == Int(count) + 1
        else { return nil }
        return result.words.dropFirst().map(Int.init)
    }
}
