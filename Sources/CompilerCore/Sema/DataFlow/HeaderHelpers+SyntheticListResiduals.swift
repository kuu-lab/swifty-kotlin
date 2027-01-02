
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
        // The factory-only artifact can expose List without its interface.
        // Require the actual interface, not lookupNominal's callable fallback.
        let listInterfaceSymbol: SymbolID = if let existing = symbols.lookupAll(fqName: listFQName).first(where: {
            symbols.symbol($0)?.kind == .interface
        }) {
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
            ?? defineSyntheticInterfaceTypeParameter(
                named: "E", owner: listInterfaceSymbol, ownerFQName: listFQName,
                symbols: symbols, interner: interner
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
           let iteratorSymbol = lookupCollectionIteratorInterface(fqName: iteratorFQName, symbols: symbols)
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
        listInterfaceSymbol: SymbolID,
        producerIndex: BundledDeclarationIndex = .empty
    ) -> SymbolID {
        let abstractListName = interner.intern("AbstractList")
        let abstractListFQName = kotlinCollectionsPkg + [abstractListName]
        let abstractListSymbol = ensureSyntheticAbstractCollectionClass(
            name: abstractListName, fqName: abstractListFQName, symbols: symbols
        )

        let isImported = symbols.symbol(abstractListSymbol)?.flags.contains(.importedLibrary) == true
        let importedParameters = isImported ? types.nominalTypeParameterSymbols(for: abstractListSymbol) : []
        let importedParameter = importedParameters.count == 1 ? importedParameters.first : nil
        let typeParamSymbol = importedParameter ?? ensureSyntheticAbstractCollectionTypeParameter(
            owner: abstractListSymbol, fqName: abstractListFQName,
            symbols: symbols, types: types, interner: interner
        )
        let typeParamType = types.make(.typeParam(TypeParamType(
            symbol: typeParamSymbol,
            nullability: .nonNull
        )))
        if importedParameter == nil {
            types.setNominalTypeParameterSymbols([typeParamSymbol], for: abstractListSymbol)
            types.setNominalTypeParameterVariances([.out], for: abstractListSymbol)
        }

        let fallbackType = types.make(.classType(ClassType(
            classSymbol: abstractListSymbol,
            args: [.out(typeParamType)],
            nullability: .nonNull
        )))
        let declaredType = isImported ? symbols.propertyType(for: abstractListSymbol) : nil
        let abstractListType = declaredType ?? fallbackType
        if declaredType == nil {
            symbols.setPropertyType(abstractListType, for: abstractListSymbol)
        }

        let directSupertypes = [abstractCollectionSymbol, listInterfaceSymbol]
        if isImported {
            // Retain decoded parents and complete only missing legacy edges.
            // SymbolTable replaces its list, while TypeSystem may union it.
            let symbolParents = symbols.directSupertypes(for: abstractListSymbol)
            let missingSymbolParents = directSupertypes.filter { !symbolParents.contains($0) }
            if !missingSymbolParents.isEmpty {
                symbols.setDirectSupertypes(symbolParents + missingSymbolParents, for: abstractListSymbol)
            }
            let typeParents = types.directNominalSupertypes(for: abstractListSymbol)
            let missingTypeParents = directSupertypes.filter { !typeParents.contains($0) }
            if !missingTypeParents.isEmpty {
                types.setNominalDirectSupertypes(typeParents + missingTypeParents, for: abstractListSymbol)
            }
            for parent in directSupertypes {
                let symbolArgs = symbols.supertypeTypeArgs(for: abstractListSymbol, supertype: parent)
                let typeArgs = types.nominalSupertypeTypeArgs(for: abstractListSymbol, supertype: parent)
                let fallbackArgs: [TypeArg] = [.out(typeParamType)]
                if symbolArgs.isEmpty {
                    symbols.setSupertypeTypeArgs(typeArgs.isEmpty ? fallbackArgs : typeArgs, for: abstractListSymbol, supertype: parent)
                }
                if typeArgs.isEmpty {
                    types.setNominalSupertypeTypeArgs(symbolArgs.isEmpty ? fallbackArgs : symbolArgs, for: abstractListSymbol, supertype: parent)
                }
            }
        } else {
            symbols.setDirectSupertypes(directSupertypes, for: abstractListSymbol)
            types.setNominalDirectSupertypes(directSupertypes, for: abstractListSymbol)
            for parent in directSupertypes {
                symbols.setSupertypeTypeArgs([.out(typeParamType)], for: abstractListSymbol, supertype: parent)
                types.setNominalSupertypeTypeArgs([.out(typeParamType)], for: abstractListSymbol, supertype: parent)
            }
        }

        if abstractListProducerFile(abstractListSymbol, symbols: symbols, index: producerIndex) == nil {
            registerAbstractListMembers(
                owner: abstractListSymbol, ownerType: abstractListType, ownerName: abstractListFQName,
                parameter: typeParamSymbol, list: listInterfaceSymbol, source: nil,
                symbols: symbols, types: types, interner: interner
            )
        }

        registerSyntheticAbstractCollectionConstructor(
            ownerSymbol: abstractListSymbol, ownerFQName: abstractListFQName,
            ownerType: abstractListType, typeParameterSymbol: typeParamSymbol,
            symbols: symbols, interner: interner
        )

        return abstractListSymbol
    }

    private func abstractListProducerFile(
        _ id: SymbolID, symbols: SymbolTable, index: BundledDeclarationIndex
    ) -> FileID? {
        guard let owner = symbols.symbol(id), owner.kind == .class,
              owner.flags.intersection([.synthetic, .importedLibrary]).isEmpty,
              symbols.lookupNominal(fqName: owner.fqName) == id,
              let file = owner.declSite?.start.file, index.indexesUserSource(file),
              (symbols.sourceFileID(for: id) ?? file) == file
        else { return nil }
        return file
    }

    func registerMissingJVMAbstractListMembers(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner,
        producerIndex: BundledDeclarationIndex
    ) {
        let package = ["kotlin", "collections"].map(interner.intern)
        let name = package + [interner.intern("AbstractList")]
        guard let owner = symbols.lookupNominal(fqName: name),
              let file = abstractListProducerFile(owner, symbols: symbols, index: producerIndex),
              let ownerType = symbols.propertyType(for: owner),
              let parameter = types.nominalTypeParameterSymbols(for: owner).first,
              let list = symbols.lookupNominal(fqName: package + [interner.intern("List")])
        else { return }
        registerAbstractListMembers(
            owner: owner, ownerType: ownerType, ownerName: name,
            parameter: parameter, list: list, source: file,
            symbols: symbols, types: types, interner: interner
        )
    }

    private func registerAbstractListMembers(
        owner: SymbolID, ownerType: TypeID, ownerName: [InternedString],
        parameter: SymbolID, list: SymbolID, source: FileID?,
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let element = types.make(.typeParam(TypeParamType(symbol: parameter)))
        func register(_ name: String, _ parameters: [TypeID], returning collection: SymbolID? = nil) {
            let result = collection.map {
                types.make(.classType(ClassType(classSymbol: $0, args: [.out(element)])))
            } ?? types.intType
            registerSyntheticCollectionClassFunctionStub(
                name: name, ownerSymbol: owner, ownerFQName: ownerName, ownerType: ownerType,
                typeParameterSymbol: parameter, parameterTypes: parameters, returnType: result,
                symbols: symbols, interner: interner
            ) { member, signature in
                // A member extension is not the inherited ordinary
                // List member, even when its value parameters match.
                guard !member.flags.contains(.memberExtension) else { return false }
                guard let source else { return true }
                guard member.visibility == .public, member.declSite?.start.file == source,
                      (symbols.sourceFileID(for: member.id) ?? source) == source,
                      member.flags.intersection([.synthetic, .importedLibrary, .localFunction, .expectDeclaration]).isEmpty,
                      let receiver = signature.receiverType,
                      case let .classType(nominal) = types.kind(of: receiver),
                      nominal.classSymbol == owner, nominal.nullability == .nonNull,
                      nominal.args == [.invariant(element)],
                      signature.classTypeParameterCount == 1, signature.typeParameterSymbols == [parameter],
                      !signature.isSuspend, signature.contextReceiverTypes.isEmpty, signature.contextParameterTypes.isEmpty,
                      !signature.valueParameterIsVararg.contains(true), !signature.valueParameterHasDefaultValues.contains(true)
                else { return false }
                if signature.returnType == result { return true }
                guard let collection, case let .classType(returned) = types.kind(of: signature.returnType)
                else { return false }
                return returned.classSymbol == collection && returned.nullability == .nonNull
                    && returned.args == [.invariant(element)]
            }
        }
        register("indexOf", [element])
        register("lastIndexOf", [element])
        register("subList", [types.intType, types.intType], returning: list)
        if let iterator = symbols.lookupNominal(fqName: ownerName.dropLast() + [interner.intern("ListIterator")]) {
            register("listIterator", [], returning: iterator)
            register("listIterator", [types.intType], returning: iterator)
        }
    }
}
