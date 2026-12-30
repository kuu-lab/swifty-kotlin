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
