@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

private let schedulerSourcePath = "__bundled_kotlinx/coroutines/test/TestCoroutineScheduler.kt"
private let testScopeSourcePath = "__bundled_kotlinx/coroutines/test/TestScope.kt"

private func addTestScopeSources(to ctx: CompilationContext, includeScope: Bool = false) throws {
    let sources = try BundledStdlib.collectBundledStdlibSources()
    var required = [
        schedulerSourcePath,
        "__bundled_kotlinx/coroutines/Annotations.kt",
        "__bundled_kotlin/internal/Annotations.kt",
        "__bundled_kotlin/Exceptions.kt",
        "__bundled_kotlin/RuntimeException/Stdlib.kt",
        "__bundled_kotlin/Throwable.kt",
        "__bundled_java/lang/StackTraceElement.kt",
    ]
    if includeScope { required.append(testScopeSourcePath) }
    for path in required {
        let source = try #require(sources.first { $0.path == path })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
    }
}

@Suite
struct TestScopeClockSourceOwnershipTests {
    @Test
    func retainedOpaqueScopeAndSyncNominalsKeepTheirContract() throws {
        let interner = StringInterner()
        let owner = ["kotlinx", "coroutines", "test", "TestScope"].map(interner.intern)
        let clock = interner.intern("currentTime")
        let symbols = SymbolTable()
        let types = TypeSystem()
        let phase = DataFlowSemaPhase()
        let package = ["kotlinx", "coroutines"].map(interner.intern)
        _ = phase.ensureSyntheticCoroutinePackage(package, symbols: symbols, interner: interner)
        let scope = phase.ensureClassSymbol(
            named: "CoroutineScope", in: package, symbols: symbols, interner: interner
        )
        let scopeType = types.make(.classType(ClassType(classSymbol: scope, args: [], nullability: .nonNull)))
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        context.coroutinesPkg = package
        context.coroutineScopeSymbol = scope
        context.coroutineScopeType = scopeType
        phase.registerCoroutineTestStubs(context: &context)
        #expect(symbols.lookupAll(fqName: owner + [clock]).isEmpty)
        for name in ["testScheduler", "backgroundScope"] {
            #expect(symbols.lookupAll(fqName: owner + [interner.intern(name)]).count == 1)
        }

        phase.registerCoroutineSyncStubs(context: &context)
        let schedulerPath = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(interner.intern)
        let mutexPath = ["kotlinx", "coroutines", "sync", "Mutex"].map(interner.intern)
        let semaphorePath = ["kotlinx", "coroutines", "sync", "Semaphore"].map(interner.intern)
        var nominalTypes: [TypeID] = []
        var nominalIDs: [SymbolID] = []
        for nominalPath in [schedulerPath, owner, mutexPath, semaphorePath] {
            let nominal = try #require(symbols.lookupNominal(fqName: nominalPath))
            let type = try #require(symbols.propertyType(for: nominal))
            #expect(type == types.make(.classType(ClassType(
                classSymbol: nominal, args: [], nullability: .nonNull
            ))))
            nominalTypes.append(type)
            nominalIDs.append(nominal)
        }
        #expect(nominalTypes.map(\.rawValue) == nominalTypes.map(\.rawValue).sorted())
        let schedulerProperty = try #require(symbols.lookup(fqName: owner + [interner.intern("testScheduler")]))
        #expect(symbols.propertyType(for: schedulerProperty) == nominalTypes[0])
        #expect(symbols.parentSymbol(for: schedulerProperty) == nominalIDs[1])
        #expect(symbols.directSupertypes(for: nominalIDs[1]) == [scope])
        #expect(types.directNominalSupertypes(for: nominalIDs[1]) == [scope])
        let background = try #require(symbols.lookup(fqName: owner + [interner.intern("backgroundScope")]))
        #expect(symbols.propertyType(for: background) == scopeType)
        let constructorPath = schedulerPath + [interner.intern("<init>")]
        #expect(symbols.lookupAll(fqName: constructorPath).isEmpty)

        for (nominalPath, type, memberNames) in [
            (mutexPath, nominalTypes[2], ["lock", "unlock"]),
            (semaphorePath, nominalTypes[3], ["acquire", "release"]),
        ] {
            for name in memberNames {
                let members = symbols.lookupAll(fqName: nominalPath + [interner.intern(name)])
                #expect(members.count == (nominalPath == mutexPath ? 2 : 1))
                for member in members {
                    let signature = try #require(symbols.functionSignature(for: member))
                    #expect(signature.receiverType == type)
                    #expect(signature.returnType == types.unitType)
                    #expect(signature.isSuspend == (name == "lock" || name == "acquire"))
                }
            }
        }
        phase.registerCoroutineTestStubs(context: &context)
        phase.registerCoroutineSyncStubs(context: &context)
        for (position, path) in [schedulerPath, owner, mutexPath, semaphorePath].enumerated() {
            #expect(symbols.lookupAll(fqName: path) == [nominalIDs[position]])
            #expect(symbols.propertyType(for: nominalIDs[position]) == nominalTypes[position])
        }
        #expect(symbols.lookupAll(fqName: constructorPath).isEmpty)
        #expect(symbols.lookupAll(fqName: owner + [clock]).isEmpty)
    }

    @Test
    func bareClockRequiresAnActualExtension() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestScope
        fun read(scope: TestScope): Long = scope.currentTime
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let owner = ["kotlinx", "coroutines", "test", "TestScope", "currentTime"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: owner).isEmpty)
    }

    @Test
    func userClockExtensionOwnsOrdinaryAndSafeReads() throws {
        let ctx = try kirContext(from: """
        import kotlinx.coroutines.test.TestScope
        val TestScope.currentTime: String get() = "custom"
        fun read(scope: TestScope): String = scope.currentTime
        fun safe(scope: TestScope?): String? = scope?.currentTime
        """, includeStdlib: false)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let property = try #require(sema.symbols.lookup(fqName: [ctx.interner.intern("currentTime")]))
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        for name in ["read", "safe"] {
            let function = try findKIRFunction(named: name, in: kir, interner: ctx.interner)
            #expect(function.body.contains { instruction in
                guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
                return symbol == getter
            })
        }
    }

    @Test
    func bundledClockUsesTheDeclaredOpaqueHandleExtension() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestScope
        import kotlinx.coroutines.test.currentTime
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        @OptIn(ExperimentalCoroutinesApi::class)
        fun clock(scope: TestScope): Long = scope.currentTime
        """, includeStdlib: false)
        try addTestScopeSources(to: ctx, includeScope: true)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let property = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "test", "currentTime"].map(ctx.interner.intern)))
        let info = try #require(sema.symbols.symbol(property))
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == testScopeSourcePath)
        let getter = try #require(sema.symbols.extensionPropertyGetterAccessor(for: property))
        let function = try findKIRFunction(named: "clock", in: kir, interner: ctx.interner)
        #expect(function.body.contains { instruction in
            guard case let .call(symbol, _, _, _, _, _, _, _) = instruction else { return false }
            return symbol == getter
        })
    }
}

@Suite
struct TestSchedulerConstructorSourceOwnershipTests {
    @Test(arguments: [false, true])
    func constructorRequiresSourceAndKeepsOpaqueRuntimeABI(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestCoroutineScheduler
        fun makeScheduler(): TestCoroutineScheduler = TestCoroutineScheduler()
        """)
        if bundled {
            try addTestScopeSources(to: ctx)
        }
        if !bundled {
            try runSema(ctx)
            #expect(ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0023" && $0.message.contains("TestCoroutineScheduler")
            })
            let sema = try #require(ctx.sema)
            let ctor = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler", "<init>"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: ctor).isEmpty)
            return
        }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerName = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerName))
        let constructors = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("<init>")])
            .filter { sema.symbols.symbol($0)?.kind == .constructor }
        try #require(constructors.count == 1)
        let constructor = constructors[0]
        let info = try #require(sema.symbols.symbol(constructor))
        #expect(sema.symbols.parentSymbol(for: constructor) == owner)
        #expect(info.visibility == .public)
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == schedulerSourcePath)
        #expect(sema.symbols.externalLinkName(for: constructor) == "kk_test_scheduler_new")
        #expect(sema.symbols.functionSignature(for: constructor)?.parameterTypes.isEmpty == true)
        let scopeScheduler = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "test", "TestScope", "testScheduler"].map(ctx.interner.intern)))
        let scopeSchedulerType = try #require(sema.symbols.propertyType(for: scopeScheduler))
        guard case let .classType(nominal) = sema.types.kind(of: scopeSchedulerType) else {
            Issue.record("TestScope.testScheduler lost its opaque nominal type")
            return
        }
        #expect(nominal.classSymbol == owner)

        let module = try #require(ctx.kir)
        let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "makeScheduler"
            else { return nil }
            return function
        }.first)
        let calls = function.body.filter {
            guard case let .call(_, name, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
            return ctx.interner.resolve(name) == "kk_test_scheduler_new" && arguments.isEmpty && !canThrow && thrown == nil
        }
        #expect(calls.count == 1)
    }
}
