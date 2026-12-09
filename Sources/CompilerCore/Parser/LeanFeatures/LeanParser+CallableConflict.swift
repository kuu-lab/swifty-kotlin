extension LeanParser {
    enum CallableConflictComparison: UInt8 {
        case skip = 0
        case source = 1
        case jvmErased = 2
    }

    struct CallableConflictDeclaration {
        fileprivate let bits: UInt8

        init(flags: SymbolFlags, isPrivate: Bool, isTopLevel: Bool, isBundledStdlib: Bool) {
            bits = (flags.contains(.expectDeclaration) ? 1 : 0)
                | (flags.contains(.actualDeclaration) ? 2 : 0)
                | (flags.contains(.synthetic) ? 4 : 0)
                | (isPrivate ? 8 : 0)
                | (isTopLevel ? 16 : 0)
                | (flags.contains(.importedLibrary) ? 32 : 0)
                | (isBundledStdlib ? 64 : 0)
        }
    }

    private typealias CallableConflictEntry = @convention(c) (UInt8, UInt8, UInt8) -> UInt8

    private static let callableConflictEntry = featureSymbol(
        "kswiftk_lean_parser_callable_conflict_comparison", as: CallableConflictEntry.self
    )

    static func callableConflictComparison(
        incoming: CallableConflictDeclaration,
        existing: CallableConflictDeclaration,
        isJVM: Bool,
        importedStub: Bool,
        differentFiles: Bool
    ) -> CallableConflictComparison? {
        guard let compare = callableConflictEntry else { return nil }
        let context: UInt8 = (isJVM ? 1 : 0) | (importedStub ? 2 : 0) | (differentFiles ? 4 : 0)
        return CallableConflictComparison(rawValue: compare(incoming.bits, existing.bits, context))
    }
}
