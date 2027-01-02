extension DataFlowSemaPhase {
    func registerCoroutineJobChannelStubs(context: inout SyntheticCoroutineRegistryContext) {
        let symbols = context.symbols
        let types = context.types
        let interner = context.interner
        let bundledIndex = context.bundledIndex
        let channelsPkg = context.channelsPkg
        let channelSymbol = context.channelSymbol!
        let channelType = context.channelType!
        let coroutinesPkg = context.coroutinesPkg
        let jobSymbol = context.jobSymbol!
        let jobType = context.jobType!
        let coroutineContextType = context.coroutineContextType!
        let coroutineScopeSymbol = context.coroutineScopeSymbol!
        let coroutineScopeType = context.coroutineScopeType!
        let deferredSymbol = context.deferredSymbol!

        // ReceiveChannel.kt owns the compatibility alias when source or
        // imported metadata is available. Keep the old alias only for the
        // declaration-free bootstrap.
        let receiveChannelName = interner.intern("ReceiveChannel")
        let receiveChannelFQName = channelsPkg + [receiveChannelName]
        if symbols.lookup(fqName: receiveChannelFQName) == nil {
            let receiveChannelAliasSymbol = symbols.define(
                kind: .typeAlias,
                name: receiveChannelName,
                fqName: receiveChannelFQName,
                declSite: nil,
                visibility: .public,
                flags: [.synthetic]
            )
            let receiveChannelTypeParamName = interner.intern("T")
            let receiveChannelTypeParamSymbol = symbols.define(
                kind: .typeParameter,
                name: receiveChannelTypeParamName,
                fqName: receiveChannelFQName + [receiveChannelTypeParamName],
                declSite: nil,
                visibility: .private,
                flags: []
            )
            symbols.setTypeAliasTypeParameters([receiveChannelTypeParamSymbol], for: receiveChannelAliasSymbol)
            let receiveChannelTypeParamType = types.make(.typeParam(TypeParamType(
                symbol: receiveChannelTypeParamSymbol,
                nullability: .nonNull
            )))
            let receiveChannelUnderlyingType = types.make(.classType(ClassType(
                classSymbol: channelSymbol,
                args: [.invariant(receiveChannelTypeParamType)],
                nullability: .nonNull
            )))
            symbols.setTypeAliasUnderlyingType(receiveChannelUnderlyingType, for: receiveChannelAliasSymbol)
        }

        let jobMembers = coroutineMemberRows(of: jobSymbol, type: jobType, symbols: symbols, interner: interner)
        func jobMember(
            _ name: String, _ link: String, arity: Int,
            parameters: @autoclosure () -> [(name: String, type: TypeID)],
            ret: @autoclosure () -> TypeID
        ) {
            let jobFQName = coroutinesPkg + [interner.intern("Job")]
            let memberName = interner.intern(name)
            if !bundledIndex.contains(ownerFQName: jobFQName, name: memberName, arity: arity),
               !bundledIndex.containsImportedDefaultedMember(ownerFQName: jobFQName, name: memberName, arity: arity) {
                jobMembers.fn(name, link, parameters(), ret: ret())
            }
        }
        jobMember("start", "kk_job_start", arity: 0, parameters: [], ret: types.booleanType)
        jobMember("cancel", "kk_job_cancel", arity: 0, parameters: [], ret: types.unitType)
        jobMember("cancel", "kk_job_cancel_with_cause", arity: 1, parameters: [(name: "cause", type: types.nullableAnyType)], ret: types.unitType)
        jobMember("join", "kk_job_join", arity: 0, parameters: [], ret: types.unitType)
        let jobFQName = coroutinesPkg + [interner.intern("Job")]
        // The bundled Job interface exposes no completion methods: CompletableJob
        // and CompletableDeferred own their respective completion signatures.
        // Keep the old undeclared bootstrap only without a nominal declaration.
        if !bundledIndex.containsNominal(fqName: jobFQName),
           !symbols.isSourceBackedSymbol(jobSymbol),
           !symbols.hasPendingImportedNominalMetadata(for: jobSymbol)
        {
            jobMember("awaitCompletion", "kk_job_await_completion", arity: 0, parameters: [], ret: types.unitType)
            jobMember("complete", "kk_job_complete", arity: 1, parameters: [(name: "value", type: types.anyType)], ret: types.booleanType)
            jobMember("completeExceptionally", "kk_job_complete_exceptionally", arity: 1, parameters: [(name: "exception", type: types.nullableAnyType)], ret: types.booleanType)
        }

        // Job.kt supplies these runtime-linked property declarations when
        // bundled; synthesize only the stdlib-free surface.
        for (name, link) in [
            ("isActive", "kk_job_is_active"),
            ("isCompleted", "kk_job_is_completed"),
            ("isCancelled", "kk_job_is_cancelled"),
        ] where !bundledIndex.contains(ownerFQName: jobFQName, name: interner.intern(name), arity: 0) {
            registerSyntheticObjectProperty(
                ownerSymbol: jobSymbol,
                ownerType: jobType,
                name: name,
                propertyType: types.booleanType,
                externalLinkName: link,
                symbols: symbols,
                interner: interner
            )
        }

        let completableJobFQName = coroutinesPkg + [interner.intern("CompletableJob")]
        // A same-named callable is not evidence of the optional nominal
        // contract. Keep the bare Job result unless an interface is declared.
        let declaredCompletableJob = symbols.lookupAll(fqName: completableJobFQName).first {
            symbols.symbol($0)?.kind == .interface
        }
        let completableJobSymbol = declaredCompletableJob ?? (bundledIndex.containsNominal(fqName: completableJobFQName)
            ? ensureInterfaceSymbol(named: "CompletableJob", in: coroutinesPkg, symbols: symbols, interner: interner)
            : nil)
        let completableJobType = completableJobSymbol.map { symbol in
            types.make(.classType(ClassType(classSymbol: symbol, args: [], nullability: .nonNull)))
        } ?? jobType
        if !bundledIndex.contains(ownerFQName: coroutinesPkg, name: interner.intern("Job"), arity: 1) {
            registerSyntheticCoroutineTopLevelFunction(
                named: "Job",
                packageFQName: coroutinesPkg,
                parameters: [],
                returnType: completableJobType,
                externalLinkName: "kk_job_new",
                symbols: symbols,
                interner: interner
            )
        }
        if !bundledIndex.contains(ownerFQName: coroutinesPkg, name: interner.intern("SupervisorJob"), arity: 1) {
            registerSyntheticCoroutineTopLevelFunction(
                named: "SupervisorJob",
                packageFQName: coroutinesPkg,
                parameters: [],
                returnType: completableJobType,
                externalLinkName: "kk_supervisor_job_new",
                symbols: symbols,
                interner: interner
            )
        }

        symbols.setPropertyType(coroutineScopeType, for: coroutineScopeSymbol)
        if !bundledIndex.contains(ownerFQName: coroutinesPkg, name: interner.intern("CoroutineScope"), arity: 1) {
            registerSyntheticCoroutineTopLevelFunction(
                named: "CoroutineScope",
                packageFQName: coroutinesPkg,
                parameters: [(name: "context", type: coroutineContextType)],
                returnType: coroutineScopeType,
                externalLinkName: "kk_coroutine_scope_new_with_context",
                symbols: symbols,
                interner: interner
            )
        }
        let coroutineScopeMembers = coroutineMemberRows(of: coroutineScopeSymbol, type: coroutineScopeType, symbols: symbols, interner: interner)
        if !bundledIndex.contains(ownerFQName: coroutinesPkg + [interner.intern("CoroutineScope")], name: interner.intern("launch"), arity: 3) {
            coroutineScopeMembers.fn(
                "launch",
                "kk_coroutine_scope_launch",
                [(name: "block", type: types.make(.functionType(FunctionType(receiver: coroutineScopeType, params: [], returnType: types.unitType, isSuspend: true, nullability: .nonNull))))],
                ret: jobType
            )
        }
        if !bundledIndex.contains(ownerFQName: coroutinesPkg + [interner.intern("CoroutineScope")], name: interner.intern("cancel"), arity: 1) {
            coroutineScopeMembers.fn("cancel", "kk_coroutine_scope_cancel", ret: types.unitType)
        }
        if !bundledIndex.contains(ownerFQName: coroutinesPkg + [interner.intern("CoroutineScope")], name: interner.intern("isActive"), arity: 0) {
            registerSyntheticObjectProperty(
                ownerSymbol: coroutineScopeSymbol,
                ownerType: coroutineScopeType,
                name: "isActive",
                propertyType: types.booleanType,
                externalLinkName: "kk_coroutine_scope_is_active",
                symbols: symbols,
                interner: interner
            )
        }
        let deferredParameters = types.nominalTypeParameterSymbols(for: deferredSymbol)
        if !bundledIndex.contains(ownerFQName: coroutinesPkg + [interner.intern("Deferred")], name: interner.intern("await"), arity: 0),
           !symbols.isSourceBackedSymbol(deferredSymbol),
           !symbols.hasPendingImportedNominalMetadata(for: deferredSymbol),
           deferredParameters.count == 1
        {
            let element = types.make(.typeParam(TypeParamType(symbol: deferredParameters[0], nullability: .nonNull)))
            let receiver = types.make(.classType(ClassType(
                classSymbol: deferredSymbol, args: [.invariant(element)], nullability: .nonNull
            )))
            let deferredMembers = coroutineMemberRows(of: deferredSymbol, type: receiver, symbols: symbols, interner: interner)
            deferredMembers.fn(
                "await", "kk_kxmini_async_await", ret: element,
                typeParameterSymbols: deferredParameters, classTypeParameterCount: 1, isSuspend: true
            )
        }
        let channelFQName = channelsPkg + [interner.intern("Channel")]
        let declaresReceive = bundledIndex.containsNominal(fqName: channelFQName)
            && bundledIndex.contains(owner: channelFQName, name: interner.intern("receive"), arity: 0)
        var inheritsImportedReceive = false
        if !declaresReceive, let jvmImports = context.jvmImports {
            let owner = channelFQName.map(interner.resolve).joined(separator: "/")
            inheritsImportedReceive = jvmImports.projectedDirectInterfaceSuspendMemberOwners(
                owner: owner, name: "receive", arity: 0
            ).contains { parent in
                let fqName = parent.split(separator: "/").map { interner.intern(String($0)) }
                return bundledIndex.containsNominal(fqName: fqName)
                    && bundledIndex.contains(owner: fqName, name: interner.intern("receive"), arity: 0)
            }
        }
        if !declaresReceive && !inheritsImportedReceive {
            let channelMembers = coroutineMemberRows(of: channelSymbol, type: channelType, symbols: symbols, interner: interner)
            let channelElementType = types.nominalTypeParameterSymbols(for: channelSymbol).first.map {
                types.make(.typeParam(TypeParamType(symbol: $0, nullability: .nonNull)))
            } ?? types.anyType
            channelMembers.fn(
                "receive",
                "kk_channel_receive",
                ret: channelElementType,
                typeParameterSymbols: types.nominalTypeParameterSymbols(for: channelSymbol),
                classTypeParameterCount: types.nominalTypeParameterSymbols(for: channelSymbol).count,
                isSuspend: true
            )
        }
    }
}
