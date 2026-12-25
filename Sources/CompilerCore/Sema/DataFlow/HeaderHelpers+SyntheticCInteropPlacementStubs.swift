extension DataFlowSemaPhase {
    /// The two free overloads share name, arity, and ABI but have different
    /// parameter types. Wait for ordinary headers (or lazy library signatures)
    /// rather than letting an early arity-only placeholder claim either one.
    func registerMissingCInteropFreeFallbacks(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let pkg = ["kotlinx", "cinterop"].map(interner.intern)
        let ownerFQName = pkg + [interner.intern("NativeFreeablePlacement")]
        guard let owner = symbols.lookupNominal(fqName: ownerFQName),
              let pointer = symbols.lookupNominal(fqName: pkg + [interner.intern("CPointer")]),
              let nativePtr = symbols.lookupNominal(fqName: pkg + [interner.intern("NativePtr")])
        else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let pointerType = types.make(.classType(ClassType(classSymbol: pointer, args: [.star], nullability: .nullable)))
        let nativePtrType = types.make(.classType(ClassType(classSymbol: nativePtr, args: [], nullability: .nonNull)))
        let freeFQName = ownerFQName + [interner.intern("free")]
        let link = "kk_native_placement_free"
        let existing = symbols.lookupAll(fqName: freeFQName)
        for parameter in [pointerType, nativePtrType] {
            if existing.contains(where: { id in
                guard let signature = symbols.functionSignature(for: id),
                      symbols.parentSymbol(for: id) == owner,
                      symbols.externalLinkName(for: id) == link,
                      signature.hasStableParameterNames,
                      signature.valueParameterSymbols.count == 1,
                      let parameterSymbol = signature.valueParameterSymbols.first,
                      symbols.symbol(parameterSymbol)?.name == interner.intern("ptr")
                else { return false }
                return signature.receiverType == receiver && signature.parameterTypes == [parameter]
                    && signature.returnType == types.unitType && signature.typeParameterSymbols.isEmpty
                    && signature.contextReceiverTypes.isEmpty && signature.contextParameterTypes.isEmpty
                    && !signature.isSuspend && !signature.canThrow
                    && !signature.valueParameterHasDefaultValues.contains(true)
                    && !signature.valueParameterIsVararg.contains(true)
            }) { continue }
            registerSyntheticNativeMemberFunction(
                named: "free", ownerSymbol: owner, receiverType: receiver,
                parameters: [(name: "ptr", type: parameter)], returnType: types.unitType,
                externalLinkName: link, symbols: symbols, interner: interner
            )
        }
    }

    func registerCInteropMemScopedStub(
        cinteropPkg: [InternedString],
        memScopeType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let memScopedName = interner.intern("memScoped")
        let memScopedFQName = cinteropPkg + [memScopedName]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: memScopedFQName, work: { [self] in
            registerCInteropMemScopedStub(
                cinteropPkg: cinteropPkg,
                memScopeType: memScopeType,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }) {
            return
        }
        if !symbols.lookupAll(fqName: memScopedFQName).contains(where: { symbolID in
            guard let sig = symbols.functionSignature(for: symbolID) else { return false }
            return sig.receiverType == nil && sig.parameterTypes.count == 1 && sig.typeParameterSymbols.count == 1
        }) {
            let memScopedRName = interner.intern("R")
            let memScopedRFQName = memScopedFQName + [memScopedRName]
            let memScopedRSymbol = symbols.define(
                kind: .typeParameter,
                name: memScopedRName,
                fqName: memScopedRFQName,
                declSite: nil,
                visibility: .private,
                flags: []
            )
            let memScopedRType = types.make(.typeParam(TypeParamType(
                symbol: memScopedRSymbol,
                nullability: .nonNull
            )))
            let memScopedBlockType = types.make(.functionType(FunctionType(
                receiver: memScopeType,
                params: [],
                returnType: memScopedRType,
                isSuspend: false,
                nullability: .nonNull
            )))
            let memScopedBlockName = interner.intern("block")
            let memScopedBlockSymbol = symbols.define(
                kind: .valueParameter,
                name: memScopedBlockName,
                fqName: memScopedFQName + [memScopedBlockName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
            let memScopedSymbolID = symbols.define(
                kind: .function,
                name: memScopedName,
                fqName: memScopedFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic, .inlineFunction]
            )
            if let packageSymbol = symbols.lookup(fqName: cinteropPkg) {
                symbols.setParentSymbol(packageSymbol, for: memScopedSymbolID)
            }
            symbols.setParentSymbol(memScopedSymbolID, for: memScopedRSymbol)
            symbols.setParentSymbol(memScopedSymbolID, for: memScopedBlockSymbol)
            symbols.setPropertyType(memScopedBlockType, for: memScopedBlockSymbol)
            symbols.setFunctionSignature(
                FunctionSignature(
                    receiverType: nil,
                    parameterTypes: [memScopedBlockType],
                    returnType: memScopedRType,
                    isSuspend: false,
                    valueParameterSymbols: [memScopedBlockSymbol],
                    valueParameterHasDefaultValues: [false],
                    valueParameterIsVararg: [false],
                    typeParameterSymbols: [memScopedRSymbol],
                    typeParameterUpperBoundsList: [[]],
                    classTypeParameterCount: 0
                ),
                for: memScopedSymbolID
            )
        }
    }

    func registerCInteropPlacementScopeMembers(
        cinteropPkg: [InternedString],
        cinteropPkgSymbol: SymbolID?,
        cVariableType: TypeID,
        cPointerSymbol: SymbolID,
        nativePlacementSymbol: SymbolID,
        nativePlacementType: TypeID,
        nativeFreeablePlacementType: TypeID,
        autofreeScopeSymbol: SymbolID,
        autofreeScopeType: TypeID,
        arenaSymbol: SymbolID,
        arenaType: TypeID,
        memScopeSymbol: SymbolID,
        memScopeType: TypeID,
        nativePtrType: TypeID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        let allocTName = interner.intern("T")
        let allocFunctionFQName = cinteropPkg + [interner.intern("NativePlacement"), interner.intern("alloc")]
        let placementAllocT: SymbolID = if let existing = symbols.lookup(fqName: allocFunctionFQName + [allocTName]) {
            existing
        } else {
            symbols.define(
                kind: .typeParameter,
                name: allocTName,
                fqName: allocFunctionFQName + [allocTName],
                declSite: nil,
                visibility: .private,
                flags: [.synthetic, .reifiedTypeParameter]
            )
        }
        symbols.setTypeParameterUpperBounds([cVariableType], for: placementAllocT)
        let placementAllocTType = types.make(.typeParam(TypeParamType(
            symbol: placementAllocT,
            nullability: .nonNull
        )))
        registerSyntheticNativeMemberFunction(
            named: "alloc",
            ownerSymbol: nativePlacementSymbol,
            receiverType: nativePlacementType,
            parameters: [],
            returnType: placementAllocTType,
            typeParameterSymbols: [placementAllocT],
            typeParameterUpperBoundsList: [[cVariableType]],
            reifiedTypeParameterIndices: [0],
            flags: [.synthetic, .inlineFunction],
            externalLinkName: "kk_arena_alloc_var",
            symbols: symbols,
            interner: interner
        )
        for lengthType in [types.longType, types.intType] {
            let allocArrayTName = interner.intern("T")
            let allocArrayFunctionFQName = cinteropPkg + [interner.intern("NativePlacement"), interner.intern("allocArray")]
                + (lengthType == types.intType ? [interner.intern("$intLength")] : [])
            let placementAllocArrayT: SymbolID = if let existing = symbols.lookup(fqName: allocArrayFunctionFQName + [allocArrayTName]) {
                existing
            } else {
                symbols.define(
                    kind: .typeParameter,
                    name: allocArrayTName,
                    fqName: allocArrayFunctionFQName + [allocArrayTName],
                    declSite: nil,
                    visibility: .private,
                    flags: [.synthetic, .reifiedTypeParameter]
                )
            }
            symbols.setTypeParameterUpperBounds([cVariableType], for: placementAllocArrayT)
            let placementAllocArrayTType = types.make(.typeParam(TypeParamType(
                symbol: placementAllocArrayT,
                nullability: .nonNull
            )))
            let allocArrayReturnType = types.make(.classType(ClassType(
                classSymbol: cPointerSymbol,
                args: [.invariant(placementAllocArrayTType)],
                nullability: .nonNull
            )))
            registerSyntheticNativeMemberFunction(
                named: "allocArray",
                ownerSymbol: nativePlacementSymbol,
                receiverType: nativePlacementType,
                parameters: [(name: "length", type: lengthType)],
                returnType: allocArrayReturnType,
                typeParameterSymbols: [placementAllocArrayT],
                typeParameterUpperBoundsList: [[cVariableType]],
                reifiedTypeParameterIndices: [0],
                flags: [.synthetic, .inlineFunction],
                externalLinkName: "kk_arena_alloc_array",
                symbols: symbols,
                interner: interner
            )
        }
        // Source NativePlacement owns the unique arity-two raw member.
        // Preserve only the declaration-free bootstrap for allocRaw.
        if !BundledSyntheticStubRegistration.bundledIndex.contains(
            ownerFQName: cinteropPkg + [interner.intern("NativePlacement")],
            name: interner.intern("allocRaw"), arity: 2
        ) {
            registerSyntheticNativeMemberFunction(
                named: "allocRaw",
                ownerSymbol: nativePlacementSymbol,
                receiverType: nativePlacementType,
                parameters: [
                    (name: "size", type: types.longType),
                    (name: "align", type: types.intType),
                ],
                returnType: nativePtrType,
                externalLinkName: "kk_arena_alloc_raw",
                symbols: symbols,
                interner: interner
            )
        }
        // NOTE: upstream also declares `alloc(size: Long, align: Int)` on
        // NativePlacement returning COpaquePointer. Omitted here — the bridge
        // returns a NativePtr box, and `allocRaw` covers the raw path.

        registerSyntheticNativeMemberFunction(
            named: "clear",
            ownerSymbol: autofreeScopeSymbol,
            receiverType: autofreeScopeType,
            parameters: [],
            returnType: types.unitType,
            externalLinkName: "kk_arena_clear",
            canThrow: true,
            symbols: symbols,
            interner: interner
        )
        let constructorIndex = BundledSyntheticStubRegistration.bundledIndex
        for (owner, ownerType, name, link) in [
            (arenaSymbol, arenaType, "Arena", "kk_arena_new"),
            (memScopeSymbol, memScopeType, "MemScope", "kk_memscope_new"),
        ] {
            let fqn = cinteropPkg + [interner.intern(name)]
            // A real source class with its zero-argument constructor owns the
            // ABI. Older/bare consumers still need the opaque handle anchor.
            // Imported constructors are already deduplicated by signature.
            if constructorIndex.containsNominal(fqName: fqn),
               constructorIndex.contains(ownerFQName: fqn, name: interner.intern("<init>"), arity: 0) {
                continue
            }
            registerNativeConcurrentConstructor(
                ownerSymbol: owner, ownerType: ownerType, externalLinkName: link,
                parameters: [], defaultValues: [], symbols: symbols, interner: interner
            )
        }

        let nativeHeapPropertyName = interner.intern("nativeHeap")
        let nativeHeapPropertyFQName = cinteropPkg + [nativeHeapPropertyName]
        let bundledIndex = BundledSyntheticStubRegistration.bundledIndex
        // The ordinary top-level property uses the package/name/arity-zero key
        // in both source and imported metadata. Keep the bare bridge only
        // when no bundled declaration or previously imported property exists.
        if !bundledIndex.contains(ownerFQName: cinteropPkg, name: nativeHeapPropertyName, arity: 0),
           !symbols.lookupAll(fqName: nativeHeapPropertyFQName).contains(where: { symbols.symbol($0)?.kind == .property })
        {
            let nativeHeapPropertySymbol = symbols.define(
                kind: .property,
                name: nativeHeapPropertyName,
                fqName: nativeHeapPropertyFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            if let cinteropPkgSymbol {
                symbols.setParentSymbol(cinteropPkgSymbol, for: nativeHeapPropertySymbol)
            }
            symbols.setPropertyType(nativeFreeablePlacementType, for: nativeHeapPropertySymbol)
            symbols.setExternalLinkName("kk_native_heap_get", for: nativeHeapPropertySymbol)
        }
    }

    /// The opaque runtime scope's ordinary final member is source-linked.
    /// Only install the old fallback when no exact declaration/ABI exists.
    func registerMissingCInteropDeferFallback(
        symbols: SymbolTable, types: TypeSystem, interner: StringInterner
    ) {
        let ownerFQName = ["kotlinx", "cinterop", "DeferScope"].map(interner.intern)
        guard let owner = symbols.lookupNominal(fqName: ownerFQName) else { return }
        let receiver = types.make(.classType(ClassType(classSymbol: owner, args: [], nullability: .nonNull)))
        let blockType = types.make(.functionType(FunctionType(
            params: [], returnType: types.unitType, isSuspend: false, nullability: .nonNull
        )))
        let link = "kk_defer_scope_defer"
        guard !symbols.lookupAll(fqName: ownerFQName + [interner.intern("defer")]).contains(where: { id in
            guard let signature = symbols.functionSignature(for: id),
                  symbols.parentSymbol(for: id) == owner,
                  symbols.externalLinkName(for: id) == link,
                  signature.hasStableParameterNames,
                  signature.valueParameterSymbols.count == 1,
                  let parameter = signature.valueParameterSymbols.first,
                  symbols.symbol(parameter)?.name == interner.intern("block")
            else { return false }
            return signature.receiverType == receiver && signature.parameterTypes == [blockType]
                && signature.returnType == types.unitType && signature.typeParameterSymbols.isEmpty
                && signature.contextReceiverTypes.isEmpty && signature.contextParameterTypes.isEmpty
                && !signature.isSuspend && !signature.canThrow
                && !signature.valueParameterHasDefaultValues.contains(true)
                && !signature.valueParameterIsVararg.contains(true)
        }) else { return }
        registerSyntheticNativeMemberFunction(
            named: "defer", ownerSymbol: owner, receiverType: receiver,
            parameters: [(name: "block", type: blockType)], returnType: types.unitType,
            externalLinkName: link, symbols: symbols, interner: interner
        )
    }
}
