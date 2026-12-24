@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CanonicalNumericAtomicOrdinaryLookupTests {
    @Test(arguments: [NativeStdlibOwnershipMode.source, .artifact])
    func coreMembersAndExplicitExtensionImportsKeepTheirOwnScopes(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicInt
            import kotlin.concurrent.atomics.AtomicLong
            import kotlin.concurrent.atomics.incrementAndFetch
            import kotlin.concurrent.atomics.updateAndFetch
            import kotlin.concurrent.atomics.fetchAndIncrement
            import kotlin.concurrent.atomics.store as legacyStore

            fun intCore(a: AtomicInt) {
                a.load()
                a.store(newValue = 1)
                a.exchange(newValue = 2)
                a.compareAndSet(expectedValue = 2, newValue = 3)
                a.compareAndExchange(expectedValue = 3, newValue = 4)
                a.fetchAndAdd(delta = 1)
                a.addAndFetch(delta = 1)
                a.toString()
                a.incrementAndFetch()
                a.updateAndFetch { it + 1 }
                a.fetchAndIncrement()
                a.legacyStore(value = 9)
            }
            fun longCore(a: AtomicLong) {
                a.load()
                a.store(newValue = 1L)
                a.exchange(newValue = 2L)
                a.compareAndSet(expectedValue = 2L, newValue = 3L)
                a.compareAndExchange(expectedValue = 3L, newValue = 4L)
                a.fetchAndAdd(delta = 1L)
                a.addAndFetch(delta = 1L)
                a.toString()
                a.incrementAndFetch()
                a.updateAndFetch { it + 1L }
                a.fetchAndIncrement()
                a.legacyStore(value = 9L)
            }
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let package = ["kotlin", "concurrent", "atomics"].map(ctx.interner.intern)
        let members = ["load", "store", "exchange", "compareAndSet", "compareAndExchange", "fetchAndAdd", "addAndFetch", "toString"]
        let extensions = ["incrementAndFetch", "updateAndFetch", "fetchAndIncrement", "legacyStore"]
        for name in members + extensions {
            let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 2)
            for call in calls {
                let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
                let signature = try #require(sema.symbols.functionSignature(for: chosen))
                let receiver = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiver) else {
                    Issue.record("Expected concrete numeric atomic receiver")
                    continue
                }
                #expect(mode.matchesOrigin(of: chosen, in: ctx))
                if members.contains(name) {
                    #expect(sema.symbols.parentSymbol(for: chosen) == classType.classSymbol)
                } else {
                    let declarationName = name == "legacyStore" ? "store" : name
                    #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(declarationName)])
                }
            }
        }
    }

    @Test(arguments: ["Int", "Long"])
    func typeOnlyImportDoesNotAdmitPackageExtensions(kind: String) throws {
        let source = """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.Atomic\(kind)
            fun absent(a: Atomic\(kind)) = a.incrementAndFetch()
            """
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)],
            includeStdlib: true, allowDefaultStdlibLibrary: false)
    }

    @Test
    func noStdlibCoreBootstrapStillResolves() throws {
        _ = try semaContext(from: """
            @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
            import kotlin.concurrent.atomics.AtomicInt
            import kotlin.concurrent.atomics.AtomicLong
            fun intCore(a: AtomicInt): Int { a.store(1); return a.fetchAndAdd(2) }
            fun longCore(a: AtomicLong): Long { a.store(1L); return a.fetchAndAdd(2L) }
            """, includeStdlib: false)
    }
}
