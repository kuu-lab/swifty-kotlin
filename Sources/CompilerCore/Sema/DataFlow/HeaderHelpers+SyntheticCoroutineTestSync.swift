extension DataFlowSemaPhase {
    func registerCoroutineTestStubs(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let coroutinesPkg = context.coroutinesPkg
        let coroutineScopeSymbol = context.coroutineScopeSymbol!
        let coroutineScopeType = context.coroutineScopeType!

        // `TestScope` values are `RuntimeCoroutineScope` handles
        // minted by `kk_coroutine_scope_new_with_context` (via the bundled
        // `TestScope(context)` factory in Stdlib/kotlinx/coroutines/test/),
        // so declaring `CoroutineScope` as a supertype lets the existing
        // synthetic members (`launch`/`cancel`/`isActive`) and Kotlin-source
        // `CoroutineScope` extensions (`produce`/`actor`/`launchIn`) operate
        // on a real scope handle inside `runTest` bodies — the same reason
        // `ProducerScope`-style Kotlin implementations cannot be used here:
        // `kk_coroutine_scope_launch` fatal-errors on non-scope handles.
        //
        // NOTE: this handle has no Kotlin vtable. Members later added to
        // `CoroutineScope` as *source* interface members (e.g.
        // `coroutineContext` in KSP-1582) must not be resolved on TestScope
        // through interface dispatch — keep routing this type's scope
        // operations through the synthetic `kk_coroutine_scope_*` members.
        let testPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("test")],
            symbols: symbols,
            interner: interner
        )
        let testSchedulerSymbol = ensureClassSymbol(
            named: "TestCoroutineScheduler",
            in: testPkg,
            symbols: symbols,
            interner: interner
        )
        let testSchedulerType = types.make(.classType(ClassType(
            classSymbol: testSchedulerSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(testSchedulerType, for: testSchedulerSymbol)
        // The source constructor returns the same opaque RuntimeTestScheduler
        // handle. TestScope's synthetic property still needs this nominal
        // before headers are collected; bare mode also needs the old ctor.
        let schedulerFQName = testPkg + [interner.intern("TestCoroutineScheduler")]
        if !(context.bundledIndex.containsNominal(fqName: schedulerFQName) &&
            context.bundledIndex.contains(owner: schedulerFQName, name: interner.intern("<init>"), arity: 0)) {
            registerSyntheticCoroutineConstructor(
                ownerSymbol: testSchedulerSymbol,
                ownerType: testSchedulerType,
                externalLinkName: "kk_test_scheduler_new",
                parameters: [],
                symbols: symbols,
                interner: interner
            )
        }

        let testScopeSymbol = ensureClassSymbol(
            named: "TestScope",
            in: testPkg,
            symbols: symbols,
            interner: interner
        )
        let testScopeType = types.make(.classType(ClassType(
            classSymbol: testScopeSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(testScopeType, for: testScopeSymbol)
        symbols.setDirectSupertypes([coroutineScopeSymbol], for: testScopeSymbol)
        types.setNominalDirectSupertypes([coroutineScopeSymbol], for: testScopeSymbol)
        registerSyntheticObjectProperty(
            ownerSymbol: testScopeSymbol,
            ownerType: testScopeType,
            name: "testScheduler",
            propertyType: testSchedulerType,
            externalLinkName: "kk_test_scope_scheduler",
            symbols: symbols,
            interner: interner
        )
        // The actual bundled TestScope extension (including its metadata
        // receiver key) owns currentTime. Bare compilation keeps the bridge.
        if !context.bundledIndex.contains(
            ownerFQName: testPkg + [interner.intern("TestScope")],
            name: interner.intern("currentTime"),
            arity: 0
        ) {
            registerSyntheticObjectProperty(
                ownerSymbol: testScopeSymbol,
                ownerType: testScopeType,
                name: "currentTime",
                propertyType: types.longType,
                externalLinkName: "kk_test_scope_current_time",
                symbols: symbols,
                interner: interner
            )
        }
        registerSyntheticObjectProperty(
            ownerSymbol: testScopeSymbol,
            ownerType: testScopeType,
            name: "backgroundScope",
            propertyType: coroutineScopeType,
            externalLinkName: "__kk_identity",
            symbols: symbols,
            interner: interner
        )
    }

    func registerCoroutineSyncStubs(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let coroutinesPkg = context.coroutinesPkg

        let syncPkg = ensureSyntheticCoroutinePackage(
            coroutinesPkg + [interner.intern("sync")],
            symbols: symbols,
            interner: interner
        )
        let mutexSymbol = ensureInterfaceSymbol(
            named: "Mutex",
            in: syncPkg,
            symbols: symbols,
            interner: interner
        )
        let mutexType = types.make(.classType(ClassType(
            classSymbol: mutexSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(mutexType, for: mutexSymbol)

        let mutexMembers = coroutineMemberRows(of: mutexSymbol, type: mutexType, symbols: symbols, interner: interner)
        let mutexFQName = syncPkg + [interner.intern("Mutex")]
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("lock"), arity: 0) {
            mutexMembers.fn("lock", "kk_mutex_lock", ret: types.unitType, isSuspend: true)
        }
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("lock"), arity: 1) {
            mutexMembers.fn("lock", "__kk_mutex_lock_owner", [(name: "owner", type: types.nullableAnyType)], ret: types.unitType, isSuspend: true)
        }
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("unlock"), arity: 0) {
            mutexMembers.fn("unlock", "kk_mutex_unlock", ret: types.unitType)
        }
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("unlock"), arity: 1) {
            mutexMembers.fn("unlock", "__kk_mutex_unlock_owner", [(name: "owner", type: types.nullableAnyType)], ret: types.unitType)
        }

        let semaphoreSymbol = ensureInterfaceSymbol(
            named: "Semaphore",
            in: syncPkg,
            symbols: symbols,
            interner: interner
        )
        let semaphoreType = types.make(.classType(ClassType(
            classSymbol: semaphoreSymbol,
            args: [],
            nullability: .nonNull
        )))
        symbols.setPropertyType(semaphoreType, for: semaphoreSymbol)

        let semaphoreMembers = coroutineMemberRows(of: semaphoreSymbol, type: semaphoreType, symbols: symbols, interner: interner)
        let semaphoreFQName = syncPkg + [interner.intern("Semaphore")]
        if !context.bundledIndex.contains(ownerFQName: semaphoreFQName, name: interner.intern("acquire"), arity: 0) {
            semaphoreMembers.fn("acquire", "kk_semaphore_acquire", ret: types.unitType, isSuspend: true)
        }
        if !context.bundledIndex.contains(ownerFQName: semaphoreFQName, name: interner.intern("release"), arity: 0) {
            semaphoreMembers.fn("release", "kk_semaphore_release", ret: types.unitType)
        }

    }
}
