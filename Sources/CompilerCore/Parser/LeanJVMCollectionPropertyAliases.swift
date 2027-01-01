package enum LeanJVMCollectionPropertyAliases {
    private static let names = ["", "getSize", "size", "keySet", "getKeys", "values", "getValues", "entrySet", "getEntries"]
    private static let nameTags = Dictionary(uniqueKeysWithValues: names.enumerated().map { (name: $0.element, tag: UInt64($0.offset)) })

    package static func plan(
        owner: String,
        stdlibOnly: Bool,
        hasDelegate: Bool,
        existing: [(name: String, descriptor: String)],
        getters: [(name: String, descriptor: String)]
    ) throws -> (access: UInt16, names: [String?]) {
        var words = owner.utf8.map(UInt64.init)
        let ownerLength = UInt64(words.count)
        var descriptors: [String: UInt64] = [:]
        for signatures in [existing, getters] {
            for signature in signatures {
                let nextID = UInt64(descriptors.count)
                let descriptor = descriptors[signature.descriptor, default: nextID]
                descriptors[signature.descriptor] = descriptor
                words.append(nameTags[signature.name, default: 0])
                words.append(descriptor)
            }
        }

        let input = JVMCollectionPropertyAliasesInput(
            words: words,
            ownerLength: ownerLength,
            existingCount: UInt64(existing.count),
            stdlibOnly: stdlibOnly,
            hasDelegate: hasDelegate
        )
        guard let result = LeanParser.runScan(input),
              result.access != 0,
              result.aliases.count == getters.count,
              result.aliases.allSatisfy({ $0 < UInt64(names.count) })
        else {
            throw JVMFrontendError(message: "Lean JVM collection property alias planning failed for \(owner).", range: nil)
        }
        return (result.access, result.aliases.map { $0 == 0 ? nil : names[Int($0)] })
    }
}
