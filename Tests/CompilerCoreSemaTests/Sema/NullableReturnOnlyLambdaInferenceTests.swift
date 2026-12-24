@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NullableReturnOnlyLambdaInferenceTests {
    @Test
    func nullSeedDoesNotFixTheTypeInferredFromTheLambdaResult() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun selected(values: List<String>): String? {
                val resolved = values.selectOr(null) { it }
                return resolved
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["selectOr"]
                && binding.substitutedTypeArguments == [sema.types.stringType, sema.types.stringType]
        })
    }

    @Test
    func aConcreteSeedStillConstrainsTheLambdaResult() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun rejected(values: List<String>) {
                values.selectOr(3) { it }
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func preservesNullOnlyAndNonReturningCallbacksWithNullableExpectations() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun stopSearch(): Nothing { while (true) {} }
            fun onlyNull(values: List<String>): Nothing? =
                values.selectOr(null) { null }
            fun callbackNeverReturns(values: List<String>): Nothing? =
                values.selectOr(null) { stopSearch() }
            fun contextWidening(values: List<String>): CharSequence? =
                values.selectOr(null) { it }
            fun withTypedNullResult(values: List<String>): String? =
                values.selectOr(null) { null }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["selectOr"]
        }.count == 4)
    }

    @Test
    func keepsOrdinaryContextForAnAccumulatorUsedAsAnInput() throws {
        let ctx = try semaContext(from: """
            fun <T, R> List<T>.accumulate(initial: R, update: (R, T) -> R): R =
                update(initial, this[0])
            fun sum(items: List<Int>): Int? =
                items.accumulate(null) { current, item -> (current ?: 0) + item }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["accumulate"]
                && binding.substitutedTypeArguments.last == sema.types.makeNullable(sema.types.intType)
        })
    }
}
