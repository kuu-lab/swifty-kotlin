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
            import kotlin.concurrent.atomics.AtomicReference
            import kotlin.concurrent.atomics.fetchAndUpdate
            import kotlin.concurrent.atomics.update
            import kotlin.concurrent.atomics.updateAndFetch as referenceAliasUpdate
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
            fun <T> referenceExtensions(a: AtomicReference<T>, replacement: T) {
                a.fetchAndUpdate { replacement }
                a.update { replacement }
                a.referenceAliasUpdate { replacement }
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
        let referenceOwner = try #require(sema.symbols.lookupNominal(
            fqName: package + [ctx.interner.intern("AtomicReference")]
        ))
        for (visibleName, declarationName) in [
            ("fetchAndUpdate", "fetchAndUpdate"),
            ("update", "update"),
            ("referenceAliasUpdate", "updateAndFetch"),
        ] {
            let calls = memberCallExprIDs(named: visibleName, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            let call = try #require(calls.count == 1 ? calls.first : nil)
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            #expect(mode.matchesOrigin(of: chosen, in: ctx))
            #expect(sema.symbols.symbol(chosen)?.fqName == package + [ctx.interner.intern(declarationName)])
            let signature = try #require(sema.symbols.functionSignature(for: chosen))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("Expected generic atomic reference extension")
                continue
            }
            #expect(receiverClass.classSymbol == referenceOwner)
        }
    }

    @Test(arguments: ["Int", "Long", "Reference"])
    func typeOnlyImportDoesNotAdmitPackageExtensions(kind: String) throws {
        if kind == "Reference" {
            let ctx = try semaContext(from: """
                @file:OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
                import kotlin.concurrent.atomics.AtomicReference
                fun missing(ref: AtomicReference<String>, transform: (String) -> String) {
                    ref.fetchAndUpdate(transform)
                    ref.update(transform)
                    ref.updateAndFetch(transform)
                }
                """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: false)
            #expect(ctx.errorDiagnostics.count == 3)
            #expect(ctx.errorDiagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-0024" })
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            for name in ["fetchAndUpdate", "update", "updateAndFetch"] {
                let calls = memberCallExprIDs(named: name, in: ast, interner: ctx.interner)
                    .filter { isUserSourceExpr($0, in: ctx) }
                #expect(calls.count == 1)
                #expect(calls.allSatisfy { sema.bindings.callBinding(for: $0) == nil })
            }
            return
        }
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
