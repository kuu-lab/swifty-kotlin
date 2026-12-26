@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite(.serialized)
struct AtomicIntArraySourceMemberTests {
    @Test(arguments: [false, true])
    func loadAtUsesNominalMemberWithoutExtensionImport(fromArtifact: Bool) throws {
        let mode: NativeStdlibOwnershipMode = fromArtifact ? .artifact : .source
        let ctx = try mode.context(for: """
        @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
        import kotlin.concurrent.atomics.AtomicIntArray
        import kotlin.concurrent.atomics.loadAt as legacyLoadAt

        fun read(values: AtomicIntArray, index: Int): Int =
            values.loadAt(index = index) + values.legacyLoadAt(index = index)
        """)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupAll(
            fqName: package + [ctx.interner.intern("AtomicIntArray")]
        ).first { sema.symbols.symbol($0)?.kind == .class })

        func chosenCallee(_ name: String) throws -> SymbolID {
            let call = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let expr = ExprID(rawValue: Int32(index))
                guard case let .memberCall(_, callee, _, _, range) = ast.arena.expr(expr),
                      ctx.sourceManager.origin(of: range.start.file) == .user,
                      callee == ctx.interner.intern(name) else { return nil }
                return expr
            }.first
            return try #require(call.flatMap { sema.bindings.callBinding(for: $0)?.chosenCallee })
        }

        let member = try chosenCallee("loadAt")
        #expect(sema.symbols.parentSymbol(for: member) == owner)
        #expect(mode.matchesOrigin(of: member, in: ctx))
        let legacy = try chosenCallee("legacyLoadAt")
        #expect(legacy != member)
        #expect(sema.symbols.symbol(legacy)?.fqName == package + [ctx.interner.intern("loadAt")])
    }

    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func javaPrimitiveArraysUseOrdinaryMembersAndExplicitAliases(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            import java.util.concurrent.atomic.AtomicIntegerArray
            import java.util.concurrent.atomic.AtomicLongArray
            import java.util.concurrent.atomic.loadAt as aliasLoad
            import java.util.concurrent.atomic.storeAt as aliasStore
            import java.util.concurrent.atomic.exchangeAt as aliasSwap
            import java.util.concurrent.atomic.compareAndSetAt as aliasCAS
            import java.util.concurrent.atomic.compareAndExchangeAt as aliasCAX
            import java.util.concurrent.atomic.fetchAndAddAt as aliasOldAdd
            import java.util.concurrent.atomic.addAndFetchAt as aliasNewAdd
            import java.util.concurrent.atomic.fetchAndIncrementAt as aliasOldInc
            import java.util.concurrent.atomic.incrementAndFetchAt as aliasNewInc
            import java.util.concurrent.atomic.fetchAndDecrementAt as aliasOldDec
            import java.util.concurrent.atomic.decrementAndFetchAt as aliasNewDec
            fun integers(a: AtomicIntegerArray) {
                a.loadAt(index = 0)
                a.storeAt(index = 0, value = 1)
                a.exchangeAt(index = 0, newValue = 1)
                a.compareAndSetAt(index = 0, expectedValue = 1, update = 1)
                a.compareAndExchangeAt(index = 0, expectedValue = 1, update = 1)
                a.fetchAndAddAt(index = 0, delta = 1)
                a.addAndFetchAt(index = 0, delta = 1)
                a.fetchAndIncrementAt(index = 0)
                a.incrementAndFetchAt(index = 0)
                a.fetchAndDecrementAt(index = 0)
                a.decrementAndFetchAt(index = 0)
                a.aliasLoad(index = 0)
                a.aliasStore(index = 0, value = 1)
                a.aliasSwap(index = 0, newValue = 1)
                a.aliasCAS(index = 0, expectedValue = 1, update = 1)
                a.aliasCAX(index = 0, expectedValue = 1, update = 1)
                a.aliasOldAdd(index = 0, delta = 1)
                a.aliasNewAdd(index = 0, delta = 1)
                a.aliasOldInc(index = 0)
                a.aliasNewInc(index = 0)
                a.aliasOldDec(index = 0)
                a.aliasNewDec(index = 0)
            }
            fun longs(a: AtomicLongArray) {
                a.loadAt(index = 0)
                a.storeAt(index = 0, value = 1L)
                a.exchangeAt(index = 0, newValue = 1L)
                a.compareAndSetAt(index = 0, expectedValue = 1L, update = 1L)
                a.compareAndExchangeAt(index = 0, expectedValue = 1L, update = 1L)
                a.fetchAndAddAt(index = 0, delta = 1L)
                a.addAndFetchAt(index = 0, delta = 1L)
                a.fetchAndIncrementAt(index = 0)
                a.incrementAndFetchAt(index = 0)
                a.fetchAndDecrementAt(index = 0)
                a.decrementAndFetchAt(index = 0)
                a.aliasLoad(index = 0)
                a.aliasStore(index = 0, value = 1L)
                a.aliasSwap(index = 0, newValue = 1L)
                a.aliasCAS(index = 0, expectedValue = 1L, update = 1L)
                a.aliasCAX(index = 0, expectedValue = 1L, update = 1L)
                a.aliasOldAdd(index = 0, delta = 1L)
                a.aliasNewAdd(index = 0, delta = 1L)
                a.aliasOldInc(index = 0)
                a.aliasNewInc(index = 0)
                a.aliasOldDec(index = 0)
                a.aliasNewDec(index = 0)
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let package = ["java", "util", "concurrent", "atomic"].map(ctx.interner.intern)
        let names = KnownCompilerNames(interner: ctx.interner)
        var owners: Set<SymbolID> = []
        for kind in ["AtomicIntegerArray", "AtomicLongArray"] {
            let fqName = package + [ctx.interner.intern(kind)]
            owners.insert(try #require(sema.symbols.lookupNominal(fqName: fqName)))
            #expect(names.atomicScalarFactoryFQNames.contains(fqName))
            #expect(!names.atomicMigrationReceiverFQNames.contains(fqName))
        }
        for (name, alias) in [
            ("loadAt", "aliasLoad"),
            ("storeAt", "aliasStore"),
            ("exchangeAt", "aliasSwap"),
            ("compareAndSetAt", "aliasCAS"),
            ("compareAndExchangeAt", "aliasCAX"),
            ("fetchAndAddAt", "aliasOldAdd"),
            ("addAndFetchAt", "aliasNewAdd"),
            ("fetchAndIncrementAt", "aliasOldInc"),
            ("incrementAndFetchAt", "aliasNewInc"),
            ("fetchAndDecrementAt", "aliasOldDec"),
            ("decrementAndFetchAt", "aliasNewDec"),
        ] {
            for spelling in [name, alias] {
                let calls = memberCallExprIDs(named: spelling, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 2)
                for call in calls {
                    let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                    #expect(mode.matchesOrigin(of: chosen, in: ctx))
                    if spelling == name {
                        let owner = try #require(sema.symbols.parentSymbol(for: chosen))
                        #expect(owners.contains(owner))
                    } else {
                        #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(name)])
                    }
                }
            }
        }
    }
}
