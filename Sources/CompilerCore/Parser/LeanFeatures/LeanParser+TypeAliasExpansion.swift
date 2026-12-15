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
        let kind: LeanBindings.TypeAliasExpansion.ActualKind = switch actualKind {
        case .class: .classType
        case .typeAlias: .alias
        default: .absent
        }
        let row = TypeAliasTargetInput(
            isAlias: isAlias,
            isExpect: isExpect,
            actualKind: kind,
            nullable: nullable
        )
        let result = requireLeanResult(typeAliasTargetBinding?.call(row))
        return (requireLeanResult(TypeAliasRoute(rawValue: result.route)), result.makeNullable)
    }
}
