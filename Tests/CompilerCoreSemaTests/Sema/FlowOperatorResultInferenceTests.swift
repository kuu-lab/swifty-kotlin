#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FlowOperatorResultInferenceTests {
    @Test
    func bindsBundledOperatorsUsingTransformResult() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.ExperimentalCoroutinesApi
        import kotlinx.coroutines.flow.*

        fun convert(value: Int): String = "converted"

        @OptIn(ExperimentalCoroutinesApi::class)
        fun result(
            source: Flow<Int>,
            mapper: suspend (Int) -> String,
            flatten: suspend (Int) -> Flow<String>
        ) {
            val fromLambda: Flow<String> = source.map { convert(it) }
            val fromReference: Flow<String> = source.map(::convert)
            val fromValue: Flow<String> = source.map(transform = mapper)
            val flattened: Flow<String> = source.flatMapConcat(transform = flatten)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: false)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .memberCall(_, name, _, _, _) = expr else { return false }
            return ["map", "flatMapConcat"].contains(ctx.interner.resolve(name))
        }
        #expect(calls.count == 4)
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            #expect(binding.substitutedTypeArguments == [sema.types.intType, sema.types.stringType])
            #expect(binding.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let callback = try #require(signature.parameterTypes.first)
            if case let .functionType(function) = sema.types.kind(of: callback) {
                #expect(function.isSuspend)
            } else {
                Issue.record("Expected a suspend function parameter")
            }
        }
    }
}
#endif
