extension DataFlowSemaPhase {
    func registerCoreCoroutineTypes(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let kotlinPkg = context.kotlinPkg
        let kotlinCoroutinesPkg = context.kotlinCoroutinesPkg

        let kotlinCoroutineContextSymbol = ensureInterfaceSymbol(
            named: "CoroutineContext",
            in: kotlinCoroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let kotlinCoroutineContextType = nominalType(kotlinCoroutineContextSymbol, types: types)
        symbols.setPropertyType(kotlinCoroutineContextType, for: kotlinCoroutineContextSymbol)

        let kotlinResultSymbol = ensureClassSymbol(
            named: "Result",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        let kotlinResultTypeParamSymbol = ensureSyntheticTypeParameterSymbol(
            named: "T", in: kotlinPkg + [interner.intern("Result")],
            symbols: symbols, interner: interner
        )
        symbols.setParentSymbol(kotlinResultSymbol, for: kotlinResultTypeParamSymbol)
        let kotlinResultTType = types.make(.typeParam(TypeParamType(
            symbol: kotlinResultTypeParamSymbol,
            nullability: .nonNull
        )))
        let kotlinResultType = types.make(.classType(ClassType(
            classSymbol: kotlinResultSymbol,
            args: [.invariant(kotlinResultTType)],
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([kotlinResultTypeParamSymbol], for: kotlinResultSymbol)
        types.setNominalTypeParameterVariances([.out], for: kotlinResultSymbol)
        symbols.setPropertyType(kotlinResultType, for: kotlinResultSymbol)

        let continuationSymbol = ensureInterfaceSymbol(
            named: "Continuation",
            in: kotlinCoroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        if let packageSymbol = symbols.lookup(fqName: kotlinCoroutinesPkg) {
            symbols.setParentSymbol(packageSymbol, for: continuationSymbol)
        }
        let continuationInterceptorSymbol = ensureInterfaceSymbol(
            named: "ContinuationInterceptor",
            in: kotlinCoroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let suspendFunctionSymbol = ensureInterfaceSymbol(
            named: "SuspendFunction",
            in: kotlinCoroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let suspendFunctionTypeParamSymbol = ensureSyntheticTypeParameterSymbol(
            named: "R", in: kotlinCoroutinesPkg + [interner.intern("SuspendFunction")],
            symbols: symbols, interner: interner
        )
        symbols.setParentSymbol(suspendFunctionSymbol, for: suspendFunctionTypeParamSymbol)
        let suspendFunctionReturnType = types.make(.typeParam(TypeParamType(
            symbol: suspendFunctionTypeParamSymbol,
            nullability: .nonNull
        )))
        let suspendFunctionType = types.make(.classType(ClassType(
            classSymbol: suspendFunctionSymbol,
            args: [.out(suspendFunctionReturnType)],
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([suspendFunctionTypeParamSymbol], for: suspendFunctionSymbol)
        types.setNominalTypeParameterVariances([.out], for: suspendFunctionSymbol)
        symbols.setPropertyType(suspendFunctionType, for: suspendFunctionSymbol)
        let continuationTypeParamSymbol = ensureSyntheticTypeParameterSymbol(
            named: "T", in: kotlinCoroutinesPkg + [interner.intern("Continuation")],
            symbols: symbols, interner: interner
        )
        symbols.setParentSymbol(continuationSymbol, for: continuationTypeParamSymbol)
        let continuationTType = types.make(.typeParam(TypeParamType(
            symbol: continuationTypeParamSymbol,
            nullability: .nonNull
        )))
        let continuationType = types.make(.classType(ClassType(
            classSymbol: continuationSymbol,
            args: [.invariant(continuationTType)],
            nullability: .nonNull
        )))
        types.setNominalTypeParameterSymbols([continuationTypeParamSymbol], for: continuationSymbol)
        types.setNominalTypeParameterVariances([.in], for: continuationSymbol)
        symbols.setPropertyType(continuationType, for: continuationSymbol)
        let continuationTypeParameterSymbol = continuationTypeParamSymbol
        let continuationInterceptorType = nominalType(continuationInterceptorSymbol, types: types)
        symbols.setPropertyType(continuationInterceptorType, for: continuationInterceptorSymbol)

        let continuationFactoryTypeParamName = interner.intern("T")
        let continuationFactoryTypeParamFQName = kotlinCoroutinesPkg + [
            interner.intern("Continuation"),
            interner.intern("$factory"),
            continuationFactoryTypeParamName,
        ]
        let continuationFactoryTypeParamSymbol: SymbolID = if let existing = symbols.lookup(fqName: continuationFactoryTypeParamFQName) {
            existing
        } else {
            symbols.define(
                kind: .typeParameter,
                name: continuationFactoryTypeParamName,
                fqName: continuationFactoryTypeParamFQName,
                declSite: nil,
                visibility: .private,
                flags: [.synthetic]
            )
        }
        let continuationFactoryTType = types.make(.typeParam(TypeParamType(
            symbol: continuationFactoryTypeParamSymbol,
            nullability: .nonNull
        )))

        context.kotlinCoroutineContextSymbol = kotlinCoroutineContextSymbol
        context.kotlinCoroutineContextType = kotlinCoroutineContextType
        context.kotlinResultSymbol = kotlinResultSymbol
        context.continuationSymbol = continuationSymbol
        context.continuationTypeParameterSymbol = continuationTypeParameterSymbol
        context.continuationTType = continuationTType
        context.continuationType = continuationType
        context.continuationInterceptorSymbol = continuationInterceptorSymbol
        context.continuationInterceptorType = continuationInterceptorType
        context.continuationFactoryTypeParamSymbol = continuationFactoryTypeParamSymbol
        context.continuationFactoryTType = continuationFactoryTType
    }

    func registerCoroutineNominalTypes(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let kotlinPkg = context.kotlinPkg
        let coroutinesPkg = context.coroutinesPkg
        let channelsPkg = context.channelsPkg
        let flowPkg = context.flowPkg
        let kotlinCoroutinesCancellationPkg = context.kotlinCoroutinesCancellationPkg

        let throwableSymbol = ensureClassSymbol(
            named: "Throwable",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        let throwableType = nominalType(throwableSymbol, types: types)
        let exceptionSymbol = ensureClassSymbol(
            named: "Exception",
            in: kotlinPkg,
            symbols: symbols,
            interner: interner
        )
        let exceptionType = nominalType(exceptionSymbol, types: types)
        let coroutineScopeSymbol = ensureInterfaceSymbol(
            named: "CoroutineScope",
            in: coroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let coroutineScopeType = nominalType(coroutineScopeSymbol, types: types)
        let jobSymbol = ensureInterfaceSymbol(
            named: "Job",
            in: coroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let deferredSymbol = ensureInterfaceSymbol(
            named: "Deferred",
            in: coroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        // The stdlib-free bootstrap shell must have the same generic
        // declaration as Deferred<out T> in Kotlin. Do not register a second
        // parameter for a source-backed or lazily imported nominal.
        let deferredFQName = coroutinesPkg + [interner.intern("Deferred")]
        if !context.bundledIndex.containsNominal(fqName: deferredFQName),
           !symbols.isSourceBackedSymbol(deferredSymbol),
           !symbols.hasPendingImportedNominalMetadata(for: deferredSymbol),
           types.nominalTypeParameterSymbols(for: deferredSymbol).isEmpty
        {
            let parameter = ensureSyntheticTypeParameterSymbol(
                named: "T", in: deferredFQName, symbols: symbols, interner: interner
            )
            symbols.setParentSymbol(deferredSymbol, for: parameter)
            types.setNominalTypeParameterSymbols([parameter], for: deferredSymbol)
            types.setNominalTypeParameterVariances([.out], for: deferredSymbol)
        }
        let flowInterfaceSymbol = ensureInterfaceSymbol(
            named: "Flow",
            in: flowPkg,
            symbols: symbols,
            interner: interner
        )
        let flowTypeParamSymbol: SymbolID
        // An imported Flow's member signatures refer to its metadata binder,
        // not the legacy bootstrap T. Keep that declaration's parameter and
        // variance, and use the same binder in the synthetic context types.
        let importedFlowParameters = symbols.symbol(flowInterfaceSymbol)?.flags.contains(.importedLibrary) == true
            ? types.nominalTypeParameterSymbols(for: flowInterfaceSymbol)
            : []
        if importedFlowParameters.count == 1 {
            flowTypeParamSymbol = importedFlowParameters[0]
        } else {
            flowTypeParamSymbol = ensureSyntheticTypeParameterSymbol(
                named: "T", in: flowPkg + [interner.intern("Flow")],
                symbols: symbols, interner: interner
            )
            types.setNominalTypeParameterSymbols([flowTypeParamSymbol], for: flowInterfaceSymbol)
            types.setNominalTypeParameterVariances([.out], for: flowInterfaceSymbol)
        }
        let dispatcherSymbol = ensureClassSymbol(
            named: "CoroutineDispatcher",
            in: coroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        symbols.insertFlags([.openType, .abstractType], for: dispatcherSymbol)
        // KUU-4072: upstream declares `Channel` as
        // `interface Channel<E> : SendChannel<E>, ReceiveChannel<E>`. The
        // synthetic registration provides only the nominal shell (type
        // parameter, Factory companion, `receive` member); the bundled Kotlin
        // declaration in Stdlib/kotlinx/coroutines/channels/Channel.kt
        // supplies the rest. The lookup must be kind-filtered because the
        // bundled `Channel()` factory functions share this FQName.
        let channelFQName = channelsPkg + [interner.intern("Channel")]
        let channelSymbol: SymbolID = if let existing = symbols.lookupAll(fqName: channelFQName).first(where: { id in
            symbols.symbol(id)?.kind == .interface
        }) {
            existing
        } else {
            symbols.define(
                kind: .interface,
                name: interner.intern("Channel"),
                fqName: channelFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        let channelTypeParameterSymbols = types.nominalTypeParameterSymbols(for: channelSymbol)
        // A same-name factory can already own Channel.E. Reuse only
        // the nominal's registered binder, or allocate an owner-scoped one.
        let channelElementTypeParameterSymbol = channelTypeParameterSymbols.first
            ?? defineSyntheticInterfaceTypeParameter(
                named: "E", owner: channelSymbol, ownerFQName: channelFQName,
                symbols: symbols, interner: interner
            )
        if channelTypeParameterSymbols.isEmpty {
            // Only a newly supplied bootstrap binder is a local declaration
            // owned by Channel. Imported T<n> IDs are producer-local tokens,
            // not SymbolTable children; preserve already decoded ownership.
            symbols.setParentSymbol(channelSymbol, for: channelElementTypeParameterSymbol)
            types.setNominalTypeParameterSymbols([channelElementTypeParameterSymbol], for: channelSymbol)
            types.setNominalTypeParameterVariances([.invariant], for: channelSymbol)
        }
        let channelElementType = types.make(.typeParam(TypeParamType(
            symbol: channelElementTypeParameterSymbol,
            nullability: .nonNull
        )))
        if symbols.companionObjectSymbol(for: channelSymbol) == nil {
            let factoryName = interner.intern("Factory")
            let factoryFQName = channelsPkg
                + [interner.intern("Channel"), factoryName]
            if let existing = symbols.lookupAll(fqName: factoryFQName).first(where: { symbolID in
                guard let symbol = symbols.symbol(symbolID) else { return false }
                return symbol.kind == .object || symbol.kind == .class || symbol.kind == .interface
            }) {
                symbols.setParentSymbol(channelSymbol, for: existing)
                symbols.setCompanionObjectSymbol(existing, for: channelSymbol)
            } else {
                let factorySymbol = symbols.define(
                    kind: .object,
                    name: factoryName,
                    fqName: factoryFQName,
                    declSite: nil,
                    visibility: .public,
                    flags: [.synthetic, .static]
                )
                symbols.setParentSymbol(channelSymbol, for: factorySymbol)
                symbols.setCompanionObjectSymbol(factorySymbol, for: channelSymbol)
            }
        }
        // The JVM library declares ChannelIterator as an interface. Do not
        // introduce a competing legacy class when an ordinary nominal exists.
        let channelIteratorFQName = channelsPkg + [interner.intern("ChannelIterator")]
        let channelIteratorSymbol = symbols.lookupAll(fqName: channelIteratorFQName).first { id in
            guard let kind = symbols.symbol(id)?.kind else { return false }
            return (kind == .class || kind == .interface) && symbols.isSourceBackedSymbol(id)
        } ?? ensureClassSymbol(
            named: "ChannelIterator",
            in: channelsPkg,
            symbols: symbols,
            interner: interner
        )
        let cancellationSymbol = ensureClassSymbol(
            named: "CancellationException",
            in: kotlinCoroutinesCancellationPkg,
            symbols: symbols,
            interner: interner
        )
        let cancellationIsSourceBacked = symbols.isSourceBackedSymbol(cancellationSymbol)
        let illegalStateExceptionSymbol: SymbolID?
        if cancellationIsSourceBacked {
            illegalStateExceptionSymbol = nil
        } else {
            illegalStateExceptionSymbol = ensureClassSymbol(
                named: "IllegalStateException",
                in: kotlinPkg,
                symbols: symbols,
                interner: interner
            )
        }
        let rootCancellationSymbol: SymbolID = if cancellationIsSourceBacked {
            cancellationSymbol
        } else if let existing = symbols.lookup(fqName: [interner.intern("CancellationException")]) {
            existing
        } else {
            symbols.define(
                kind: .class,
                name: interner.intern("CancellationException"),
                fqName: [interner.intern("CancellationException")],
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
        }
        let jobType = nominalType(jobSymbol, types: types)
        // Source-backed `Deferred<out T>` (#7485 / KSP-1564) carries one
        // class-level type parameter. Residual `async` registration often runs
        // before that declaration is attached when CompilerCoreTests compile
        // the bundled stdlib from source, so `isSourceBackedSymbol` is still
        // false here. Always emit the generic shape: `await()` member matching
        // requires `ClassType.args` to agree with the parameter list once
        // source processing finishes. A raw `Deferred` (zero args) is what
        // made `async { 7 }.await()` report KSWIFTK-SEMA-0002 in the harness
        // even though the `async` call itself type-checked.
        // KUU-2673: `Deferred<out T>`'s bundled declaration always carries
        // exactly one type parameter, so an unmaterialized imported shell uses
        // the same one-argument shape instead of decoding the record just for
        // the count (the count == 0 fallback below already emits one arg).
        let deferredTypeParameterCount = symbols.hasPendingImportedNominalMetadata(for: deferredSymbol)
            ? 1
            : types.nominalTypeParameterSymbols(for: deferredSymbol).count
        let deferredTypeArgs: [TypeArg] = deferredTypeParameterCount > 0
            ? Array(repeating: .out(types.nullableAnyType), count: deferredTypeParameterCount)
            : [.out(types.nullableAnyType)]
        let deferredType = types.make(.classType(ClassType(
            classSymbol: deferredSymbol,
            args: deferredTypeArgs,
            nullability: .nonNull
        )))
        let flowRawType = types.make(.classType(ClassType(
            classSymbol: flowInterfaceSymbol,
            args: [.out(types.make(.typeParam(TypeParamType(symbol: flowTypeParamSymbol, nullability: .nonNull))))],
            nullability: .nonNull
        )))
        let dispatcherType = nominalType(dispatcherSymbol, types: types)
        let coroutineStartSymbol = ensureEnumClassSymbol(
            named: "CoroutineStart",
            in: coroutinesPkg,
            symbols: symbols,
            interner: interner
        )
        let coroutineStartType = nominalType(coroutineStartSymbol, types: types)
        let coroutineStartFQName = coroutinesPkg + [interner.intern("CoroutineStart")]
        // KUU-4375: bundled `kotlinx/coroutines/CoroutineStart.kt` declares the
        // enum in Kotlin source, so its real entries (name/ordinal/values/
        // toString) must not be shadowed by these collapsed `.field` markers.
        // Only the fully residual path — no bundled declaration and no imported
        // metadata about to materialize — still needs them.
        let coroutineStartDeclaresOwnEntries = context.bundledIndex.containsNominal(fqName: coroutineStartFQName)
            || symbols.isSourceBackedSymbol(coroutineStartSymbol)
            || symbols.hasPendingImportedNominalMetadata(for: coroutineStartSymbol)
        if !coroutineStartDeclaresOwnEntries {
            for entryName in ["DEFAULT", "LAZY", "ATOMIC", "UNDISPATCHED"] {
                let entryInterned = interner.intern(entryName)
                let entryFQName = coroutineStartFQName + [entryInterned]
                if symbols.lookup(fqName: entryFQName) == nil {
                    let entrySymbol = symbols.define(
                        kind: .field,
                        name: entryInterned,
                        fqName: entryFQName,
                        declSite: nil,
                        visibility: .public,
                        flags: [.synthetic]
                    )
                    symbols.setParentSymbol(coroutineStartSymbol, for: entrySymbol)
                    symbols.setPropertyType(coroutineStartType, for: entrySymbol)
                }
            }
        }
        let channelType = types.make(.classType(ClassType(
            classSymbol: channelSymbol,
            args: [.invariant(channelElementType)],
            nullability: .nonNull
        )))
        symbols.setPropertyType(channelType, for: channelSymbol)
        let channelIteratorType = symbols.propertyType(for: channelIteratorSymbol)
            ?? nominalType(channelIteratorSymbol, types: types)
        let cancellationType = nominalType(cancellationSymbol, types: types)

        context.throwableSymbol = throwableSymbol
        context.throwableType = throwableType
        context.exceptionSymbol = exceptionSymbol
        context.exceptionType = exceptionType
        context.coroutineScopeSymbol = coroutineScopeSymbol
        context.coroutineScopeType = coroutineScopeType
        context.jobSymbol = jobSymbol
        context.jobType = jobType
        context.deferredSymbol = deferredSymbol
        context.deferredType = deferredType
        context.flowInterfaceSymbol = flowInterfaceSymbol
        context.flowTypeParamSymbol = flowTypeParamSymbol
        context.flowRawType = flowRawType
        context.dispatcherSymbol = dispatcherSymbol
        context.dispatcherType = dispatcherType
        context.channelSymbol = channelSymbol
        context.channelType = channelType
        context.channelIteratorSymbol = channelIteratorSymbol
        context.channelIteratorType = channelIteratorType
        context.coroutineStartSymbol = coroutineStartSymbol
        context.coroutineStartType = coroutineStartType
        context.cancellationSymbol = cancellationSymbol
        context.cancellationType = cancellationType
        context.cancellationIsSourceBacked = cancellationIsSourceBacked
        context.illegalStateExceptionSymbol = illegalStateExceptionSymbol
        context.rootCancellationSymbol = rootCancellationSymbol
    }
}
