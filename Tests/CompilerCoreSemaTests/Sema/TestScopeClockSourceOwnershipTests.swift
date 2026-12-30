@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct TestScopeClockSourceOwnershipTests {
    @Test
    func sourceAndImportedReceiverKeysRetireOnlyTheSyntheticClock() throws {
        let ctx = makeContextFromSource("fun noop() {}", includeStdlib: false)
        let path = "__bundled_kotlinx/coroutines/test/TestScope.kt"
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first { $0.path == path })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        // Only parsing/indexing is necessary to validate the early registration
        // gate; do not compile or build the whole standard library for this test.
        try runFrontend(ctx)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let index = BundledDeclarationIndex.build(ast: ast, sourceManager: ctx.sourceManager, interner: interner)
        let owner = ["kotlinx", "coroutines", "test", "TestScope"].map(interner.intern)
        let clock = interner.intern("currentTime")
        #expect(index.contains(ownerFQName: owner, name: clock, arity: 0))

        let key = BundledMemberKey(ownerFQName: owner, name: clock, arity: 0)
        let encoded = PrecomputedBundledMemberIndex.encode(keys: [key], interner: interner)
        let imported = try #require(PrecomputedBundledMemberIndex(data: encoded, interner: interner))
        let importedIndex = BundledDeclarationIndex(importedMemberIndex: imported)
        for (index, expectsBareClock, expectsBareScheduler) in [
            (.empty, true, true), (index, false, false), (importedIndex, false, true)
        ] {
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
                bundledIndex: index, projectsCoroutineContextIsActive: false
            )
            context.coroutinesPkg = package
            context.coroutineScopeSymbol = scope
            context.coroutineScopeType = scopeType
            phase.registerCoroutineTestStubs(context: &context)
            let properties = symbols.lookupAll(fqName: owner + [clock])
            #expect(properties.count == (expectsBareClock ? 1 : 0))
            if expectsBareClock {
                let property = try #require(properties.first)
                #expect(symbols.propertyType(for: property) == types.longType)
            }
            #expect(symbols.lookupAll(fqName: owner + [interner.intern("testScheduler")]).count == (expectsBareScheduler ? 1 : 0))
            #expect(symbols.lookupAll(fqName: owner + [interner.intern("backgroundScope")]).count == 1)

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
            if expectsBareScheduler {
                let schedulerProperty = try #require(symbols.lookup(fqName: owner + [interner.intern("testScheduler")]))
                #expect(symbols.propertyType(for: schedulerProperty) == nominalTypes[0])
                #expect(symbols.parentSymbol(for: schedulerProperty) == nominalIDs[1])
                #expect(symbols.externalLinkName(for: schedulerProperty) == "kk_test_scope_scheduler")
            }
            #expect(symbols.directSupertypes(for: nominalIDs[1]) == [scope])
            #expect(types.directNominalSupertypes(for: nominalIDs[1]) == [scope])
            let background = try #require(symbols.lookup(fqName: owner + [interner.intern("backgroundScope")]))
            #expect(symbols.propertyType(for: background) == scopeType)
            let constructorPath = schedulerPath + [interner.intern("<init>")]
            let ctor = try #require(symbols.lookup(fqName: constructorPath))
            #expect(symbols.functionSignature(for: ctor)?.returnType == nominalTypes[0])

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
            #expect(symbols.lookupAll(fqName: constructorPath) == [ctor])
        }
    }
}


@Suite
struct TestScopeSchedulerSourceOwnershipTests {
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
            // Isolate the real opaque interface declaration without requiring
            // the scheduler implementation's Throwable/collection closure.
            // The preceding imports and declaration are bytes of the actual
            // target catalog file, not a fabricated TestScope fixture.
            let actual = try #require(BundledStdlib.collectBundledStdlibSources(forWasmTarget: target.isWasm).first {
                $0.path == "__bundled_kotlinx/coroutines/test/TestScope.kt"
            })
            let completeSource = String(decoding: actual.contents, as: UTF8.self)
            let factory = try #require(completeSource.range(of: #"@KsSymbolName("kk_test_scope_new_with_context")"#))
            _ = ctx.sourceManager.addFile(
                path: actual.path, contents: Data(completeSource[..<factory.lowerBound].utf8),
                origin: .bundledStdlib
            )
        }
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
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
        #expect(sema.symbols.symbol(scope)?.kind == (authored ? .interface : .class))
        #expect(sema.symbols.isSyntheticStubSymbol(scope) != authored)
        let schedulerRows = sema.symbols.lookupAll(fqName: owner + [interner.intern("testScheduler")])
        try #require(schedulerRows.count == 1)
        let scheduler = try #require(schedulerRows.first)
        #expect(sema.symbols.isSyntheticStubSymbol(scheduler) != authored)
        #expect(sema.symbols.parentSymbol(for: scheduler) == scope)
        #expect(sema.symbols.externalLinkName(for: scheduler) == "kk_test_scope_scheduler")
        let background = try #require(sema.symbols.lookup(fqName: owner + [interner.intern("backgroundScope")]))
        #expect(sema.symbols.isSyntheticStubSymbol(background))
        #expect(sema.symbols.externalLinkName(for: background) == "__kk_identity")
        let base = try #require(sema.symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "CoroutineScope"].map(interner.intern)))
        #expect(sema.symbols.directSupertypes(for: scope) == [base])
        #expect(sema.types.directNominalSupertypes(for: scope) == [base])

        let functions = kir.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }
        for name in ["direct", "safe", "implicitScheduler"] {
            let function = try #require(functions.first { interner.resolve($0.name) == name })
            var calls = 0
            for instruction in function.body {
                if case let .call(_, callee, arguments, result, canThrow, thrown, _, _) = instruction,
                   interner.resolve(callee) == "kk_test_scope_scheduler" {
                    #expect(arguments.count == 1)
                    #expect(result != nil && !canThrow && thrown == nil)
                    calls += 1
                }
                if case let .virtualCall(_, callee, _, _, _, _, _, _) = instruction {
                    #expect(!interner.resolve(callee).contains("testScheduler"))
                }
            }
            #expect(calls == 1, "\(name)")
        }
    }
}
