
extension DataFlowSemaPhase {
    func registerSyntheticExceptionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinPkg: [InternedString]
    ) {
        let nullableStringType = types.makeNullable(types.stringType)

        let runtimeExceptionSymbol = ensureClassSymbol(
            named: "RuntimeException",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        let negativeArraySizeSymbol = ensureClassSymbol(
            named: "NegativeArraySizeException",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        symbols.setDirectSupertypes([runtimeExceptionSymbol], for: negativeArraySizeSymbol)
        types.setNominalDirectSupertypes([runtimeExceptionSymbol], for: negativeArraySizeSymbol)
        let negativeArraySizeType = types.make(.classType(ClassType(
            classSymbol: negativeArraySizeSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(negativeArraySizeType, for: negativeArraySizeSymbol)
        symbols.insertFlags(.openType, for: negativeArraySizeSymbol)
        registerSyntheticConstructor(
            ownerSymbol: negativeArraySizeSymbol,
            ownerType: negativeArraySizeType,
            parameters: [],
            externalLinkName: "kk_negative_array_size_exception_new",
            symbols: symbols,
            interner: interner
        )
        registerSyntheticConstructor(
            ownerSymbol: negativeArraySizeSymbol,
            ownerType: negativeArraySizeType,
            parameters: [("message", nullableStringType)],
            externalLinkName: "kk_negative_array_size_exception_new_message",
            symbols: symbols,
            interner: interner
        )

    }

    func registerSyntheticPlatformExceptionConstructors(
        ownerSymbol: SymbolID,
        ownerType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        includeMessageOverload: Bool,
        throwableSymbol: SymbolID? = nil,
        noArgLinkName: String = "__kk_throwable_new",
        messageLinkName: String = "__kk_throwable_new",
        messageCauseLinkName: String = "__kk_throwable_new_with_cause"
    ) {
        registerSyntheticConstructor(
            ownerSymbol: ownerSymbol,
            ownerType: ownerType,
            parameters: [],
            externalLinkName: noArgLinkName,
            symbols: symbols,
            interner: interner
        )
        if includeMessageOverload {
            registerSyntheticConstructor(
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: [("message", types.stringType)],
                externalLinkName: messageLinkName,
                symbols: symbols,
                interner: interner
            )
        }
        if includeMessageOverload, let throwableSymbol {
            let nullableThrowableType = types.make(.classType(ClassType(
                classSymbol: throwableSymbol,
                args: [],
                nullability: .nullable
            )))
            registerSyntheticConstructor(
                ownerSymbol: ownerSymbol,
                ownerType: ownerType,
                parameters: [("message", types.stringType), ("cause", nullableThrowableType)],
                externalLinkName: messageCauseLinkName,
                symbols: symbols,
                interner: interner
            )
        }
    }


}
