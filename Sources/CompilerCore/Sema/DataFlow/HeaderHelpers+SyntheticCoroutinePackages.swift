extension DataFlowSemaPhase {
    func registerCoroutinePackageTree(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let interner = context.interner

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

        // Build the synthetic package tree explicitly so the coroutine stubs
        // stay stable across incremental rebuilds.
        let kotlinCoroutinesPkg = ensureSyntheticCoroutinePackage(
            kotlinPkg + [interner.intern("coroutines")],
            symbols: symbols,
            interner: interner
        )
        let kotlinCoroutinesIntrinsicsPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("intrinsics")],
            symbols: symbols,
            interner: interner
        )
        let cancellationPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("cancellation")],
            symbols: symbols,
            interner: interner
        )
        let kotlinxPkg = ensureSyntheticCoroutinePackage(
            [interner.intern("kotlinx")],
            symbols: symbols,
            interner: interner
        )
        let coroutinesPkg = ensureSyntheticCoroutinePackage(
            kotlinxPkg + [interner.intern("coroutines")],
            symbols: symbols,
            interner: interner
        )
        let kotlinCoroutinesCancellationPkg = ensureSyntheticCoroutinePackage(
            kotlinCoroutinesPkg + [interner.intern("cancellation")],
            symbols: symbols,
            interner: interner
        )

        context.kotlinPkg = kotlinPkg
        context.kotlinCoroutinesPkg = kotlinCoroutinesPkg
        context.kotlinCoroutinesIntrinsicsPkg = kotlinCoroutinesIntrinsicsPkg
        context.cancellationPkg = cancellationPkg
        context.coroutinesPkg = coroutinesPkg
        context.kotlinCoroutinesCancellationPkg = kotlinCoroutinesCancellationPkg
    }

    func registerRestrictsSuspensionResidual(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let bundledIndex = context.bundledIndex
        let kotlinCoroutinesPkg = context.kotlinCoroutinesPkg

        let restrictsSuspensionFQName = kotlinCoroutinesPkg + [interner.intern("RestrictsSuspension")]
        let sourceOwned = symbols.lookup(fqName: restrictsSuspensionFQName).flatMap { symbols.symbol($0)?.declSite } != nil
        if !bundledIndex.containsNominal(fqName: restrictsSuspensionFQName) && !sourceOwned {
            let restrictsSuspensionSymbol = ensureAnnotationClassSymbol(
                named: "RestrictsSuspension",
                in: kotlinCoroutinesPkg,
                symbols: symbols,
                interner: interner
            )
            if let kotlinCoroutinesPkgSymbol = symbols.lookup(fqName: kotlinCoroutinesPkg) {
                symbols.setParentSymbol(kotlinCoroutinesPkgSymbol, for: restrictsSuspensionSymbol)
            }
            attachRestrictsSuspensionAnnotationMetadata(
                to: restrictsSuspensionSymbol,
                symbols: symbols
            )
            registerRestrictsSuspensionConstructor(
                ownerFQName: restrictsSuspensionFQName,
                parentSymbol: restrictsSuspensionSymbol,
                symbols: symbols,
                types: types,
                interner: interner
            )
        }
    }

    // The bootstrap annotation is the only non-external constructor registered here.
    private func registerRestrictsSuspensionConstructor(
        ownerFQName: [InternedString],
        parentSymbol: SymbolID,
        symbols: SymbolTable,
        types: TypeSystem,
        interner: StringInterner
    ) {
        guard let owner = symbols.lookup(fqName: ownerFQName) else { return }
        let ownerType = types.make(.classType(ClassType(
            classSymbol: owner, args: [], nullability: .nonNull
        )))
        let constructorName = interner.intern("<init>")
        let constructorFQName = ownerFQName + [constructorName]
        if symbols.deferWorkUntilImportedMemberMaterializes(at: constructorFQName, work: { [self] in
            registerRestrictsSuspensionConstructor(
                ownerFQName: ownerFQName, parentSymbol: parentSymbol,
                symbols: symbols, types: types, interner: interner
            )
        }) {
            return
        }
        if symbols.lookupAll(fqName: constructorFQName).contains(where: { symbolID in
            guard symbols.symbol(symbolID)?.kind == .constructor,
                  let signature = symbols.functionSignature(for: symbolID)
            else { return false }
            return signature.parameterTypes.isEmpty && signature.returnType == ownerType
        }) {
            return
        }
        let constructorSymbol = symbols.define(
            kind: .constructor,
            name: constructorName,
            fqName: constructorFQName,
            declSite: nil,
            visibility: .public,
            flags: [.synthetic]
        )
        if parentSymbol != .invalid {
            symbols.setParentSymbol(parentSymbol, for: constructorSymbol)
        }
        symbols.setFunctionSignature(
            FunctionSignature(parameterTypes: [], returnType: ownerType),
            for: constructorSymbol
        )
    }

    func registerChannelAndFlowPackages(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let interner = context.interner
        let coroutinesPkg = context.coroutinesPkg

        let channelsPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("channels")],
            symbols: symbols,
            interner: interner
        )
        let flowPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("flow")],
            symbols: symbols,
            interner: interner
        )

        context.channelsPkg = channelsPkg
        context.flowPkg = flowPkg
    }
}
