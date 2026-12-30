extension DataFlowSemaPhase {
    static let sourceMapEntriesLink = "__kk_map_entries_checked"

    func registerSyntheticMapRuntimeResiduals(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        kotlinCollectionsPkg: [InternedString],
        bundledIndex: BundledDeclarationIndex = .empty
    ) {
        let mapFQName = kotlinCollectionsPkg + [interner.intern("Map")]
        guard let mapSymbol = symbols.lookup(fqName: mapFQName) else { return }

        let mapKeySymbol = ensureSyntheticTypeParameterSymbol(
            named: "K",
            in: mapFQName,
            symbols: symbols,
            interner: interner
        )
        let mapValueSymbol = ensureSyntheticTypeParameterSymbol(
            named: "V",
            in: mapFQName,
            symbols: symbols,
            interner: interner
        )
        types.setNominalTypeParameterSymbols([mapKeySymbol, mapValueSymbol], for: mapSymbol)
        types.setNominalTypeParameterVariances([.invariant, .out], for: mapSymbol)

        func readOnlyMapProperty(_ name: String, type: TypeID, link: String) {
            registerSyntheticMapProperty(
                symbols: symbols, interner: interner,
                owner: mapSymbol, ownerFQName: mapFQName,
                name: name, propertyType: type, externalLinkName: link
            )
        }

        let keyType = types.make(.typeParam(TypeParamType(symbol: mapKeySymbol, nullability: .nonNull)))
        let valueType = types.make(.typeParam(TypeParamType(symbol: mapValueSymbol, nullability: .nonNull)))
        let entrySymbol = symbols.lookup(
            fqName: mapFQName + [interner.intern("Entry")]
        )
        let setSymbol = symbols.lookup(fqName: kotlinCollectionsPkg + [interner.intern("Set")])
        let collectionSymbol = symbols.lookup(
            fqName: kotlinCollectionsPkg + [interner.intern("Collection")]
        )

        let sourceEntriesLink = Self.sourceMapEntriesLink
        let entriesName = interner.intern("entries")
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mapFQName, name: entriesName, link: sourceEntriesLink
        ), let setSymbol, let entrySymbol {
            let entryType = types.make(.classType(ClassType(
                classSymbol: entrySymbol,
                args: [.out(keyType), .out(valueType)],
                nullability: .nonNull
            )))
            let entriesType = types.make(.classType(ClassType(
                classSymbol: setSymbol,
                args: [.out(entryType)],
                nullability: .nonNull
            )))
            readOnlyMapProperty("entries", type: entriesType, link: "__kk_map_entries")
        }
        let sourceKeysLink = "__kk_map_keys_checked"
        let keysName = interner.intern("keys")
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mapFQName, name: keysName, link: sourceKeysLink
        ), let setSymbol {
            let keysType = types.make(.classType(ClassType(
                classSymbol: setSymbol,
                args: [.out(keyType)],
                nullability: .nonNull
            )))
            readOnlyMapProperty("keys", type: keysType, link: "__kk_map_keys")
        }
        let sourceValuesLink = "__kk_map_values_checked"
        let valuesName = interner.intern("values")
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mapFQName, name: valuesName, link: sourceValuesLink
        ), let collectionSymbol {
            let valuesType = types.make(.classType(ClassType(
                classSymbol: collectionSymbol,
                args: [.out(valueType)],
                nullability: .nonNull
            )))
            readOnlyMapProperty("values", type: valuesType, link: "__kk_map_values")
        }
        let sourceSizeLink = "__kk_map_size_checked"
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mapFQName, name: interner.intern("size"), link: sourceSizeLink
        ) {
            readOnlyMapProperty("size", type: types.intType, link: "__kk_map_size")
        }

        let mutableMapFQName = kotlinCollectionsPkg + [interner.intern("MutableMap")]
        guard let mutableMapSymbol = symbols.lookup(fqName: mutableMapFQName) else { return }
        let mutableKeySymbol = ensureSyntheticTypeParameterSymbol(
            named: "K",
            in: mutableMapFQName,
            symbols: symbols,
            interner: interner
        )
        let mutableValueSymbol = ensureSyntheticTypeParameterSymbol(
            named: "V",
            in: mutableMapFQName,
            symbols: symbols,
            interner: interner
        )
        types.setNominalTypeParameterSymbols([mutableKeySymbol, mutableValueSymbol], for: mutableMapSymbol)
        types.setNominalTypeParameterVariances([.invariant, .invariant], for: mutableMapSymbol)
        let mutableKeyType = types.make(.typeParam(TypeParamType(symbol: mutableKeySymbol, nullability: .nonNull)))
        let mutableValueType = types.make(.typeParam(TypeParamType(symbol: mutableValueSymbol, nullability: .nonNull)))
        let mutableMapSupertypeArgs: [TypeArg] = [
            .invariant(mutableKeyType),
            .out(mutableValueType),
        ]
        symbols.setDirectSupertypes([mapSymbol], for: mutableMapSymbol)
        types.setNominalDirectSupertypes([mapSymbol], for: mutableMapSymbol)
        symbols.setSupertypeTypeArgs(
            mutableMapSupertypeArgs,
            for: mutableMapSymbol,
            supertype: mapSymbol
        )
        types.setNominalSupertypeTypeArgs(
            mutableMapSupertypeArgs,
            for: mutableMapSymbol,
            supertype: mapSymbol
        )
        func mutableMapProperty(_ name: String, type: TypeID, link: String) {
            registerSyntheticMapProperty(
                symbols: symbols, interner: interner,
                owner: mutableMapSymbol, ownerFQName: mutableMapFQName,
                name: name, propertyType: type, externalLinkName: link
            )
        }

        let mutableReceiverType = types.make(.classType(ClassType(
            classSymbol: mutableMapSymbol,
            args: [.invariant(mutableKeyType), .invariant(mutableValueType)],
            nullability: .nonNull
        )))
        let mapParameterType = types.make(.classType(ClassType(
            classSymbol: mapSymbol,
            args: [.out(mutableKeyType), .out(mutableValueType)],
            nullability: .nonNull
        )))

        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mutableMapFQName, name: entriesName, link: sourceEntriesLink
        ), let mutableSetSymbol = symbols.lookup(
            fqName: kotlinCollectionsPkg + [interner.intern("MutableSet")]
        ),
           let mutableEntrySymbol = symbols.lookup(
               fqName: mutableMapFQName + [interner.intern("MutableEntry")]
           )
        {
            let mutableEntryType = types.make(.classType(ClassType(
                classSymbol: mutableEntrySymbol,
                args: [.invariant(mutableKeyType), .invariant(mutableValueType)],
                nullability: .nonNull
            )))
            let entriesType = types.make(.classType(ClassType(
                classSymbol: mutableSetSymbol,
                args: [.invariant(mutableEntryType)],
                nullability: .nonNull
            )))
            mutableMapProperty("entries", type: entriesType, link: "__kk_map_entries")
        }

        // `MutableMap` must override `keys`/`values` with the mutable
        // covariant types (`MutableSet<K>` / `MutableCollection<V>`),
        // matching real Kotlin's `MutableMap<K, V>` declaration. Without
        // this, a value statically typed as the bare `MutableMap<K, V>`
        // interface (e.g. `mutableMapOf(...)`'s return type) inherits
        // `Map.keys: Set<K>` / `Map.values: Collection<V>`, so
        // `.remove()`/`.clear()`/etc. are unresolved even though the
        // `entries` override above already lets `MutableSet` operations
        // through.
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mutableMapFQName, name: keysName, link: sourceKeysLink
        ), let mutableSetSymbol = symbols.lookup(
            fqName: kotlinCollectionsPkg + [interner.intern("MutableSet")]
        ) {
            let keysType = types.make(.classType(ClassType(
                classSymbol: mutableSetSymbol,
                args: [.invariant(mutableKeyType)],
                nullability: .nonNull
            )))
            mutableMapProperty("keys", type: keysType, link: "__kk_map_keys")
        }
        if !bundledIndex.containsSourceLinkedMemberProperty(
            owner: mutableMapFQName, name: valuesName, link: sourceValuesLink
        ), let mutableCollectionSymbol = symbols.lookup(
            fqName: kotlinCollectionsPkg + [interner.intern("MutableCollection")]
        ) {
            let valuesType = types.make(.classType(ClassType(
                classSymbol: mutableCollectionSymbol,
                args: [.invariant(mutableValueType)],
                nullability: .nonNull
            )))
            mutableMapProperty("values", type: valuesType, link: "__kk_map_values")
        }

        if !bundledIndex.contains(owner: mutableMapFQName, name: interner.intern("put"), arity: 2) {
            registerSyntheticMapFunction(
                symbols: symbols,
                interner: interner,
                owner: mutableMapSymbol,
                ownerFQName: mutableMapFQName,
                name: "put",
                receiverType: mutableReceiverType,
                parameterTypes: [mutableKeyType, mutableValueType],
                returnType: types.makeNullable(mutableValueType),
                externalLinkName: "__kk_mutable_map_put",
                flags: [.synthetic, .throwingFunction],
                typeParameterSymbols: [mutableKeySymbol, mutableValueSymbol]
            )
        }
        if !bundledIndex.contains(owner: mutableMapFQName, name: interner.intern("putAll"), arity: 1) {
            registerSyntheticMapFunction(
                symbols: symbols,
                interner: interner,
                owner: mutableMapSymbol,
                ownerFQName: mutableMapFQName,
                name: "putAll",
                receiverType: mutableReceiverType,
                parameterTypes: [mapParameterType],
                returnType: types.unitType,
                externalLinkName: "__kk_mutable_map_putAll",
                flags: [.synthetic, .throwingFunction],
                typeParameterSymbols: [mutableKeySymbol, mutableValueSymbol]
            )
        }
    }


    private func registerSyntheticMapProperty(
        symbols: SymbolTable,
        interner: StringInterner,
        owner: SymbolID,
        ownerFQName: [InternedString],
        name: String,
        propertyType: TypeID,
        externalLinkName: String
    ) {
        let nameID = interner.intern(name)
        let fqName = ownerFQName + [nameID]
        let propertySymbol: SymbolID
        if let existing = symbols.lookupAll(fqName: fqName).first(where: { symbolID in
            symbols.symbol(symbolID)?.kind == .property
                && symbols.parentSymbol(for: symbolID) == owner
        }) {
            propertySymbol = existing
        } else {
            propertySymbol = symbols.define(
                kind: .property,
                name: nameID,
                fqName: fqName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            symbols.setParentSymbol(owner, for: propertySymbol)
        }
        symbols.setPropertyType(propertyType, for: propertySymbol)
        symbols.setExternalLinkName(externalLinkName, for: propertySymbol)
    }

    private func registerSyntheticMapFunction(
        symbols: SymbolTable,
        interner: StringInterner,
        owner: SymbolID,
        ownerFQName: [InternedString],
        name: String,
        receiverType: TypeID,
        parameterTypes: [TypeID],
        returnType: TypeID,
        externalLinkName: String,
        flags: SymbolFlags,
        typeParameterSymbols: [SymbolID]
    ) {
        let nameID = interner.intern(name)
        let fqName = ownerFQName + [nameID]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: fqName, work: { [self] in
            registerSyntheticMapFunction(
                symbols: symbols,
                interner: interner,
                owner: owner,
                ownerFQName: ownerFQName,
                name: name,
                receiverType: receiverType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                externalLinkName: externalLinkName,
                flags: flags,
                typeParameterSymbols: typeParameterSymbols
            )
        }) {
            return
        }
        if let existing = symbols.lookupAll(fqName: fqName).first(where: { symbolID in
            guard let signature = symbols.functionSignature(for: symbolID) else { return false }
            return symbols.parentSymbol(for: symbolID) == owner
                && signature.parameterTypes == parameterTypes
        }) {
            symbols.setExternalLinkName(externalLinkName, for: existing)
            return
        }
        let memberSymbol = symbols.define(
            kind: .function,
            name: nameID,
            fqName: fqName,
            declSite: nil,
            visibility: .public,
            flags: flags
        )
        symbols.setParentSymbol(owner, for: memberSymbol)
        symbols.setExternalLinkName(externalLinkName, for: memberSymbol)
        symbols.setFunctionSignature(
            FunctionSignature(
                receiverType: receiverType,
                parameterTypes: parameterTypes,
                returnType: returnType,
                typeParameterSymbols: typeParameterSymbols,
                classTypeParameterCount: typeParameterSymbols.count
            ),
            for: memberSymbol
        )
    }
}
