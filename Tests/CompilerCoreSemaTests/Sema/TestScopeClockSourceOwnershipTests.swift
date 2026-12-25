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
        }
    }
}
