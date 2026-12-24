@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListRunningReduceGenericDeclarationTests {
    @Test
    func declaredListReducersSeparateTheAccumulatorFromTheElement() throws {
        let context = try kirContext(from: """
        import kotlin.collections.runningReduce as reduceWithHistory
        import kotlin.collections.runningReduceIndexed as reduceIndexedWithHistory

        fun widened(values: List<Int>): List<Number> =
            values.reduceWithHistory { acc: Number, value: Int -> acc.toDouble() + value }

        fun direct(values: List<Int>): List<Number> =
            values.runningReduce(operation = { acc: Number, value: Int -> acc.toDouble() + value })

        fun indexed(values: List<Int>, operation: (Int, Number, Int) -> Number): List<Number> =
            values.reduceIndexedWithHistory(operation = operation)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ["reduceWithHistory", "reduceIndexedWithHistory", "runningReduce"].contains(context.interner.resolve(name))
        }
        #expect(calls.count == 3)
        let list = try #require(context.symbol("kotlin.collections.List"))
        let number = try #require(context.symbol("kotlin.Number"))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the declared List receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == list)
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
            let accumulator = try #require(binding.substitutedTypeArguments.first)
            guard case let .classType(nominalAccumulator) = sema.types.kind(of: accumulator) else {
                Issue.record("Expected the widened Number accumulator"); continue
            }
            #expect(nominalAccumulator.classSymbol == number)
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}
