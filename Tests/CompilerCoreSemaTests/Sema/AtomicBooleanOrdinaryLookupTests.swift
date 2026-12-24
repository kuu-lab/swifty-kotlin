@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct AtomicBooleanOrdinaryLookupTests {
    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func canonicalBooleanSurfaceUsesMembersFromTypeOnlyImport(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun read(flag: AtomicBoolean): Boolean = flag.load()
            fun swap(flag: AtomicBoolean): Boolean = flag.exchange(newValue = false)
            fun exchange(flag: AtomicBoolean): Boolean = flag.compareAndExchange(expectedValue = false, newValue = true)
            fun change(flag: AtomicBoolean): Boolean = flag.compareAndSet(expectedValue = true, newValue = false)
            fun save(flag: AtomicBoolean) { flag.store(newValue = true) }
            fun render(flag: AtomicBoolean): String = flag.toString()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: pkg + [ctx.interner.intern("AtomicBoolean")]))
        for name in ["load", "exchange", "compareAndExchange", "compareAndSet", "store", "toString"] {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.parentSymbol(for: chosen) == owner)
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
        let names = KnownCompilerNames(interner: ctx.interner)
        #expect(!names.atomicMigrationReceiverFQNames.contains(pkg + [ctx.interner.intern("AtomicBoolean")]))
        #expect(names.atomicMigrationReceiverFQNames.contains(["kotlin", "concurrent", "AtomicBoolean"].map(ctx.interner.intern)))
        #expect(names.atomicMigrationReceiverFQNames.contains(["java", "util", "concurrent", "atomic", "AtomicBoolean"].map(ctx.interner.intern)))
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func explicitCompatibilityAliasesRemainVisible(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            import kotlin.concurrent.atomics.store as legacyStore
            import kotlin.concurrent.atomics.toString as legacyRender
            fun save(flag: AtomicBoolean) { flag.legacyStore(value = true) }
            fun render(flag: AtomicBoolean): String = flag.legacyRender()
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (alias, name) in [("legacyStore", "store"), ("legacyRender", "toString")] {
            let call = try #require(memberCallExprIDs(named: alias, in: ast, interner: ctx.interner)
                .first { isUserSourceExpr($0, in: ctx) })
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(sema.symbols.symbol(chosen)?.fqName == ["kotlin", "concurrent", "atomics", name].map(ctx.interner.intern))
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
        }
    }

    @Test
    func unimportedLegacyParameterNameDoesNotBecomeAnImplicitMember() throws {
        _ = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun save(flag: AtomicBoolean) { flag.store(value = true) }
            """, expecting: [.error(atLeast: true)], includeStdlib: true,
            allowDefaultStdlibLibrary: false)
    }

    @Test
    func noStdlibCoreBootstrapStillResolves() throws {
        _ = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicBoolean
            fun core(flag: AtomicBoolean): Boolean {
                flag.store(true)
                flag.exchange(false)
                return flag.compareAndExchange(false, true) == flag.load()
            }
            """, includeStdlib: false)
    }
}
