extension LeanParser {
    enum TypeAliasEntryDecision: UInt8 {
        case substitute = 0
        case cycle = 1
        case depthLimit = 2
    }

    enum TypeAliasRoute: UInt8 {
        case keep = 0
        case followAlias = 1
        case useActualClass = 2
        case followActualAlias = 3
    }

    private static let typeAliasTargetBinding = TypeAliasTargetScalar(resolve: resolveFeatureSymbol)

    static func typeAliasEntry(
        symbol: SymbolID, visited: [SymbolID], depth: Int, limit: Int
    ) -> TypeAliasEntryDecision {
        let row = TypeAliasEntryInput(
            visited: visited.map { UInt64(UInt32(bitPattern: $0.rawValue)) },
            symbol: UInt64(UInt32(bitPattern: symbol.rawValue)),
            depth: UInt32(clamping: depth),
            limit: UInt32(limit)
        )
        let result = requireLeanResult(runScan(row))
        return requireLeanResult(TypeAliasEntryDecision(rawValue: result.decision))
    }

    static func typeAliasTarget(
        isAlias: Bool, isExpect: Bool, actualKind: SymbolKind?, nullable: Bool
    ) -> (route: TypeAliasRoute, makeNullable: Bool) {
        let kind: UInt8 = switch actualKind {
        case .class: 1
        case .typeAlias: 2
        default: 0
        }
        let row = TypeAliasTargetInput(
            isAlias: isAlias ? 1 : 0,
            isExpect: isExpect ? 1 : 0,
            actualKind: kind,
            nullable: nullable ? 1 : 0
        )
        let result = requireLeanResult(typeAliasTargetBinding?.call(row))
        return (requireLeanResult(TypeAliasRoute(rawValue: result.route)), result.makeNullable != 0)
    }
}
