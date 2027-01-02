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
            let allRows: [(name: String, gateArity: Int, params: [TypeID], result: TypeID)] = [
                ("start", 0, [], types.booleanType),
                ("cancel", 0, [], types.unitType),
                ("cancel", 1, [types.nullableAnyType], types.unitType),
                ("join", 0, [], types.unitType),
                ("awaitCompletion", 0, [], types.unitType),
                ("complete", 1, [types.anyType], types.booleanType),
                ("completeExceptionally", 1, [types.nullableAnyType], types.booleanType),
            ]
            let rows = allRows.filter { !hasSourceNominal || $0.name != "awaitCompletion" }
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
struct JobAwaitCompletionOwnershipTests {
    @Test
    func legacyBareAwaitCompletionRetainsExistingRuntimeBridge() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.Job
        suspend fun legacyAwait(job: Job) { job.awaitCompletion() }
        """, includeStdlib: false)
        try runToLowering(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let path = ["kotlinx", "coroutines", "Job", "awaitCompletion"].map(ctx.interner.intern)
        let rows = sema.symbols.lookupAll(fqName: path)
        try #require(rows.count == 1)
        let member = try #require(rows.first)
        #expect(sema.symbols.isSyntheticStubSymbol(member))
        #expect(sema.symbols.externalLinkName(for: member) == "kk_job_await_completion")
        let kir = try #require(ctx.kir)
        let calls = kir.arena.declarations.flatMap { declaration -> [KIRInstruction] in
            guard case let .function(function) = declaration else { return [] }
            return function.body
        }.filter {
            guard case let .call(_, callee, _, _, _, _, _, _) = $0 else { return false }
            return ctx.interner.resolve(callee) == "kk_job_await_completion"
        }
        #expect(calls.count == 1)
    }

    @Test
    func authoredAwaitCompletionIsHiddenWithoutMovingExistingSlots() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.*
        suspend fun bad(job: Job) = job.awaitCompletion()
        suspend fun badSafe(job: Job?) = job?.awaitCompletion()
        suspend fun Job.badImplicit() = awaitCompletion()
        suspend fun badSupport(job: JobSupport) = job.awaitCompletion()
        suspend fun good(job: Job) = job.join()
        suspend fun goodSupport(job: JobSupport) = job.join()
        class Local { fun awaitCompletion(): Int = 42 }
        fun ordinary(local: Local): Int = local.awaitCompletion()
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        let input = try #require(ctx.options.inputs.first)
        let userErrors = errors.filter {
            $0.primaryRange.map { ctx.sourceManager.path(of: $0.start.file) } == input
        }
        let errorLines = Set(userErrors.compactMap {
            $0.primaryRange.map { ctx.sourceManager.lineColumn(of: $0.start).line }
        })
        #expect(errorLines == [2, 3, 4, 5], "\(errors)")
        #expect(errors.count == userErrors.count, "\(errors)")
        let sema = try #require(ctx.sema)
        let root = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        var expectedNames: Set<String> = []
        for (ownerName, slots, awaitSlot, joinSlot) in [("Job", 13, 8, 7), ("JobSupport", 19, 9, 8)] {
            let path = root + [ctx.interner.intern(ownerName)]
            let owner = try #require(sema.symbols.lookupNominal(fqName: path))
            let members = sema.symbols.lookupAll(fqName: path + [ctx.interner.intern("awaitCompletion")])
            try #require(members.count == 1)
            let member = try #require(members.first)
            let join = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("join")]))
            #expect(sema.symbols.isSourceBackedSymbol(member))
            #expect(isHiddenByDeprecationOrVersionAnnotation(member, symbols: sema.symbols))
            #expect(!isHiddenByDeprecationOrVersionAnnotation(join, symbols: sema.symbols))
            #expect(sema.symbols.externalLinkName(for: member) == "kk_job_await_completion")
            #expect(sema.symbols.externalLinkName(for: join) == "kk_job_join")
            let signature = try #require(sema.symbols.functionSignature(for: member))
            #expect(signature.isSuspend && signature.parameterTypes.isEmpty && signature.returnType == sema.types.unitType)
            let layout = try #require(sema.symbols.nominalLayout(for: owner))
            // Slots from the previously published Native Job metadata.
            #expect(layout.vtableSize == slots)
            #expect(layout.vtableSlots[member] == awaitSlot)
            #expect(layout.vtableSlots[join] == joinSlot)
            expectedNames.insert("kotlinx.coroutines." + ownerName)
        }
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: input, ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ["join", "awaitCompletion"].contains(ctx.interner.resolve(name))
        }
        let selected = calls.compactMap { sema.bindings.callBinding(for: $0)?.chosenCallee }
        #expect(selected.filter { sema.symbols.externalLinkName(for: $0) == "kk_job_join" }.count == 2)
        #expect(selected.contains { sema.symbols.symbol($0)?.fqName.map(ctx.interner.resolve) == ["Local", "awaitCompletion"] })
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: ctx.options.moduleName,
            interner: ctx.interner, functionLinkNames: [:], includeSynthetic: false,
            includeSyntheticNominalAnchors: true, includePrecomputedStdlibSynthesis: true
        ).filter { record in
            expectedNames.contains(record.fqName)
                || expectedNames.contains { record.fqName == $0 + ".awaitCompletion" }
        }
        let decoded = MetadataDecoder().decode(encoder.serializeCompactIndexed(records))
        for owner in expectedNames {
            let nominal = try #require(decoded.first { $0.fqName == owner })
            let slot = owner.hasSuffix("JobSupport") ? 9 : 8
            #expect(nominal.vtableSlots?.contains(owner + ".awaitCompletion#0#1#") == true)
            #expect(nominal.vtableSlots?.split(separator: "|").contains {
                $0.contains(owner + ".awaitCompletion#0#1#") && $0.hasSuffix("@\(slot)")
            } == true)
            let rows = decoded.filter { $0.fqName == owner + ".awaitCompletion" }
            try #require(rows.count == 1)
            let hidden = try #require(rows.first)
            #expect(hidden.externalLinkName == "kk_job_await_completion")
            #expect(hidden.annotations.contains {
                $0.annotationFQName == "kotlin.Deprecated" && $0.arguments.contains { $0.contains("HIDDEN") }
            })
        }
    }
}

@Suite
struct CoroutineFactoryNominalAuthorityTests {
    enum RegistrationOrder: String, CaseIterable {
        case factoryOnly, factoryThenNominal, nominalThenFactory
    }

    @Test(arguments: [false, true], [false, true])
    func completableJobFactoryAloneDoesNotChangeBareJobResult(imported: Bool, hasNominal: Bool) throws {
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
        phase.registerCoroutineNominalTypes(context: &context)
        phase.registerCoroutineContextHierarchy(context: &context)

        let name = interner.intern("CompletableJob")
        let path = context.coroutinesPkg + [name]
        let location = SourceLocation(file: FileID(rawValue: 0), offset: 0)
        let range = SourceRange(start: location, end: location)
        let flags: SymbolFlags = imported ? [.importedLibrary] : []
        let factory = symbols.define(
            kind: .function, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        )
        let factorySignature = FunctionSignature(parameterTypes: [types.stringType], returnType: types.stringType)
        symbols.setFunctionSignature(factorySignature, for: factory)
        let nominal = hasNominal ? symbols.define(
            kind: .interface, name: name, fqName: path,
            declSite: imported ? nil : range, visibility: .public, flags: flags
        ) : nil
        let bareJobType = try #require(context.jobType)
        let expected = nominal.map { types.make(.classType(ClassType(
            classSymbol: $0, args: [], nullability: .nonNull
        ))) } ?? bareJobType
        var previousFactories: [SymbolID]?
        for _ in 0 ..< 2 {
            phase.registerCoroutineJobChannelStubs(context: &context)
            #expect(symbols.lookupAll(fqName: path) == (nominal.map { [factory, $0] } ?? [factory]))
            #expect(symbols.functionSignature(for: factory) == factorySignature)
            #expect(symbols.children(of: factory).isEmpty)
            var factories: [SymbolID] = []
            for (name, link) in [("Job", "kk_job_new"), ("SupervisorJob", "kk_supervisor_job_new")] {
                let candidates = symbols.lookupAll(fqName: context.coroutinesPkg + [interner.intern(name)]).filter {
                    symbols.symbol($0)?.kind == .function
                        && symbols.functionSignature(for: $0)?.parameterTypes.isEmpty == true
                }
                try #require(candidates.count == 1)
                let candidate = try #require(candidates.first)
                #expect(symbols.functionSignature(for: candidate)?.returnType == expected)
                #expect(symbols.externalLinkName(for: candidate) == link)
                factories.append(candidate)
            }
            if let previousFactories {
                #expect(factories == previousFactories)
            }
            previousFactories = factories
        }
    }

    @Test(arguments: RegistrationOrder.allCases, [false, true])
    func coroutineFactoriesNeverBecomeNominalOwners(order: RegistrationOrder, imported: Bool) throws {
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
        let enumEntries = ["DEFAULT", "LAZY", "ATOMIC", "UNDISPATCHED"]
        let contracts: [(String, TypeID, SymbolKind)] = [
            ("Job", types.stringType, .interface),
            ("CoroutineScope", types.intType, .interface),
            ("CoroutineStart", types.stringType, .enumClass),
        ]
        var cases: [(path: [InternedString], kind: SymbolKind, factory: SymbolID, nominal: SymbolID?, signature: FunctionSignature)] = []
        for (name, input, kind) in contracts {
            let path = context.coroutinesPkg + [interner.intern(name)]
            func defineNominal() -> SymbolID {
                // The imported/declared nominal's identity must survive a
                // same-name function registered either before or after it.
                let owner = symbols.define(kind: kind, name: path.last!, fqName: path,
                                           declSite: imported ? nil : range, visibility: .public, flags: flags)
                if kind == .enumClass {
                    for entryName in enumEntries {
                        let name = interner.intern(entryName)
                        let entry = symbols.define(kind: .field, name: name, fqName: path + [name],
                                                   declSite: imported ? nil : range, visibility: .public, flags: flags)
                        symbols.setParentSymbol(owner, for: entry)
                        symbols.setPropertyType(nominalType(owner, types: types), for: entry)
                    }
                }
                return owner
            }
            var nominal: SymbolID? = order == .nominalThenFactory ? defineNominal() : nil
            let factory = symbols.define(kind: .function, name: path.last!, fqName: path,
                                         declSite: imported ? nil : range, visibility: .public, flags: flags)
            let signature = FunctionSignature(parameterTypes: [input], returnType: types.intType)
            symbols.setFunctionSignature(signature, for: factory)
            if order == .factoryThenNominal { nominal = defineNominal() }
            cases.append((path, kind, factory, nominal, signature))
        }

        for _ in 0..<2 {
            phase.registerCoroutineNominalTypes(context: &context)
            phase.registerCoroutineContextHierarchy(context: &context)
            phase.registerCoroutineJobChannelStubs(context: &context)
            for row in cases {
                let owner = try #require(symbols.lookupNominal(fqName: row.path))
                #expect(owner != row.factory)
                #expect(symbols.symbol(owner)?.kind == row.kind)
                if let expected = row.nominal { #expect(owner == expected) }
                #expect(symbols.lookupAll(fqName: row.path).filter { symbols.symbol($0)?.kind == row.kind } == [owner])
                #expect(symbols.functionSignature(for: row.factory) == row.signature)
                #expect(symbols.propertyType(for: row.factory) == nil)
                if row.kind == .enumClass {
                    #expect(context.coroutineStartSymbol == owner)
                    #expect(context.coroutineStartType == nominalType(owner, types: types))
                    for entryName in enumEntries {
                        let entries = symbols.lookupAll(fqName: row.path + [interner.intern(entryName)])
                        let entry = try #require(entries.first)
                        #expect(entries.count == 1)
                        #expect(symbols.symbol(entry)?.kind == .field)
                        #expect(symbols.parentSymbol(for: entry) == owner)
                        #expect(symbols.propertyType(for: entry) == nominalType(owner, types: types))
                    }
                } else {
                    let active = try #require(symbols.lookup(fqName: row.path + [interner.intern("isActive")]))
                    #expect(symbols.parentSymbol(for: active) == owner)
                    #expect(symbols.propertyType(for: active) == types.booleanType)
                }
                #expect(symbols.children(of: row.factory).isEmpty)
            }
        }
    }

    @Test(arguments: [false, true])
    func ordinarySameNameFactoriesAndNominalsKeepTheirOwnCalls(authoredEnum: Bool) throws {
        let ctx = try kirContext(from: [
            """
            package kotlinx.coroutines
            public fun Job(value: String): Int = value.length
            public fun CoroutineScope(value: Int): Int = value
            public fun CoroutineStart(value: String): Int = value.length
            """,
            """
            import kotlinx.coroutines.*
            fun factoryJob(): Int = Job("abc")
            fun factoryScope(): Int = CoroutineScope(17)
            fun factoryStart(): Int = CoroutineStart("abc")
            fun startIsLazy(start: CoroutineStart): Boolean = start === CoroutineStart.LAZY
            fun lazy(): Boolean = startIsLazy(CoroutineStart.LAZY)
            fun defaultStart(): Boolean = startIsLazy(CoroutineStart.DEFAULT)
            fun active(job: Job): Boolean = job.isActive
            fun scopeActive(scope: CoroutineScope): Boolean = scope.isActive
            """
        ], bundledStdlibFiles: authoredEnum ? ["kotlinx/coroutines/CoroutineStart.kt"] : [])
        let sema = try #require(ctx.sema)
        let contracts: [(String, TypeID, SymbolKind)] = [
            ("Job", sema.types.stringType, .interface),
            ("CoroutineScope", sema.types.intType, .interface),
            ("CoroutineStart", sema.types.stringType, .enumClass),
        ]
        for (name, input, kind) in contracts {
            let path = ["kotlinx", "coroutines", name].map(ctx.interner.intern)
            let nominal = try #require(sema.symbols.lookupNominal(fqName: path))
            #expect(sema.symbols.symbol(nominal)?.kind == kind)
            let factory = try #require(sema.symbols.lookupAll(fqName: path).first {
                sema.symbols.functionSignature(for: $0)?.parameterTypes == [input]
            })
            #expect(factory != nominal)
            #expect(sema.symbols.functionSignature(for: factory)?.returnType == sema.types.intType)
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == factory })
            if kind == .enumClass {
                #expect(sema.symbols.isSourceBackedSymbol(nominal) == authoredEnum)
                for name in ["DEFAULT", "LAZY", "ATOMIC", "UNDISPATCHED"] {
                    let rows = sema.symbols.lookupAll(fqName: path + [ctx.interner.intern(name)])
                    let entry = try #require(rows.first)
                    #expect(rows.count == 1)
                    #expect(sema.symbols.parentSymbol(for: entry) == nominal)
                    #expect(sema.symbols.propertyType(for: entry) == nominalType(nominal, types: sema.types))
                    #expect(sema.symbols.isSourceBackedSymbol(entry) == authoredEnum)
                }
            } else {
                let active = try #require(sema.symbols.lookup(fqName: path + [ctx.interner.intern("isActive")]))
                #expect(sema.symbols.parentSymbol(for: active) == nominal)
            }
        }
    }
}
