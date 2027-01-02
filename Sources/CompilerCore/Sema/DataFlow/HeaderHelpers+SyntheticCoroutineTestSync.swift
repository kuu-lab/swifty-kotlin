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
        // The scheduler class belongs to the authored Kotlin declaration or
        // its imported metadata, never to a declaration-free bootstrap.
        let schedulerFQName = testPkg + [interner.intern("TestCoroutineScheduler")]
        let testSchedulerType: TypeID? = symbols.lookupAll(fqName: schedulerFQName).first { id in
            symbols.symbol(id)?.kind == .class
                && (context.bundledIndex.containsNominal(fqName: schedulerFQName)
                    || symbols.isImportedStdlibSymbol(id))
        }.map { id in
            let type = nominalType(id, types: types)
            symbols.setPropertyType(type, for: id)
            return type
        }
        let testScopeFQName = testPkg + [interner.intern("TestScope")]
        let existingTestScope = symbols.lookupAll(fqName: testScopeFQName).first {
            guard let nominal = symbols.symbol($0) else { return false }
            if nominal.kind == .class { return true }
            return nominal.kind == .interface
                && (context.bundledIndex.containsNominal(fqName: testScopeFQName)
                    || symbols.isImportedStdlibSymbol($0))
        }
        let testScopeSymbol = existingTestScope ?? ensureClassSymbol(
            named: "TestScope",
            in: testPkg,
            symbols: symbols,
            interner: interner
        )
        let testScopeType = nominalType(testScopeSymbol, types: types)
        symbols.setPropertyType(testScopeType, for: testScopeSymbol)
        let installBootstrapScopeHierarchy = {
            // Preserve each store's authored/imported parents (including
            // partial metadata), adding only the required legacy scope edge.
            // Do not infer other parents or rewrite declared type arguments.
            if symbols.isSourceBackedSymbol(testScopeSymbol) {
                let declaredParents = symbols.directSupertypes(for: testScopeSymbol)
                if !declaredParents.contains(coroutineScopeSymbol) {
                    symbols.setDirectSupertypes(declaredParents + [coroutineScopeSymbol], for: testScopeSymbol)
                }
                let nominalParents = types.directNominalSupertypes(for: testScopeSymbol)
                if !nominalParents.contains(coroutineScopeSymbol) {
                    types.setNominalDirectSupertypes(nominalParents + [coroutineScopeSymbol], for: testScopeSymbol)
                }
                return
            }
            symbols.setDirectSupertypes([coroutineScopeSymbol], for: testScopeSymbol)
            types.setNominalDirectSupertypes([coroutineScopeSymbol], for: testScopeSymbol)
        }
        if !symbols.deferUntilAfterImportedShellMaterializes(testScopeSymbol, work: installBootstrapScopeHierarchy) {
            installBootstrapScopeHierarchy()
        }
        for (name, type, link) in [
            ("testScheduler", testSchedulerType, "kk_test_scope_scheduler"),
            ("backgroundScope", Optional(coroutineScopeType), "kk_test_scope_background_scope"),
        ] {
            guard let type, !context.bundledIndex.containsSourceLinkedMemberProperty(
                owner: testScopeFQName, name: interner.intern(name), link: link
            ) else { continue }
            registerSyntheticObjectProperty(
                ownerSymbol: testScopeSymbol,
                ownerType: testScopeType,
                name: name,
                propertyType: type,
                externalLinkName: link,
                symbols: symbols,
                interner: interner
            )
        }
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
        let mutexType = nominalType(mutexSymbol, types: types)
        symbols.setPropertyType(mutexType, for: mutexSymbol)

        let mutexMembers = coroutineMemberRows(of: mutexSymbol, type: mutexType, symbols: symbols, interner: interner)
        let mutexFQName = syncPkg + [interner.intern("Mutex")]
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("lock"), arity: 0),
           !context.bundledIndex.containsImportedDefaultedMember(ownerFQName: mutexFQName, name: interner.intern("lock"), arity: 0)
        {
            mutexMembers.fn("lock", "kk_mutex_lock", ret: types.unitType, isSuspend: true)
        }
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("lock"), arity: 1) {
            mutexMembers.fn("lock", "__kk_mutex_lock_owner", [(name: "owner", type: types.nullableAnyType)], ret: types.unitType, isSuspend: true)
        }
        if !context.bundledIndex.contains(ownerFQName: mutexFQName, name: interner.intern("unlock"), arity: 0),
           !context.bundledIndex.containsImportedDefaultedMember(ownerFQName: mutexFQName, name: interner.intern("unlock"), arity: 0)
        {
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
        let semaphoreType = nominalType(semaphoreSymbol, types: types)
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
