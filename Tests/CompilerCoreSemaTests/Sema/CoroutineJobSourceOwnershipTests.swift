@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutineJobSourceOwnershipTests {
    @Test
    func syntheticJobMembersKeepExactBundledArityGates() throws {
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        let blockedRows: [(hasSourceNominal: Bool, rows: [(String, Int)])] = [
            (false, []),
            (false, [("start", 0), ("cancel", 0), ("join", 0), ("complete", 0)]),
            (false, [("cancel", 1), ("complete", 1), ("awaitCompletion", 0), ("completeExceptionally", 1)]),
            (false, [("start", 0), ("cancel", 0), ("cancel", 1), ("join", 0),
             ("awaitCompletion", 0), ("complete", 1), ("completeExceptionally", 1)]),
            (true, []),
            (true, [("complete", 0)]),
        ]
        for (hasSourceNominal, blocked) in blockedRows {
            let phase = DataFlowSemaPhase()
            let symbols = SymbolTable()
            let types = TypeSystem()
            let interner = StringInterner()
            types.symbolTable = symbols
            let ownerPath = ["kotlinx", "coroutines", "Job"].map(interner.intern)
            let keys = Set(blocked.map { name, arity in
                BundledMemberKey(ownerFQName: ownerPath, name: interner.intern(name), arity: arity)
            })
            let bundledIndex = BundledDeclarationIndex(keys: keys, nominalFQNames: hasSourceNominal ? [ownerPath] : [])
            BundledSyntheticStubRegistration.bundledIndex = bundledIndex
            BundledSyntheticStubRegistration.types = types
            BundledSyntheticStubRegistration.skippedCount = 0
            var context = SyntheticCoroutineRegistryContext(
                symbols: symbols, types: types, interner: interner,
                bundledIndex: bundledIndex, projectsCoroutineContextIsActive: false
            )
            phase.registerCoroutinePackageTree(context: &context)
            phase.registerChannelAndFlowPackages(context: &context)
            phase.registerCoreCoroutineTypes(context: &context)
            phase.registerCoroutineNominalTypes(context: &context)
            phase.registerCoroutineContextHierarchy(context: &context)
            let job = try #require(context.jobSymbol)
            let jobType = try #require(context.jobType)
            let rows: [(name: String, gateArity: Int, params: [TypeID], result: TypeID)] = [
                ("start", 0, [], types.booleanType),
                ("cancel", 0, [], types.unitType),
                ("cancel", 1, [types.nullableAnyType], types.unitType),
                ("join", 0, [], types.unitType),
                ("awaitCompletion", 0, [], types.unitType),
                ("complete", 1, [types.anyType], types.booleanType),
                ("completeExceptionally", 1, [types.nullableAnyType], types.booleanType),
            ]
            var previousIDs: [SymbolID] = []
            for _ in 0 ..< 2 {
                phase.registerCoroutineJobChannelStubs(context: &context)
                var ids: [SymbolID] = []
                for name in ["start", "cancel", "join", "awaitCompletion", "complete", "completeExceptionally"] {
                    let nameID = interner.intern(name)
                    let expected = rows.filter {
                        $0.name == name && !(hasSourceNominal && (name == "complete" || name == "completeExceptionally")) && !keys.contains(BundledMemberKey(
                            ownerFQName: ownerPath, name: nameID, arity: $0.gateArity
                        ))
                    }
                    let candidates = symbols.lookupAll(fqName: ownerPath + [nameID])
                    try #require(candidates.count == expected.count)
                    for (member, row) in zip(candidates, expected) {
                        let signature = try #require(symbols.functionSignature(for: member))
                        #expect(symbols.parentSymbol(for: member) == job)
                        #expect(signature.receiverType == jobType)
                        #expect(signature.parameterTypes == row.params)
                        #expect(signature.returnType == row.result)
                        #expect(signature.valueParameterHasDefaultValues == Array(repeating: false, count: row.params.count))
                        #expect(signature.valueParameterIsVararg == Array(repeating: false, count: row.params.count))
                        ids.append(member)
                    }
                }
                #expect(ids.map(\.rawValue) == ids.map(\.rawValue).sorted())
                if !previousIDs.isEmpty {
                    #expect(ids == previousIDs)
                }
                previousIDs = ids
            }
        }
    }

    @Test
    func explicitJobImportResolvesFactoryAlongsideInterface() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.Job
        import kotlinx.coroutines.NonCancellable
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        fun f() = Job()
        fun child(parent: Job?) = Job(parent)
        @OptIn(ExperimentalCoroutinesApi::class)
        fun read(job: Job): Job? = job.parent
        @OptIn(ExperimentalCoroutinesApi::class)
        fun readSafe(job: Job?): Job? = job?.parent
        @OptIn(ExperimentalCoroutinesApi::class)
        fun reference(): (Job) -> Job? = Job::parent
        @OptIn(ExperimentalCoroutinesApi::class)
        fun singleton(): Job? = NonCancellable.parent
        @OptIn(ExperimentalCoroutinesApi::class)
        class DelegatingJob : Job by Job()
        @OptIn(ExperimentalCoroutinesApi::class)
        fun delegated(job: DelegatingJob): Job? = job.parent
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let name = ctx.interner.intern("parent")
        let owners = ["Job", "JobSupport", "NonCancellable"]
        for ownerName in owners {
            let ownerPath = root + [ctx.interner.intern(ownerName)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: ownerPath))
            let properties = sema.symbols.lookupAll(fqName: ownerPath + [name]).filter {
                sema.symbols.symbol($0)?.kind == .property
            }
            let property = try #require(properties.first)
            #expect(properties.count == 1)
            #expect(sema.symbols.parentSymbol(for: property) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(property))
            #expect(sema.symbols.extensionPropertyReceiverType(for: property) == nil)
        }
        #expect(sema.symbols.lookupAll(fqName: root + [name]).isEmpty)
    }

    @Test
    func jobFactoriesAndLaunchMatchPublicCoroutineShape() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*

        fun factory(): CompletableJob = Job()
        fun child(parent: Job?): CompletableJob = Job(parent = parent)
        fun supervisor(parent: Job?): CompletableJob = SupervisorJob(parent)
        fun launchValue(scope: CoroutineScope, context: CoroutineContext,
                        block: suspend CoroutineScope.() -> Unit): Job =
            scope.launch(context = context, start = CoroutineStart.LAZY, block = block)
        suspend fun probe(scope: CoroutineScope, context: CoroutineContext, job: Job) {
            scope.launch(context) {
                val receiver: CoroutineScope = this
                val ownContext: CoroutineContext = this.coroutineContext
                launch(ownContext) { this.coroutineContext.job.ensureActive() }
            }.join()
            scope.launch(start = CoroutineStart.UNDISPATCHED) { }.join()
            scope.launch { }.join()
            val children: kotlin.sequences.Sequence<Job> = job.children
            val handle: DisposableHandle = job.invokeOnCompletion { cause -> println(cause) }
            job.cancelChildren()
            job.getCancellationException()
            job.join()
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let launches = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("launch")])
        #expect(launches.count == 1)
        let launch = try #require(launches.first)
        #expect(sema.symbols.isSourceBackedSymbol(launch))
        let signature = try #require(sema.symbols.functionSignature(for: launch))
        #expect(signature.valueParameterHasDefaultValues == [true, true, false])
        #expect(signature.parameterTypes.count == 3)
        guard case let .classType(contextType) = sema.types.kind(of: signature.parameterTypes[0]) else {
            Issue.record("Expected a CoroutineContext parameter")
            return
        }
        let contextName = sema.symbols.symbol(contextType.classSymbol)?.fqName.map(ctx.interner.resolve)
        #expect(contextName == ["kotlin", "coroutines", "CoroutineContext"])
        guard case let .functionType(block) = sema.types.kind(of: signature.parameterTypes[2]) else {
            Issue.record("Expected a suspend receiver block")
            return
        }
        #expect(block.receiver == signature.receiverType)
        #expect(block.isSuspend)
        #expect(block.returnType == sema.types.unitType)
        let jobs = sema.symbols.lookupAll(fqName: root + [ctx.interner.intern("Job")]).filter {
            let kind = sema.symbols.symbol($0)?.kind
            return kind == .interface || kind == .class
        }
        #expect(jobs.count == 1)
        let job = try #require(jobs.first)
        let jobKind = sema.symbols.symbol(job)?.kind
        #expect(jobKind == .interface)
    }

}

@Suite
struct CoroutineFactoryNominalAuthorityTests {
    enum RegistrationOrder: String, CaseIterable {
        case factoryOnly, factoryThenInterface, interfaceThenFactory
    }

    @Test(arguments: RegistrationOrder.allCases, [false, true])
    func coroutineFactoriesNeverBecomeInterfaceOwners(order: RegistrationOrder, imported: Bool) throws {
        let phase = DataFlowSemaPhase()
        let symbols = SymbolTable()
        let types = TypeSystem()
        let interner = StringInterner()
        types.symbolTable = symbols
        let previousIndex = BundledSyntheticStubRegistration.bundledIndex
        let previousTypes = BundledSyntheticStubRegistration.types
        let previousSkippedCount = BundledSyntheticStubRegistration.skippedCount
        defer {
            BundledSyntheticStubRegistration.bundledIndex = previousIndex
            BundledSyntheticStubRegistration.types = previousTypes
            BundledSyntheticStubRegistration.skippedCount = previousSkippedCount
        }
        BundledSyntheticStubRegistration.bundledIndex = .empty
        BundledSyntheticStubRegistration.types = types
        BundledSyntheticStubRegistration.skippedCount = 0
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        phase.registerCoroutinePackageTree(context: &context)
        phase.registerChannelAndFlowPackages(context: &context)
        phase.registerCoreCoroutineTypes(context: &context)

        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.synthetic, .importedLibrary] : []
        var cases: [(path: [InternedString], factory: SymbolID, nominal: SymbolID?, signature: FunctionSignature)] = []
        for (name, input) in [("Job", types.stringType), ("CoroutineScope", types.intType)] {
            let path = context.coroutinesPkg + [interner.intern(name)]
            func defineInterface() -> SymbolID {
                // The imported/declared interface's identity must survive a
                // same-name function registered either before or after it.
                symbols.define(kind: .interface, name: path.last!, fqName: path,
                               declSite: imported ? nil : range, visibility: .public, flags: flags)
            }
            var nominal: SymbolID? = order == .interfaceThenFactory ? defineInterface() : nil
            let factory = symbols.define(kind: .function, name: path.last!, fqName: path,
                                         declSite: imported ? nil : range, visibility: .public, flags: flags)
            let signature = FunctionSignature(parameterTypes: [input], returnType: types.intType)
            symbols.setFunctionSignature(signature, for: factory)
            if order == .factoryThenInterface { nominal = defineInterface() }
            cases.append((path, factory, nominal, signature))
        }

        for _ in 0..<2 {
            phase.registerCoroutineNominalTypes(context: &context)
            phase.registerCoroutineContextHierarchy(context: &context)
            phase.registerCoroutineJobChannelStubs(context: &context)
            for row in cases {
                let owner = try #require(symbols.lookupNominal(fqName: row.path))
                #expect(owner != row.factory)
                #expect(symbols.symbol(owner)?.kind == .interface)
                if let expected = row.nominal { #expect(owner == expected) }
                #expect(symbols.lookupAll(fqName: row.path).filter { symbols.symbol($0)?.kind == .interface } == [owner])
                #expect(symbols.functionSignature(for: row.factory) == row.signature)
                #expect(symbols.propertyType(for: row.factory) == nil)
                let active = try #require(symbols.lookup(fqName: row.path + [interner.intern("isActive")]))
                #expect(symbols.parentSymbol(for: active) == owner)
                #expect(symbols.propertyType(for: active) == types.booleanType)
                #expect(symbols.children(of: row.factory).isEmpty)
            }
        }
    }

    @Test
    func ordinarySameNameFactoriesAndInterfacesKeepTheirOwnCalls() throws {
        let ctx = try kirContext(from: [
            """
            package kotlinx.coroutines
            public fun Job(value: String): Int = value.length
            public fun CoroutineScope(value: Int): Int = value
            """,
            """
            import kotlinx.coroutines.*
            fun factoryJob(): Int = Job("abc")
            fun factoryScope(): Int = CoroutineScope(17)
            fun active(job: Job): Boolean = job.isActive
            fun scopeActive(scope: CoroutineScope): Boolean = scope.isActive
            """
        ])
        let sema = try #require(ctx.sema)
        for (name, input) in [("Job", sema.types.stringType), ("CoroutineScope", sema.types.intType)] {
            let path = ["kotlinx", "coroutines", name].map(ctx.interner.intern)
            let nominal = try #require(sema.symbols.lookupNominal(fqName: path))
            #expect(sema.symbols.symbol(nominal)?.kind == .interface)
            let factory = try #require(sema.symbols.lookupAll(fqName: path).first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes == [input]
            })
            #expect(factory != nominal)
            #expect(sema.symbols.functionSignature(for: factory)?.returnType == sema.types.intType)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
            let active = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("isActive")]))
            #expect(sema.symbols.parentSymbol(for: active) == nominal)
        }
    }
}
