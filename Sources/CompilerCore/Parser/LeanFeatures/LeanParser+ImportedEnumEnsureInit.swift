enum ImportedEnumEnsureInitChoice: Equatable {
    case importedEnsureInit(SymbolID)
    case legacyCompanionInit(SymbolID)
    case none
}

extension LeanParser {
    private static let importedEnumEnsureInitBinding: ImportedEnumEnsureInitScalar? = {
        ImportedEnumEnsureInitScalar(resolve: resolveFeatureSymbol)
    }()

    static func importedEnumEnsureInitChoice(
        enumEnsureInit: SymbolID?,
        companionLazyInit: SymbolID?
    ) -> ImportedEnumEnsureInitChoice? {
        func word(_ symbol: SymbolID?) -> UInt32? {
            symbol.map { UInt32(bitPattern: $0.rawValue) }
        }

        guard let decision = importedEnumEnsureInitBinding?.call(ImportedEnumEnsureInitInput(
            enumEnsureInit: word(enumEnsureInit),
            companionLazyInit: word(companionLazyInit)
        )) else { return nil }

        let symbol = SymbolID(rawValue: Int32(bitPattern: decision.symbol))
        switch decision.route {
        case .none where decision.symbol == 0:
            return ImportedEnumEnsureInitChoice.none
        case .importedEnsureInit where symbol == enumEnsureInit:
            return .importedEnsureInit(symbol)
        case .legacyCompanionInit where symbol == companionLazyInit:
            return .legacyCompanionInit(symbol)
        default:
            return nil
        }
    }
}
