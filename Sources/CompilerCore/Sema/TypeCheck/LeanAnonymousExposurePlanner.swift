enum LeanAnonymousExposurePlanner {
    enum Resolution {
        case keepPrivate
        case descend
        case keepNominal(Nullability)
        case exposeSupertype(SymbolID, Nullability)
        case exposeAny(Nullability)
        case rejectMultipleSupertypes
    }

    static func resolve(
        ownerIsPrivate: Bool,
        isRoot: Bool,
        classType: ClassType?,
        ctx: TypeInferenceContext
    ) -> Resolution {
        let symbols = ctx.sema.symbols
        var symbolIsClass = false
        var symbolIsSynthetic = false
        var symbolIsObjectLiteral = false
        var supertypeSymbols: [SymbolID] = []
        var supertypeWords: [UInt64] = []
        var inputNullability: Nullability = .nonNull

        if let classType {
            inputNullability = classType.nullability
            let info = symbols.symbol(classType.classSymbol)
            symbolIsClass = info?.kind == .class
            symbolIsSynthetic = info?.flags.contains(.synthetic) == true
            symbolIsObjectLiteral = symbols.isObjectLiteralSynthetic(classType.classSymbol)

            let privateRoot = ownerIsPrivate && isRoot
            let mayNeedSupertypes = symbolIsClass && symbolIsSynthetic && symbolIsObjectLiteral
            if !privateRoot, mayNeedSupertypes {
                let knownNames = KnownCompilerNames(interner: ctx.interner)
                supertypeSymbols = symbols.directSupertypes(for: classType.classSymbol)
                supertypeWords = supertypeSymbols.map { supertype in
                    symbols.symbol(supertype)?.fqName == knownNames.kotlinAnyFQName ? 1 : 0
                }
            }
        }

        let result = requireLeanResult(LeanParser.runScan(AnonymousExposureInput(
            supertypes: supertypeWords,
            ownerIsPrivate: ownerIsPrivate,
            isRoot: isRoot,
            nodeIsClass: classType != nil,
            symbolIsClass: symbolIsClass,
            symbolIsSynthetic: symbolIsSynthetic,
            symbolIsObjectLiteralSynthetic: symbolIsObjectLiteral,
            nullability: nullabilityWord(inputNullability)
        )))
        let nullability = requireLeanResult(nullability(from: result.nullability))
        switch result.action {
        case 0:
            return .keepPrivate
        case 1:
            return .descend
        case 2:
            return .keepNominal(nullability)
        case 3:
            guard result.selectedIndex < UInt64(supertypeSymbols.count) else {
                preconditionFailure("Lean anonymous exposure selected an invalid supertype index.")
            }
            return .exposeSupertype(supertypeSymbols[Int(result.selectedIndex)], nullability)
        case 4:
            return .exposeAny(nullability)
        case 5:
            return .rejectMultipleSupertypes
        default:
            preconditionFailure("Lean anonymous exposure returned an unknown action.")
        }
    }

    private static func nullabilityWord(_ nullability: Nullability) -> UInt8 {
        switch nullability {
        case .nonNull: 0
        case .nullable: 1
        case .platformType: 2
        }
    }

    private static func nullability(from word: UInt8) -> Nullability? {
        switch word {
        case 0: .nonNull
        case 1: .nullable
        case 2: .platformType
        default: nil
        }
    }
}
