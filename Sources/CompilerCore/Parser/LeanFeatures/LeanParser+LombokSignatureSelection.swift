extension LeanParser {
    static func lombokMatchingCallable(
        in candidates: [SymbolID],
        kind: SymbolKind,
        owner: SymbolID,
        arity: Int,
        symbols: SymbolTable
    ) -> SymbolID? {
        var words: [UInt64] = []
        words.reserveCapacity(candidates.count * 3)
        for candidate in candidates {
            words.append(lombokKindCode(symbols.symbol(candidate)?.kind))
            words.append(symbols.parentSymbol(for: candidate).map(lombokOwnerCode) ?? UInt64.max)
            words.append(symbols.functionSignature(for: candidate).map { UInt64($0.parameterTypes.count) } ?? UInt64.max)
        }
        let result = requireLeanResult(runScan(LombokMatchingCallableInput(
            candidates: words,
            kind: lombokKindCode(kind),
            owner: lombokOwnerCode(owner),
            arity: UInt64(arity)
        )))
        return lombokSelectedSymbol(result.indexPlusOne, in: candidates)
    }

    static func lombokSuperclass(in supertypes: [SymbolID], symbols: SymbolTable) -> SymbolID? {
        let kinds = supertypes.map { lombokKindCode(symbols.symbol($0)?.kind) }
        let result = requireLeanResult(runScan(LombokSuperclassInput(kinds: kinds)))
        return lombokSelectedSymbol(result.indexPlusOne, in: supertypes)
    }

    private static func lombokOwnerCode(_ owner: SymbolID) -> UInt64 {
        UInt64(UInt32(bitPattern: owner.rawValue))
    }

    private static func lombokKindCode(_ kind: SymbolKind?) -> UInt64 {
        switch kind {
        case .constructor: 1
        case .function: 2
        case .class: 3
        case .enumClass: 4
        default: 0
        }
    }

    private static func lombokSelectedSymbol(_ indexPlusOne: UInt64, in candidates: [SymbolID]) -> SymbolID? {
        guard indexPlusOne != 0 else { return nil }
        let index = Int(exactly: indexPlusOne - 1).flatMap { candidates.indices.contains($0) ? $0 : nil }
        return candidates[requireLeanResult(index)]
    }
}
