extension DataFlowSemaPhase {
    @discardableResult
    func registerSyntheticMapEntryResiduals(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        bundledIndex: BundledDeclarationIndex
    ) -> (SymbolID, SymbolID)? {
        let mapName = interner.intern("Map")
        let mapFQName = kotlinCollectionsPkg + [mapName]
        guard let mapSymbol = symbols.lookup(fqName: mapFQName) else { return nil }

        // Hydrate an ordinary imported owner before installing any legacy
        // Map.K/V symbols. The nested Entry compatibility shell still uses
        // those legacy binders, not the imported Map's own parameters.
        let importedMapParameters = importedMapNominalTypeParameters(
            owner: mapSymbol, symbols: symbols, types: types
        )
        // Materialize the legacy K/V pair only for a missing nominal
        // declaration. Complete imported Map and Entry owners already have
        // separate binders; the compatibility names are unused in that case.
        func legacyMapParameters() -> (SymbolID, SymbolID) {
            let key = ensureSyntheticTypeParameterSymbol(
                named: "K", in: mapFQName, symbols: symbols, interner: interner
            )
            let value = ensureSyntheticTypeParameterSymbol(
                named: "V", in: mapFQName, symbols: symbols, interner: interner
            )
            return (key, value)
        }
        if importedMapParameters == nil {
            let (mapKeySymbol, mapValueSymbol) = legacyMapParameters()
            types.setNominalTypeParameterSymbols([mapKeySymbol, mapValueSymbol], for: mapSymbol)
            types.setNominalTypeParameterVariances([.invariant, .out], for: mapSymbol)
        }

        let entryName = interner.intern("Entry")
        let entryFQName = mapFQName + [entryName]
        let mutableMapName = interner.intern("MutableMap")
        let mutableMapFQName = kotlinCollectionsPkg + [mutableMapName]
        let mutableEntryName = interner.intern("MutableEntry")
        let mutableEntryFQName = mutableMapFQName + [mutableEntryName]
        let hasBundledEntryProperties = bundledIndex.contains(owner: entryFQName, name: interner.intern("key"), arity: 0)
            && bundledIndex.contains(owner: entryFQName, name: interner.intern("value"), arity: 0)
        let hasBundledMutableEntry = bundledIndex.contains(
            owner: mutableEntryFQName,
            name: interner.intern("setValue"),
            arity: 1
        )

        // Both source-owned entries getters can supply their own nested
        // declaration types. Keep the compatibility shells only when a
        // declaration or checked getter link is missing (old metadata/bare).
        let entriesName = interner.intern("entries")
        if hasBundledEntryProperties, hasBundledMutableEntry,
           bundledIndex.containsNominal(fqName: entryFQName),
           bundledIndex.containsNominal(fqName: mutableEntryFQName),
           bundledIndex.containsSourceLinkedMemberProperty(
               owner: mapFQName, name: entriesName, link: Self.sourceMapEntriesLink
           ),
           bundledIndex.containsSourceLinkedMemberProperty(
               owner: mutableMapFQName, name: entriesName, link: Self.sourceMapEntriesLink
           ) {
            return importedMapParameters
        }

        let entrySymbol: SymbolID
        if let existing = symbols.lookup(fqName: entryFQName) {
            entrySymbol = existing
        } else {
            entrySymbol = symbols.define(
                kind: .interface,
                name: entryName,
                fqName: entryFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        symbols.setParentSymbol(mapSymbol, for: entrySymbol)
        let importedEntryParameters = importedMapNominalTypeParameters(
            owner: entrySymbol, symbols: symbols, types: types
        )
        let (entryKeySymbol, entryValueSymbol) = importedEntryParameters ?? legacyMapParameters()
        if importedEntryParameters == nil {
            types.setNominalTypeParameterSymbols([entryKeySymbol, entryValueSymbol], for: entrySymbol)
            types.setNominalTypeParameterVariances([.out, .out], for: entrySymbol)
        }

        guard let mutableMapSymbol = symbols.lookup(fqName: mutableMapFQName) else { return importedMapParameters }

        let mutableEntrySymbol: SymbolID
        if let existing = symbols.lookup(fqName: mutableEntryFQName) {
            mutableEntrySymbol = existing
        } else {
            mutableEntrySymbol = symbols.define(
                kind: .interface,
                name: mutableEntryName,
                fqName: mutableEntryFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        symbols.setParentSymbol(mutableMapSymbol, for: mutableEntrySymbol)

        let importedMutableEntryParameters = importedMapNominalTypeParameters(
            owner: mutableEntrySymbol, symbols: symbols, types: types
        )
        let (mutableKeySymbol, mutableValueSymbol): (SymbolID, SymbolID)
        if let importedMutableEntryParameters {
            (mutableKeySymbol, mutableValueSymbol) = importedMutableEntryParameters
        } else {
            mutableKeySymbol = ensureSyntheticTypeParameterSymbol(
                named: "K",
                in: mutableEntryFQName,
                symbols: symbols,
                interner: interner
            )
            mutableValueSymbol = ensureSyntheticTypeParameterSymbol(
                named: "V",
                in: mutableEntryFQName,
                symbols: symbols,
                interner: interner
            )
            types.setNominalTypeParameterSymbols([mutableKeySymbol, mutableValueSymbol], for: mutableEntrySymbol)
            types.setNominalTypeParameterVariances([.invariant, .invariant], for: mutableEntrySymbol)
        }

        let mutableKeyType = types.make(.typeParam(TypeParamType(symbol: mutableKeySymbol, nullability: .nonNull)))
        let mutableValueType = types.make(.typeParam(TypeParamType(symbol: mutableValueSymbol, nullability: .nonNull)))
        let entryTypeArgs: [TypeArg] = [.out(mutableKeyType), .out(mutableValueType)]
        if importedMutableEntryParameters == nil {
            symbols.setDirectSupertypes([entrySymbol], for: mutableEntrySymbol)
            types.setNominalDirectSupertypes([entrySymbol], for: mutableEntrySymbol)
            symbols.setSupertypeTypeArgs(entryTypeArgs, for: mutableEntrySymbol, supertype: entrySymbol)
            types.setNominalSupertypeTypeArgs(entryTypeArgs, for: mutableEntrySymbol, supertype: entrySymbol)
        } else {
            // Imported binders own the declaration. Complete only the
            // compatibility Entry edge; retain other decoded supertypes and
            // prefer an existing declaration's projection over a legacy one.
            let symbolParents = symbols.directSupertypes(for: mutableEntrySymbol)
            if !symbolParents.contains(entrySymbol) {
                symbols.setDirectSupertypes(symbolParents + [entrySymbol], for: mutableEntrySymbol)
            }
            let nominalParents = types.directNominalSupertypes(for: mutableEntrySymbol)
            if !nominalParents.contains(entrySymbol) {
                types.setNominalDirectSupertypes(nominalParents + [entrySymbol], for: mutableEntrySymbol)
            }
            let symbolArgs = symbols.supertypeTypeArgs(for: mutableEntrySymbol, supertype: entrySymbol)
            let nominalArgs = types.nominalSupertypeTypeArgs(for: mutableEntrySymbol, supertype: entrySymbol)
            if symbolArgs.isEmpty {
                symbols.setSupertypeTypeArgs(
                    nominalArgs.isEmpty ? entryTypeArgs : nominalArgs,
                    for: mutableEntrySymbol, supertype: entrySymbol
                )
            }
            if nominalArgs.isEmpty {
                types.setNominalSupertypeTypeArgs(
                    symbolArgs.isEmpty ? entryTypeArgs : symbolArgs,
                    for: mutableEntrySymbol, supertype: entrySymbol
                )
            }
        }

        if hasBundledEntryProperties, hasBundledMutableEntry {
            return importedMapParameters
        }

        let keyType = types.make(.typeParam(TypeParamType(symbol: entryKeySymbol, nullability: .nonNull)))
        let valueType = types.make(.typeParam(TypeParamType(symbol: entryValueSymbol, nullability: .nonNull)))
        let entryReceiverType = types.make(.classType(ClassType(
            classSymbol: entrySymbol,
            args: [.out(keyType), .out(valueType)],
            nullability: .nonNull
        )))

        defineSyntheticMapEntryAccessor(
            symbols: symbols,
            interner: interner,
            entryFQName: entryFQName,
            entrySymbol: entrySymbol,
            receiverType: entryReceiverType,
            name: "key",
            returnType: keyType,
            externalLinkName: "__kk_pair_first",
            typeParameterSymbols: [entryKeySymbol, entryValueSymbol]
        )
        defineSyntheticMapEntryAccessor(
            symbols: symbols,
            interner: interner,
            entryFQName: entryFQName,
            entrySymbol: entrySymbol,
            receiverType: entryReceiverType,
            name: "value",
            returnType: valueType,
            externalLinkName: "__kk_pair_second",
            typeParameterSymbols: [entryKeySymbol, entryValueSymbol]
        )
        return importedMapParameters
    }

    private func defineSyntheticMapEntryAccessor(
        symbols: SymbolTable,
        interner: StringInterner,
        entryFQName: [InternedString],
        entrySymbol: SymbolID,
        receiverType: TypeID,
        name: String,
        returnType: TypeID,
        externalLinkName: String,
        typeParameterSymbols: [SymbolID]
    ) {
        let nameID = interner.intern(name)
        if BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: entryFQName, name: nameID, arity: 0
        ) {
            return
        }
        let fqName = entryFQName + [nameID]
        guard symbols.lookup(fqName: fqName) == nil else { return }
        let memberSymbol = symbols.define(
            kind: .function,
            name: nameID,
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        symbols.setParentSymbol(entrySymbol, for: memberSymbol)
        symbols.setExternalLinkName(externalLinkName, for: memberSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: [],
                returnType: returnType,
                typeParameterSymbols: typeParameterSymbols,
                classTypeParameterCount: typeParameterSymbols.count
            ),
            for: memberSymbol
        )
    }
}
