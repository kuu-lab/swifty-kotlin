enum EnumLazyInitGuardChoice: Equatable {
    case none
    case enumEnsureInit(SymbolID)
    case localCompanionInit(SymbolID)
    case importedCompanionInit(SymbolID)
    case forwardReferenceMarker(SymbolID)
}

extension LeanParser {
    private static let enumLazyInitGuardBinding: EnumLazyInitGuardDecisionScalar? = {
        EnumLazyInitGuardDecisionScalar(resolve: resolveFeatureSymbol)
    }()

    static func enumLazyInitGuardChoice(
        enumEnsureInit: SymbolID?,
        localCompanionInit: SymbolID?,
        importedCompanionInit: SymbolID?,
        entryMarker: SymbolID?
    ) -> EnumLazyInitGuardChoice? {
        func word(_ symbol: SymbolID?) -> UInt32 {
            symbol.map { UInt32(bitPattern: $0.rawValue) } ?? .max
        }

        guard let decision = enumLazyInitGuardBinding?.call(EnumLazyInitGuardDecisionInput(
            enumEnsureInit: word(enumEnsureInit),
            localCompanionInit: word(localCompanionInit),
            importedCompanionInit: word(importedCompanionInit),
            entryMarker: word(entryMarker)
        )) else { return nil }

        let symbol = SymbolID(rawValue: Int32(bitPattern: decision.symbol))
        switch decision.route {
        case 0 where decision.symbol == 0:
            return EnumLazyInitGuardChoice.none
        case 1 where symbol == enumEnsureInit:
            return .enumEnsureInit(symbol)
        case 2 where symbol == localCompanionInit:
            return .localCompanionInit(symbol)
        case 3 where symbol == importedCompanionInit:
            return .importedCompanionInit(symbol)
        case 4 where symbol == entryMarker:
            return .forwardReferenceMarker(symbol)
        default:
            return nil
        }
    }
}
