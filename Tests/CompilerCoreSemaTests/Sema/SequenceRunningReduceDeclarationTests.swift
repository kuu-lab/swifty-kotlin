@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceRunningReduceDeclarationTests {
    @Test
    func declaredSequenceReducersPreserveTheWiderAccumulator() throws {
        let context = try kirContext(from: """
        fun widened(values: Sequence<Int>): Sequence<Number> =
            values.runningReduce(operation = { acc: Number, value: Int -> acc.toDouble() + value })
        fun indexed(values: Sequence<Int>?, operation: (Int, Number, Int) -> Number): Sequence<Number>? =
            values?.runningReduceIndexed(operation = operation)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let calls = allExprIDs(in: ast, path: context.inputPath(), ctx: context) { _, expression in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                return ["runningReduce", "runningReduceIndexed"].contains(context.interner.resolve(name))
            default:
                return false
            }
        }
        #expect(calls.count == 2)
        let sequence = try #require(context.symbol("kotlin.sequences.Sequence"))
        let number = try #require(context.symbol("kotlin.Number"))
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(nominalReceiver) = sema.types.kind(of: receiver) else {
                Issue.record("Expected declared Sequence receiver"); continue
            }
            #expect(nominalReceiver.classSymbol == sequence)
            #expect(signature.typeParameterSymbols.count == 2)
            #expect(binding.substitutedTypeArguments.count == 2)
            #expect(binding.substitutedTypeArguments.last == sema.types.intType)
            let accumulator = try #require(binding.substitutedTypeArguments.first)
            guard case let .classType(nominalAccumulator) = sema.types.kind(of: accumulator) else {
                Issue.record("Expected Number accumulator"); continue
            }
            #expect(nominalAccumulator.classSymbol == number)
            #expect(binding.parameterMapping == [0: 0])
        }
    }
}
