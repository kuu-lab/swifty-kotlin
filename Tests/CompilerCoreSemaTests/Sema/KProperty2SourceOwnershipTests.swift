@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct KProperty2SourceOwnershipTests {
    @Test func twoReceiverInterfacesUseOrdinaryDeclarations() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KProperty2
        import kotlin.reflect.KMutableProperty2

        fun read(p: KProperty2<String, Int, Boolean>): Boolean = p.get("x", 1)
        fun invoke(p: KProperty2<String, Int, Boolean>): Boolean = p("x", 1)
        fun write(p: KMutableProperty2<String, Int, Boolean>) { p.set("x", 1, true) }
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/KProperty.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let reflect = ["kotlin", "reflect"].map(ctx.interner.intern)
        for (name, member) in [("KProperty2", "get"), ("KMutableProperty2", "set")] {
            let fqName = reflect + [ctx.interner.intern(name)]
            let nominals = sema.symbols.lookupAll(fqName: fqName)
            #expect(nominals.count == 1)
            let nominal = try #require(nominals.first)
            #expect(sema.symbols.isSourceBackedSymbol(nominal))
            #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
            #expect(sema.types.nominalTypeParameterSymbols(for: nominal).count == 3)
            let function = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(member)]))
            #expect(sema.symbols.isSourceBackedSymbol(function))
            #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == function })
        }
    }

    @Test func noStdlibDoesNotInventTwoReceiverReflectionTypes() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.KProperty2
        import kotlin.reflect.KMutableProperty2
        fun probe(p: KProperty2<String, Int, Boolean>, m: KMutableProperty2<String, Int, Boolean>) {}
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let reflect = ["kotlin", "reflect"].map(ctx.interner.intern)
        for name in ["KProperty2", "KMutableProperty2"] {
            #expect(sema.symbols.lookupAll(fqName: reflect + [ctx.interner.intern(name)]).isEmpty)
        }
        // Compiler-required callable reference arities continue to exist bare.
        for name in ["KProperty0", "KProperty1", "KMutableProperty0", "KMutableProperty1"] {
            #expect(sema.symbols.lookup(fqName: reflect + [ctx.interner.intern(name)]) != nil)
        }
    }
}
