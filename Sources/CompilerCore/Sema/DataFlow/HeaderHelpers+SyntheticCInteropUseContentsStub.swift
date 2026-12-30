extension DataFlowSemaPhase {
    /// fun <T : CStructVar, R> CValue<T>.useContents(block: T.() -> R): R
    ///
    /// Kotlin/Native declares this as a top-level extension that user code must
    /// import (`import kotlinx.cinterop.useContents`). The call itself is
    /// intercepted as a scope function before overload resolution (see
    /// `scopeUseContents`), so this symbol only exists to make the import
    /// resolve; without it `ScopeBuilder` reports KSWIFTK-SEMA-UNRESOLVED-IMPORT.
    func registerCInteropUseContentsStub(
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        cValueSymbol: SymbolID,
        cStructVarSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        registerCInteropBlockExtension(
            named: "useContents", cinteropPkg: cinteropPkg, cinteropPkgSymbol: cinteropPkgSymbol,
            bound: {
                types.make(.classType(ClassType(classSymbol: cStructVarSymbol, args: [], nullability: .nonNull)))
            },
            signatureTypes: { t, r in
                let receiver = types.make(.classType(ClassType(
                    classSymbol: cValueSymbol, args: [.invariant(t)], nullability: .nonNull
                )))
                let block = types.make(.functionType(FunctionType(
                    receiver: t, params: [], returnType: r, isSuspend: false, nullability: .nonNull
                )))
                return (receiver, block)
            },
            symbols: symbols, types: types, interner: interner
        )
    }

    /// Shared registration of the legacy lexical scope-function import signatures.
    /// Delay type construction until after allocating T/R to preserve TypeID order.
    func registerCInteropBlockExtension(
        named name: String,
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        bound: () -> TypeID,
        signatureTypes: (TypeID, TypeID) -> (receiver: TypeID, block: TypeID),
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let functionName = interner.intern(name)
        let functionFQName = cinteropPkg + [functionName]
        guard symbols.lookup(fqName: functionFQName) == nil else { return }

        let typeParameterName = interner.intern("T")
        let returnTypeParameterName = interner.intern("R")
        let typeParameterSymbol = symbols.define(
            kind: .typeParameter,
            name: typeParameterName,
            fqName: functionFQName + [typeParameterName],
            declSite: nil,
            visibility: .private,
            flags: []
        )
        let returnTypeParameterSymbol = symbols.define(
            kind: .typeParameter,
            name: returnTypeParameterName,
            fqName: functionFQName + [returnTypeParameterName],
            declSite: nil,
            visibility: .private,
            flags: []
        )
        let upperBound = bound()
        symbols.setTypeParameterUpperBounds([upperBound], for: typeParameterSymbol)

        let typeParameterType = types.make(.typeParam(TypeParamType(
            symbol: typeParameterSymbol,
            nullability: .nonNull
        )))
        let returnTypeParameterType = types.make(.typeParam(TypeParamType(
            symbol: returnTypeParameterSymbol,
            nullability: .nonNull
        )))
        let (receiverType, blockType) = signatureTypes(typeParameterType, returnTypeParameterType)

        let blockParamName = interner.intern("block")
        let blockParamSymbol = symbols.define(
            kind: .valueParameter,
            name: blockParamName,
            fqName: functionFQName + [blockParamName],
            declSite: nil,
            visibility: .private,
            flags: [.synthetic]
        )
        let functionSymbol = symbols.define(
            kind: .function,
            name: functionName,
            fqName: functionFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .inlineFunction, .requiresLexicalExtensionScope]
        )
        if let cinteropPkgSymbol {
            symbols.setParentSymbol(cinteropPkgSymbol, for: functionSymbol)
        }
        symbols.setParentSymbol(functionSymbol, for: typeParameterSymbol)
        symbols.setParentSymbol(functionSymbol, for: returnTypeParameterSymbol)
        symbols.setParentSymbol(functionSymbol, for: blockParamSymbol)

        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: [blockType],
                returnType: returnTypeParameterType,
                isSuspend: false,
                valueParameterSymbols: [blockParamSymbol],
                valueParameterHasDefaultValues: [false],
                valueParameterIsVararg: [false],
                typeParameterSymbols: [typeParameterSymbol, returnTypeParameterSymbol],
                typeParameterUpperBoundsList: [[upperBound], []],
                classTypeParameterCount: 0
            ),
            for: functionSymbol
        )
    }
}
