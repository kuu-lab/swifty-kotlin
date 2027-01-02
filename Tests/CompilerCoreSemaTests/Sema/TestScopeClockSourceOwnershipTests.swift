@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

private let schedulerSourcePath = "__bundled_kotlinx/coroutines/test/TestCoroutineScheduler.kt"
private let testScopeSourcePath = "__bundled_kotlinx/coroutines/test/TestScope.kt"

@Suite
struct TestScopeClockSourceOwnershipTests {
    @Test(arguments: ["complete", "missing", "symbolOnly", "nominalOnly",
                     "otherParents", "reverse", "scopeOnly"])
    func importedTestScopeRetainsKnownDeclaredParents(shape: String) throws {
        let interner = StringInterner()
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let phase = DataFlowSemaPhase()
        let package = ["kotlinx", "coroutines"].map(interner.intern)
        _ = phase.ensureSyntheticCoroutinePackage(package, symbols: symbols, interner: interner)
        let testPackage = phase.ensureSyntheticCoroutinePackage(
            package + [interner.intern("test")], symbols: symbols, interner: interner
        )
        let scope = phase.ensureClassSymbol(named: "CoroutineScope", in: package, symbols: symbols, interner: interner)
        let scopeType = types.make(.classType(ClassType(classSymbol: scope, args: [], nullability: .nonNull)))
        func declare(_ name: String, in pkg: [InternedString]) -> SymbolID {
            let id = interner.intern(name)
            return symbols.define(kind: .interface, name: id, fqName: pkg + [id],
                declSite: nil, visibility: .public, flags: [.importedLibrary])
        }
        let marker = declare("Marker", in: testPackage)
        let other = declare("Other", in: testPackage)
        let testScope = declare("TestScope", in: testPackage)
        symbols.markImportedStdlibSymbol(testScope)
        let declared: [SymbolID]
        let nominal: [SymbolID]
        switch shape {
        case "complete": declared = [marker, scope]; nominal = [scope, marker]
        case "symbolOnly": declared = [marker, scope]; nominal = []
        case "nominalOnly": declared = []; nominal = [marker, scope]
        case "otherParents": declared = [marker]; nominal = [other]
        case "reverse": declared = [other, scope, marker]; nominal = [marker, other, scope]
        case "scopeOnly": declared = [scope]; nominal = [scope]
        default: declared = []; nominal = []
        }
        symbols.setDirectSupertypes(declared, for: testScope)
        types.setNominalDirectSupertypes(nominal, for: testScope)
        let declaredArgs: [TypeArg] = [.invariant(types.stringType)]
        let nominalArgs: [TypeArg] = [.invariant(types.intType)]
        // Record existing arguments only where the parent is already known.
        for parent in declared where parent != scope {
            symbols.setSupertypeTypeArgs(declaredArgs, for: testScope, supertype: parent)
        }
        for parent in nominal where parent != scope {
            types.setNominalSupertypeTypeArgs(nominalArgs, for: testScope, supertype: parent)
        }
        var context = SyntheticCoroutineRegistryContext(
            symbols: symbols, types: types, interner: interner,
            bundledIndex: .empty, projectsCoroutineContextIsActive: false
        )
        context.coroutinesPkg = package
        context.coroutineScopeSymbol = scope
        context.coroutineScopeType = scopeType
        phase.registerCoroutineTestStubs(context: &context)
        let expectedDeclared = declared.contains(scope) ? declared : declared + [scope]
        let expectedNominal = nominal.contains(scope) ? nominal : nominal + [scope]
        #expect(symbols.lookupAll(fqName: testPackage + [interner.intern("TestScope")]) == [testScope])
        #expect(symbols.directSupertypes(for: testScope) == expectedDeclared)
        #expect(Set(types.directNominalSupertypes(for: testScope)) == Set(expectedNominal))
        for parent in [marker, other] {
            #expect(symbols.supertypeTypeArgs(for: testScope, supertype: parent) ==
                (declared.contains(parent) ? declaredArgs : []))
            #expect(types.nominalSupertypeTypeArgs(for: testScope, supertype: parent) ==
                (nominal.contains(parent) ? nominalArgs : []))
        }
    }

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
        #expect(symbols.lookupAll(fqName: owner + [interner.intern("testScheduler")]).isEmpty)
        #expect(symbols.lookupAll(fqName: owner + [interner.intern("backgroundScope")]).count == 1)

        phase.registerCoroutineSyncStubs(context: &context)
        let schedulerPath = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(interner.intern)
        let mutexPath = ["kotlinx", "coroutines", "sync", "Mutex"].map(interner.intern)
        let semaphorePath = ["kotlinx", "coroutines", "sync", "Semaphore"].map(interner.intern)
        var nominalTypes: [TypeID] = []
        var nominalIDs: [SymbolID] = []
        #expect(symbols.lookupNominal(fqName: schedulerPath) == nil)
        for nominalPath in [owner, mutexPath, semaphorePath] {
            let nominal = try #require(symbols.lookupNominal(fqName: nominalPath))
            let type = try #require(symbols.propertyType(for: nominal))
            #expect(type == types.make(.classType(ClassType(
                classSymbol: nominal, args: [], nullability: .nonNull
            ))))
            nominalTypes.append(type)
            nominalIDs.append(nominal)
        }
        #expect(nominalTypes.map(\.rawValue) == nominalTypes.map(\.rawValue).sorted())
        #expect(symbols.directSupertypes(for: nominalIDs[0]) == [scope])
        #expect(types.directNominalSupertypes(for: nominalIDs[0]) == [scope])
        let background = try #require(symbols.lookup(fqName: owner + [interner.intern("backgroundScope")]))
        #expect(symbols.propertyType(for: background) == scopeType)
        let constructorPath = schedulerPath + [interner.intern("<init>")]
        #expect(symbols.lookupAll(fqName: constructorPath).isEmpty)

        for (nominalPath, type, memberNames) in [
            (mutexPath, nominalTypes[1], ["lock", "unlock"]),
            (semaphorePath, nominalTypes[2], ["acquire", "release"]),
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
        for (position, path) in [owner, mutexPath, semaphorePath].enumerated() {
            #expect(symbols.lookupAll(fqName: path) == [nominalIDs[position]])
            #expect(symbols.propertyType(for: nominalIDs[position]) == nominalTypes[position])
        }
        #expect(symbols.lookupNominal(fqName: schedulerPath) == nil)
        #expect(symbols.lookupAll(fqName: constructorPath).isEmpty)
        #expect(symbols.lookupAll(fqName: owner + [interner.intern("testScheduler")]).isEmpty)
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
    func bundledClockAndSchedulerUseDeclaredOpaqueHandleAPIs() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestScope
        import kotlinx.coroutines.test.currentTime
        import kotlinx.coroutines.test.TestCoroutineScheduler
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        @OptIn(ExperimentalCoroutinesApi::class)
        fun clock(scope: TestScope): Long = scope.currentTime
        fun makeScheduler(): TestCoroutineScheduler = TestCoroutineScheduler()
        """, includeStdlib: true)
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
        let ownerName = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerName))
        let constructors = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("<init>")])
            .filter { sema.symbols.symbol($0)?.kind == .constructor }
        try #require(constructors.count == 1)
        let constructor = constructors[0]
        let constructorInfo = try #require(sema.symbols.symbol(constructor))
        #expect(sema.symbols.parentSymbol(for: constructor) == owner)
        #expect(constructorInfo.visibility == .public)
        #expect(constructorInfo.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == schedulerSourcePath)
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
        let schedulerFunction = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "makeScheduler"
            else { return nil }
            return function
        }.first)
        let calls = schedulerFunction.body.filter {
            guard case let .call(_, name, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
            return ctx.interner.resolve(name) == "kk_test_scheduler_new" && arguments.isEmpty && !canThrow && thrown == nil
        }
        #expect(calls.count == 1)
    }
}

@Suite
struct TestSchedulerConstructorSourceOwnershipTests {
    @Test
    func constructorRequiresSource() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestCoroutineScheduler
        import kotlinx.coroutines.test.TestScope
        fun makeScheduler(): TestCoroutineScheduler = TestCoroutineScheduler()
        fun read(scope: TestScope) = scope.testScheduler
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
        #expect(ctx.errorDiagnostics.contains { $0.message.contains("testScheduler") })
        let sema = try #require(ctx.sema)
        let owner = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(ctx.interner.intern)
        let scope = ["kotlinx", "coroutines", "test", "TestScope"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupNominal(fqName: owner) == nil)
        #expect(sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern("<init>")]).isEmpty)
        #expect(sema.symbols.lookupAll(fqName: scope + [ctx.interner.intern("testScheduler")]).isEmpty)
    }
}

@Suite
struct TestScopeSchedulerSourceOwnershipTests {
    @Test
    func schedulerRowsRequireAnActualNominalEvenWithLegacyIndex() throws {
        let ctx = makeContextFromSource("fun noop() {}", includeStdlib: false)
        let actual = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path == testScopeSourcePath })
        _ = ctx.sourceManager.addFile(path: actual.path, contents: actual.contents, origin: .bundledStdlib)
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: interner)
        let owner = ["kotlinx", "coroutines", "test", "TestScope"].map(interner.intern)
        let clock = interner.intern("currentTime")
        let scheduler = interner.intern("testScheduler")
        #expect(index.containsSourceLinkedMemberProperty(owner: owner, name: scheduler, link: "kk_test_scope_scheduler"))
        let background = interner.intern("backgroundScope")
        #expect(index.containsSourceLinkedMemberProperty(owner: owner, name: background, link: "kk_test_scope_background_scope"))
        let clockKey = BundledMemberKey(ownerFQName: owner, name: clock, arity: 0)
        let encoded = PrecomputedBundledMemberIndex.encode(keys: [clockKey], interner: interner)
        let imported = try #require(PrecomputedBundledMemberIndex(data: encoded, interner: interner))
        let importedIndex = BundledDeclarationIndex(importedMemberIndex: imported)

        for (index, expectsBareBackground) in [(index, false), (importedIndex, true)] {
            let symbols = SymbolTable()
            let types = TypeSystem()
            let phase = DataFlowSemaPhase()
            let package = ["kotlinx", "coroutines"].map(interner.intern)
            _ = phase.ensureSyntheticCoroutinePackage(package, symbols: symbols, interner: interner)
            let scope = phase.ensureClassSymbol(named: "CoroutineScope", in: package, symbols: symbols, interner: interner)
            let scopeType = types.make(.classType(ClassType(classSymbol: scope, args: [], nullability: .nonNull)))
            var context = SyntheticCoroutineRegistryContext(
                symbols: symbols, types: types, interner: interner,
                bundledIndex: index, projectsCoroutineContextIsActive: false
            )
            context.coroutinesPkg = package
            context.coroutineScopeSymbol = scope
            context.coroutineScopeType = scopeType
            phase.registerCoroutineTestStubs(context: &context)
            // A property index alone cannot authorize inventing its return type.
            #expect(symbols.lookupAll(fqName: owner + [scheduler]).isEmpty)
            #expect(symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(interner.intern)) == nil)
            #expect(symbols.lookupAll(fqName: owner + [clock]).isEmpty)
            let backgrounds = symbols.lookupAll(fqName: owner + [background])
            #expect(backgrounds.count == (expectsBareBackground ? 1 : 0))
            if let row = backgrounds.first {
                #expect(symbols.propertyType(for: row) == scopeType)
                #expect(symbols.externalLinkName(for: row) == "kk_test_scope_background_scope")
            }
        }
    }

    @Test(arguments: [false, true], [TargetTriple.hostDefault(), .wasmWASI])
    func schedulerReadKeepsOpaqueABI(authored: Bool, target: TargetTriple) throws {
        let catalog = authored ? [
            "kotlinx/coroutines/Annotations.kt",
            "kotlin/internal/Annotations.kt",
        ] : []
        let source = """
            import kotlinx.coroutines.test.TestScope
            import kotlinx.coroutines.test.TestCoroutineScheduler
            import kotlinx.coroutines.CoroutineScope

            fun direct(scope: TestScope): TestCoroutineScheduler = scope.testScheduler
            fun safe(scope: TestScope?): TestCoroutineScheduler? = scope?.testScheduler
            fun TestScope.implicitScheduler(): TestCoroutineScheduler = testScheduler
            fun base(scope: TestScope): CoroutineScope = scope
            fun background(scope: TestScope): CoroutineScope = scope.backgroundScope
            """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = if authored {
            try makeCompilationContext(inputs: [path], bundledStdlibFiles: catalog, target: target)
        } else {
            makeCompilationContext(inputs: [path], includeStdlib: false, allowDefaultStdlibLibrary: false, target: target)
        }
        if authored {
            // Isolate the actual provider declarations without pulling in
            // the scheduler extension implementations' Throwable closure.
            // Both prefixes are bytes from the target catalog, not fabricated
            // replacement declarations.
            let actual = try #require(BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm).first {
                $0.path == "__bundled_kotlinx/coroutines/test/TestScope.kt"
            })
            let completeSource = String(decoding: actual.contents, as: UTF8.self)
            let factory = try #require(completeSource.range(of: #"@KsSymbolName("kk_test_scope_new_with_context")"#))
            _ = ctx.sourceManager.addFile(
                path: actual.path, contents: Data(completeSource[..<factory.lowerBound].utf8),
                origin: .bundledStdlib
            )
            let scheduler = try #require(BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm).first {
                $0.path == schedulerSourcePath
            })
            let schedulerSource = String(decoding: scheduler.contents, as: UTF8.self)
            let extensions = try #require(schedulerSource.range(of: #"@KsSymbolName("kk_test_scheduler_advance_time_by")"#))
            _ = ctx.sourceManager.addFile(
                path: scheduler.path, contents: Data(schedulerSource[..<extensions.lowerBound].utf8),
                origin: .bundledStdlib
            )
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        if !authored {
            try runSema(ctx)
            #expect(ctx.errorDiagnostics.contains { $0.code == "KSWIFTK-SEMA-UNRESOLVED-IMPORT" })
            let sema = try #require(ctx.sema)
            let scheduler = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(ctx.interner.intern)
            let scope = ["kotlinx", "coroutines", "test", "TestScope"].map(ctx.interner.intern)
            #expect(sema.symbols.lookupNominal(fqName: scheduler) == nil)
            #expect(sema.symbols.lookupAll(fqName: scope + [ctx.interner.intern("testScheduler")]).isEmpty)
            #expect(sema.symbols.lookupAll(fqName: scope + [ctx.interner.intern("backgroundScope")]).count == 1)
            return
        }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let kir = try #require(ctx.kir)
        let interner = ctx.interner
        let owner = ["kotlinx", "coroutines", "test", "TestScope"].map(interner.intern)
        let nominals = sema.symbols.lookupAll(fqName: owner).filter {
            let kind = sema.symbols.symbol($0)?.kind
            return kind == .interface || kind == .class
        }
        try #require(nominals.count == 1)
        let scope = try #require(nominals.first)
        #expect(sema.symbols.symbol(scope)?.kind == .interface)
        #expect(!sema.symbols.isSyntheticStubSymbol(scope))
        let schedulerNominal = try #require(sema.symbols.lookupNominal(fqName:
            ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(interner.intern)))
        let schedulerInfo = try #require(sema.symbols.symbol(schedulerNominal))
        #expect(!sema.symbols.isSyntheticStubSymbol(schedulerNominal))
        #expect(schedulerInfo.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == schedulerSourcePath)
        let schedulerRows = sema.symbols.lookupAll(fqName: owner + [interner.intern("testScheduler")])
        try #require(schedulerRows.count == 1)
        let scheduler = try #require(schedulerRows.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(scheduler))
        #expect(sema.symbols.propertyType(for: scheduler) == sema.types.make(.classType(ClassType(classSymbol: schedulerNominal))))
        #expect(sema.symbols.parentSymbol(for: scheduler) == scope)
        #expect(sema.symbols.externalLinkName(for: scheduler) == "kk_test_scope_scheduler")
        let background = try #require(sema.symbols.lookup(fqName: owner + [interner.intern("backgroundScope")]))
        #expect(!sema.symbols.isSyntheticStubSymbol(background))
        #expect(sema.symbols.parentSymbol(for: background) == scope)
        #expect(sema.symbols.externalLinkName(for: background) == "kk_test_scope_background_scope")
        let base = try #require(sema.symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "CoroutineScope"].map(interner.intern)))
        #expect(sema.symbols.directSupertypes(for: scope) == [base])
        #expect(sema.types.directNominalSupertypes(for: scope) == [base])

        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        for name in ["direct", "safe", "implicitScheduler", "background"] {
            let link = name == "background" ? "kk_test_scope_background_scope" : "kk_test_scope_scheduler"
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            var calls = 0
            for instruction in function.body {
                if case let .call(_, callee, arguments, result, canThrow, thrown, _, _) = instruction,
                   interner.resolve(callee) == link {
                    #expect(arguments.count == 1)
                    #expect(result != nil && !canThrow && thrown == nil)
                    calls += 1
                }
                if case let .virtualCall(_, callee, _, _, _, _, _, _) = instruction {
                    #expect(!interner.resolve(callee).contains("testScheduler"))
                    #expect(!interner.resolve(callee).contains("backgroundScope"))
                }
            }
            #expect(calls == 1, "\(name)")
        }
    }
}
