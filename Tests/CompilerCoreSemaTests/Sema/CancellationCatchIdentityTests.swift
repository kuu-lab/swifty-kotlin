@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CancellationCatchIdentityTests {
    @Test
    func onlyCanonicalAndSyntheticBootstrapClassesOwnCancellationCatch() throws {
        let ctx = try semaContext(from: "package shadow\nclass CancellationException", includeStdlib: false)
        let sema = try #require(ctx.sema)
        let known = KnownCompilerNames(interner: ctx.interner)
        for name in ["shadow.CancellationException",
                     "kotlin.coroutines.cancellation.CancellationException",
                     "CancellationException"] {
            let id = try #require(ctx.symbol(name))
            let symbol = try #require(sema.symbols.symbol(id))
            let isCancellation = known.isCancellationExceptionSymbol(symbol)
            #expect(isCancellation == (name != "shadow.CancellationException"))
        }
    }

    @Test
    func importedCancellationAliasesBindToTheSameCanonicalCatchClass() throws {
        let ctx = try semaContext(from: """
        package shadow
        class CancellationException : kotlin.Exception()
        typealias LocalAlias = kotlin.coroutines.cancellation.CancellationException
        typealias CoroutineAlias = kotlinx.coroutines.CancellationException
        fun route() {
            try { throw IllegalStateException() }
            catch (_: shadow.CancellationException) {}
            catch (_: LocalAlias) {}
            catch (_: CoroutineAlias) {}
        }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let known = KnownCompilerNames(interner: ctx.interner)
        let canonical = try #require(ctx.symbol("kotlin.coroutines.cancellation.CancellationException"))
        let shadow = try #require(ctx.symbol("shadow.CancellationException"))
        let bound = sema.bindings.catchClauseBindings.values.compactMap { binding -> SymbolID? in
            guard case let .classType(c) = sema.types.kind(of: binding.parameterType) else { return nil }
            return c.classSymbol
        }
        #expect(bound.filter { $0 == canonical }.count == 2)
        #expect(bound.filter { $0 == shadow }.count == 1)
        for id in Set(bound) {
            let symbol = try #require(sema.symbols.symbol(id))
            let isCancellation = known.isCancellationExceptionSymbol(symbol)
            #expect(isCancellation == (id == canonical))
        }
    }
}
