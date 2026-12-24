// swiftlint:disable file_length

extension DataFlowSemaPhase {
    func registerSyntheticCollectionStubs(
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner,
        bundledIndex: BundledDeclarationIndex = .empty,
        importedStdlibTopLevelFunctionExtension: ((BundledMemberKey) -> Bool)? = nil,
        skipStats: SyntheticStubSkipStatsCollector? = nil,
        isJVMTarget: Bool = false
    ) {
        let kotlinPkg: [InternedString] = [interner.intern("kotlin")]
        if symbols.lookup(fqName: kotlinPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("kotlin"),
                fqName: kotlinPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let kotlinCollectionsPkg: [InternedString] = [interner.intern("kotlin"), interner.intern("collections")]
        if symbols.lookup(fqName: kotlinCollectionsPkg) == nil {
            _ = symbols.define(
                kind: .package,
                name: interner.intern("collections"),
                fqName: kotlinCollectionsPkg,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }

        let iterableInterfaceSymbol = registerSyntheticIterableStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg
        )

        let collectionInterfaceSymbol = registerSyntheticCollectionStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            iterableInterfaceSymbol: iterableInterfaceSymbol,
            bundledIndex: bundledIndex,
            importedStdlibTopLevelFunctionExtension: importedStdlibTopLevelFunctionExtension,
            skipStats: skipStats
        )

        // The four abstract collection classes form one inheritance closure.
        // Native/Wasm bundled sources own their constructors and overrides.
        // Keep the existing bootstrap for incomplete source slices, cached
        // metadata, and JVM's JDK-facing class hierarchy.
        let hasSourceAbstractCollectionFamily = !isJVMTarget &&
            ["AbstractCollection", "AbstractMutableCollection", "AbstractList", "AbstractMutableList"].allSatisfy {
                bundledIndex.containsNominal(fqName: kotlinCollectionsPkg + [interner.intern($0)])
            }
        let abstractCollectionSymbol: SymbolID? = hasSourceAbstractCollectionFamily ? nil :
            registerSyntheticAbstractCollectionStub(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: kotlinCollectionsPkg,
                collectionInterfaceSymbol: collectionInterfaceSymbol
            )

        let mutableIterableInterfaceSymbol = registerSyntheticMutableIterableStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            iterableInterfaceSymbol: iterableInterfaceSymbol
        )

        let mutableCollectionInterfaceSymbol = registerSyntheticMutableCollectionStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            collectionInterfaceSymbol: collectionInterfaceSymbol,
            mutableIterableInterfaceSymbol: mutableIterableInterfaceSymbol
        )

        if !hasSourceAbstractCollectionFamily {
            registerSyntheticAbstractMutableCollectionStub(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: kotlinCollectionsPkg,
                collectionInterfaceSymbol: collectionInterfaceSymbol,
                mutableCollectionInterfaceSymbol: mutableCollectionInterfaceSymbol
            )
        }

        let listInterfaceSymbol = registerSyntheticListStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            collectionInterfaceSymbol: collectionInterfaceSymbol,
            bundledIndex: bundledIndex)

        if let abstractCollectionSymbol {
            _ = registerSyntheticAbstractListStub(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: kotlinCollectionsPkg,
                abstractCollectionSymbol: abstractCollectionSymbol,
                listInterfaceSymbol: listInterfaceSymbol
            )
        }

        let mutableListInterfaceSymbol = registerSyntheticMutableListStub(
            symbols: symbols, types: types, interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            listInterfaceSymbol: listInterfaceSymbol,
            mutableCollectionInterfaceSymbol: mutableCollectionInterfaceSymbol,
            mutableIterableInterfaceSymbol: mutableIterableInterfaceSymbol
        )
        if !hasSourceAbstractCollectionFamily {
            _ = registerSyntheticAbstractMutableListStub(
                symbols: symbols, types: types, interner: interner,
                kotlinCollectionsPkg: kotlinCollectionsPkg,
                listInterfaceSymbol: listInterfaceSymbol,
                mutableListInterfaceSymbol: mutableListInterfaceSymbol
            )
        }

        registerSyntheticMapEntryResiduals(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            bundledIndex: bundledIndex
        )
        registerSyntheticMapRuntimeResiduals(
            symbols: symbols,
            types: types,
            interner: interner,
            kotlinCollectionsPkg: kotlinCollectionsPkg,
            bundledIndex: bundledIndex
        )


        _ = registerSyntheticSequenceStub(
            packageFQName: [interner.intern("kotlin"), interner.intern("sequences")],
            symbols: symbols,
            types: types,
            interner: interner
        )
    }
}
