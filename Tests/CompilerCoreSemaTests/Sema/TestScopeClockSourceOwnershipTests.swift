@testable import CompilerCore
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
        for (index, expectsBareClock) in [(.empty, true), (index, false), (importedIndex, false)] {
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
