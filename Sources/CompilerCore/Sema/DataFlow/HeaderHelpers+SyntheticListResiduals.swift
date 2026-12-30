
extension DataFlowSemaPhase {
    func registerSyntheticListStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        collectionInterfaceSymbol: SymbolID,
        bundledIndex: BundledDeclarationIndex = .empty) -> SymbolID {
        let listName = interner.intern("List")
        let listFQName = kotlinCollectionsPkg + [listName]
        // lookupNominal: `kotlin.collections.List` also names the bundled
        // `List(size, init)` factory; the factory must never receive nominal
        // decoration or own the List member shells (KUU-3246).
        let listInterfaceSymbol: SymbolID = if let existing = symbols.lookupNominal(fqName: listFQName) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: listName,
                fqName: listFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let listTypeParamSymbol = types.nominalTypeParameterSymbols(for: listInterfaceSymbol).first
            ?? ensureSyntheticTypeParameterSymbol(
                named: "E",
                in: listFQName,
                symbols: symbols,
                interner: interner
            )
        let listTypeParamType = types.make(.typeParam(TypeParamType(
            symbol: listTypeParamSymbol,
            nullability: .nonNull
        )))
        if types.nominalTypeParameterSymbols(for: listInterfaceSymbol).isEmpty {
            types.setNominalTypeParameterSymbols([listTypeParamSymbol], for: listInterfaceSymbol)
            types.setNominalTypeParameterVariances([.out], for: listInterfaceSymbol)
        }
        if !symbols.isSourceBackedSymbol(listInterfaceSymbol) {
            symbols.setDirectSupertypes([collectionInterfaceSymbol], for: listInterfaceSymbol)
            types.setNominalDirectSupertypes([collectionInterfaceSymbol], for: listInterfaceSymbol)
            symbols.setSupertypeTypeArgs(
                [.out(listTypeParamType)],
                for: listInterfaceSymbol,
                supertype: collectionInterfaceSymbol
            )
            types.setNominalSupertypeTypeArgs(
                [.out(listTypeParamType)],
                for: listInterfaceSymbol,
                supertype: collectionInterfaceSymbol
            )
        }

        registerListGetOperator(
            symbols: symbols,
            types: types,
            interner: interner,
            listFQName: listFQName,
            listInterfaceSymbol: listInterfaceSymbol,
            listTypeParamSymbol: listTypeParamSymbol,
            listTypeParamType: listTypeParamType,
            bundledIndex: bundledIndex
        )
        registerListSizeAndIterator(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            listFQName: listFQName,
            listInterfaceSymbol: listInterfaceSymbol,
            listTypeParamSymbol: listTypeParamSymbol,
            listTypeParamType: listTypeParamType,
            bundledIndex: bundledIndex
        )
        return listInterfaceSymbol
    }

    /// Register the `size`/`iterator` residual members on `kotlin.collections.List`.
    /// Checked source-linked declarations own their signatures and ABI.
    /// Keep residuals when the corresponding checked source declaration is
    /// absent or its migration is not yet complete.
    private func registerListSizeAndIterator(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        listFQName: [InternedString],
        listInterfaceSymbol: SymbolID,
        listTypeParamSymbol: SymbolID,
        listTypeParamType: TypeID,
        bundledIndex: BundledDeclarationIndex
    ) {
        // Registered inline because size is a .property, not a function.
        // The link is the Collection-level bridge, not __kk_list_size:
        // receivers statically typed List<Int> lower through the
        // unresolved-collection path to __kk_list_size anyway (they defer past
        // the external-link shortcut via shouldDeferCollectionSizePropertyRead),
        // while receivers of a user interface extending List keep the
        // Collection bridge — which unlike __kk_list_size knows how to reach
        // Kotlin-defined implementations via runtimeSourceCollectionSize.
        let sizeName = interner.intern("size")
        let sizeFQName = listFQName + [sizeName]
        if symbols.lookup(fqName: sizeFQName) == nil,
           !bundledIndex.containsSourceLinkedMemberProperty(
               owner: listFQName, name: sizeName, link: "__kk_list_size_checked"
           ) {
            let sizeSymbol = symbols.define(
                kind: .property,
                name: sizeName,
                fqName: sizeFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(listInterfaceSymbol, for: sizeSymbol)
            symbols.setExternalLinkName("__kk_collection_size", for: sizeSymbol)
            symbols.setPropertyType(types.intType, for: sizeSymbol)
        }

        let iteratorFQName = kotlinCollectionsPkg + [interner.intern("Iterator")]
        let iteratorName = interner.intern("iterator")
        let iteratorMemberFQName = listFQName + [iteratorName]
        if symbols.lookup(fqName: iteratorMemberFQName) == nil,
           !bundledIndex.contains(owner: listFQName, name: iteratorName, arity: 0),
           let iteratorSymbol = symbols.lookup(fqName: iteratorFQName)
        {
            let iteratorReturnType = types.make(.classType(ClassType(
                classSymbol: iteratorSymbol,
                args: [.out(listTypeParamType)],
                nullability: .nonNull
            )))
            let listReceiverType = types.make(.classType(ClassType(
                classSymbol: listInterfaceSymbol,
                args: [.out(listTypeParamType)],
                nullability: .nonNull
            )))
            let iteratorMemberSymbol = symbols.define(
                kind: .function,
                name: iteratorName,
                fqName: iteratorMemberFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .operatorFunction]
            )
            symbols.setParentSymbol(listInterfaceSymbol, for: iteratorMemberSymbol)
            symbols.setExternalLinkName("kk_list_iterator", for: iteratorMemberSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: listReceiverType,
                    parameterTypes: [],
                    returnType: iteratorReturnType,
                    typeParameterSymbols: [listTypeParamSymbol],
                    classTypeParameterCount: 1
                ),
                for: iteratorMemberSymbol
            )
        }
    }

    private func registerListGetOperator(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        listFQName: [InternedString],
        listInterfaceSymbol: SymbolID,
        listTypeParamSymbol: SymbolID,
        listTypeParamType: TypeID,
        bundledIndex: BundledDeclarationIndex
    ) {
        let listGetName = interner.intern("get")
        let listGetFQName = listFQName + [listGetName]
        guard symbols.lookup(fqName: listGetFQName) == nil,
              !bundledIndex.contains(owner: listFQName, name: listGetName, arity: 1)
        else {
            return
        }

        let listReceiverType = types.make(.classType(ClassType(
            classSymbol: listInterfaceSymbol,
            args: [.out(listTypeParamType)],
            nullability: .nonNull
        )))
        let listGetSymbol = symbols.define(
            kind: .function,
            name: listGetName,
            fqName: listGetFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic, .operatorFunction]
        )
        symbols.setParentSymbol(listInterfaceSymbol, for: listGetSymbol)
        symbols.setExternalLinkName("__kk_list_get", for: listGetSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: listReceiverType,
                parameterTypes: [types.intType],
                returnType: listTypeParamType,
                typeParameterSymbols: [listTypeParamSymbol],
                classTypeParameterCount: 1
            ),
            for: listGetSymbol
        )
    }

    func registerSyntheticAbstractListStub(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        abstractCollectionSymbol: SymbolID,
        listInterfaceSymbol: SymbolID
    ) -> SymbolID {
        let abstractListName = interner.intern("AbstractList")
        let abstractListFQName = kotlinCollectionsPkg + [abstractListName]
        let abstractListSymbol: SymbolID = if let existing = symbols.lookup(fqName: abstractListFQName) {
            existing
        } else {
            symbols.define(
                kind: .class,
                name: abstractListName,
                fqName: abstractListFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .abstractType]
            )
        }

        let typeParamSymbol = ensureSyntheticTypeParameterSymbol(
            named: "E",
            in: abstractListFQName,
            symbols: symbols,
            interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(
            symbol: typeParamSymbol,
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([typeParamSymbol], for: abstractListSymbol)
        types.setNominalTypeParameterVariances([.out], for: abstractListSymbol)

        let abstractListType = types.make(.classType(ClassType(
            classSymbol: abstractListSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))
        symbols.setPropertyType(abstractListType, for: abstractListSymbol)

        let directSupertypes = [abstractCollectionSymbol, listInterfaceSymbol]
        symbols.setDirectSupertypes(directSupertypes, for: abstractListSymbol)
        types.setNominalDirectSupertypes(directSupertypes, for: abstractListSymbol)
        symbols.setSupertypeTypeArgs(
            [.out(typeParamType)],
            for: abstractListSymbol,
            supertype: abstractCollectionSymbol
        )
        types.setNominalSupertypeTypeArgs(
            [.out(typeParamType)],
            for: abstractListSymbol,
            supertype: abstractCollectionSymbol
        )
        symbols.setSupertypeTypeArgs(
            [.out(typeParamType)],
            for: abstractListSymbol,
            supertype: listInterfaceSymbol
        )
        types.setNominalSupertypeTypeArgs(
            [.out(typeParamType)],
            for: abstractListSymbol,
            supertype: listInterfaceSymbol
        )

        registerSyntheticCollectionClassFunctionStub(
            name: "indexOf",
            ownerSymbol: abstractListSymbol,
            ownerFQName: abstractListFQName,
            ownerType: abstractListType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [typeParamType],
            returnType: types.intType,
            symbols: symbols,
            interner: interner
        )
        registerSyntheticCollectionClassFunctionStub(
            name: "lastIndexOf",
            ownerSymbol: abstractListSymbol,
            ownerFQName: abstractListFQName,
            ownerType: abstractListType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [typeParamType],
            returnType: types.intType,
            symbols: symbols,
            interner: interner
        )
        registerSyntheticCollectionClassFunctionStub(
            name: "subList",
            ownerSymbol: abstractListSymbol,
            ownerFQName: abstractListFQName,
            ownerType: abstractListType,
            typeParameterSymbol: typeParamSymbol,
            parameterTypes: [types.intType, types.intType],
            returnType: types.make(.classType(ClassType(
                classSymbol: listInterfaceSymbol,
                args: [.out(typeParamType)],
                nullability: .nonNull
            ))),
            symbols: symbols,
            interner: interner
        )

        let listIteratorFQName = kotlinCollectionsPkg + [interner.intern("ListIterator")]
        if let listIteratorSymbol = symbols.lookupNominal(fqName: listIteratorFQName) {
            let listIteratorType = types.make(.classType(ClassType(
                classSymbol: listIteratorSymbol,
                args: [.out(typeParamType)],
                nullability: .nonNull
            )))
            registerSyntheticCollectionClassFunctionStub(
                name: "listIterator",
                ownerSymbol: abstractListSymbol,
                ownerFQName: abstractListFQName,
                ownerType: abstractListType,
                typeParameterSymbol: typeParamSymbol,
                parameterTypes: [],
                returnType: listIteratorType,
                symbols: symbols,
                interner: interner
            )
            registerSyntheticCollectionClassFunctionStub(
                name: "listIterator",
                ownerSymbol: abstractListSymbol,
                ownerFQName: abstractListFQName,
                ownerType: abstractListType,
                typeParameterSymbol: typeParamSymbol,
                parameterTypes: [types.intType],
                returnType: listIteratorType,
                symbols: symbols,
                interner: interner
            )
        }

        let initName = interner.intern("<init>")
        let initFQName = abstractListFQName + [initName]
        if symbols.lookup(fqName: initFQName) == nil {
            let initSymbol = symbols.define(
                kind: .constructor,
                name: initName,
                fqName: initFQName,
                declSite: nil,
                visibility: .protected,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(abstractListSymbol, for: initSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: nil,
                    parameterTypes: [],
                    returnType: abstractListType,
                    valueParameterSymbols: [],
                    valueParameterHasDefaultValues: [],
                    valueParameterIsVararg: [],
                    typeParameterSymbols: [typeParamSymbol],
                    classTypeParameterCount: 1
                ),
                for: initSymbol
            )
        }

        return abstractListSymbol
    }
}
