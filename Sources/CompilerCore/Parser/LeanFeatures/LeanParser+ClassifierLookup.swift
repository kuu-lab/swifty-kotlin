extension LeanParser {
    enum ClassifierScopeKind: UInt8 {
        case ordinary = 1
        case file = 2
        case explicitImport = 3
        case defaultImport = 4
        case starImport = 5

        func encode(hasMatches: Bool) -> UInt8 {
            (rawValue << 1) | (hasMatches ? 1 : 0)
        }
    }

    enum ClassifierLookupQuery: UInt8 {
        case next = 0
        case saveFile = 1
        case saveStar = 2
        case splitDefaults = 3
    }

    enum ClassifierLookupWinner: UInt64 {
        case none = 0
        case current = 1
        case file = 2
        case builtin = 3
        case starImport = 4
        case defaultImport = 5
    }

    private typealias ClassifierQuery = @convention(c) (UnsafeRawPointer, UInt8) -> UInt8
    private typealias ClassifierEntry = @convention(c) (UnsafeRawPointer, ClassifierQuery) -> UInt64
    private static let classifierLookupEntry = featureSymbol(
        "kswiftk_lean_parser_classifier_lookup", as: ClassifierEntry.self
    )

    static func classifierLookup(query: (ClassifierLookupQuery) -> UInt8) -> ClassifierLookupWinner? {
        guard let entry = classifierLookupEntry else { return nil }
        return withoutActuallyEscaping(query) { callback in
            withUnsafePointer(to: callback) { context in
                let winner = entry(context) { context, operation in
                    let query = context.assumingMemoryBound(to: ((ClassifierLookupQuery) -> UInt8).self).pointee
                    return query(ClassifierLookupQuery(rawValue: operation)!)
                }
                return ClassifierLookupWinner(rawValue: winner)
            }
        }
    }
}
