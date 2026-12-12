import Foundation

private struct PluginSelectionInput {
    private(set) var bytes: [UInt8] = []

    init(triggers: [String], entityCount: Int) {
        appendAnnotations(triggers)
        appendWord(UInt64(entityCount))
    }

    mutating func appendWord(_ word: UInt64) {
        for shift in stride(from: 0, through: 56, by: 8) {
            bytes.append(UInt8(truncatingIfNeeded: word >> UInt64(shift)))
        }
    }

    mutating func appendAnnotations(_ annotations: [String]) {
        appendWord(UInt64(annotations.count))
        for annotation in annotations {
            let utf8 = annotation.utf8
            appendWord(UInt64(utf8.count))
            bytes.append(contentsOf: utf8)
        }
    }

    static func indexes(from words: [UInt64], entityCount: Int) -> [Int]? {
        guard let count = words.first, count == UInt64(words.count - 1),
              count <= UInt64(entityCount),
              words.dropFirst().allSatisfy({ $0 < UInt64(entityCount) })
        else { return nil }
        return words.dropFirst().map(Int.init)
    }
}

extension LeanParser {
    static func allOpenSelection(
        triggers: [String],
        entities: [(kind: UInt64, parentPlusOne: UInt64, isPrivate: Bool, flags: UInt64, annotations: [String])]
    ) -> [Int]? {
        var input = PluginSelectionInput(triggers: triggers, entityCount: entities.count)
        for entity in entities {
            input.appendWord(entity.kind)
            input.appendWord(entity.parentPlusOne)
            input.appendWord(entity.isPrivate ? 1 : 0)
            input.appendWord(entity.flags)
            input.appendAnnotations(entity.annotations)
        }
        guard let result = runScan(AllOpenSelectionInput(bytes: input.bytes), capacityBoost: entities.count + 2)
        else { return nil }
        return PluginSelectionInput.indexes(from: result.words, entityCount: entities.count)
    }

    static func samWithReceiverSelection(
        triggers: [String]?,
        candidates: [(kind: SymbolKind, flags: SymbolFlags, annotations: [String])]
    ) -> [Int]? {
        // Normalize UTF-8 to preserve Swift String equality in the Lean comparison.
        var input = PluginSelectionInput(
            triggers: (triggers ?? []).map(\.precomposedStringWithCanonicalMapping),
            entityCount: candidates.count
        )
        for candidate in candidates {
            var flags: UInt64 = 0
            if candidate.kind == .interface { flags |= 1 << 0 }
            if candidate.flags.contains(.funInterface) { flags |= 1 << 1 }
            if candidate.flags.contains(.synthetic) { flags |= 1 << 2 }
            if candidate.flags.contains(.precomputedStdlibSynthetic) { flags |= 1 << 3 }
            input.appendWord(flags)
            input.appendAnnotations(candidate.annotations.map(\.precomposedStringWithCanonicalMapping))
        }
        let request = SamWithReceiverSelectionInput(bytes: input.bytes, matchAnnotations: triggers != nil)
        guard let result = runScan(request)
        else { return nil }
        return PluginSelectionInput.indexes(from: result.words, entityCount: candidates.count)
    }
}
