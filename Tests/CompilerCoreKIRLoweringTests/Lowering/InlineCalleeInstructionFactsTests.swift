#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineCalleeInstructionFactsTests {
    @Test
    func scansConditionalAndLabeledReturnsFromKIR() throws {
        let context = try kirContext(from: """
        inline fun use(block: () -> Int): Int = block()
        fun choose(flag: Boolean): Int {
            return use chooser@{
                var localResult = 0
                if (flag) {
                    localResult = 11
                    return@chooser localResult
                } else {
                    localResult = 12
                }
                if (localResult == 12) return@chooser 13
                localResult
            }
        }
        """, includeStdlib: false)
        let module = try #require(context.kir)
        let lambdas = try findKIRLambdaFunctions(in: context)
        let lambda = try #require(lambdas.first { function in
            function.body.contains { if case .jumpIfEqual = $0 { return true }; return false }
        })
        let facts = InlineCalleeFacts(function: lambda, sema: context.sema)
        #expect(lambda.body.contains { if case .jumpIfEqual = $0 { return true }; return false })
        #expect(lambda.body.contains { if case .label = $0 { return true }; return false })
        #expect(facts.inlineReturnCount == 3)
        #expect(facts.hasValueReturn)
        #expect(!facts.mergeSlotExprs.isEmpty)
        #expect(findAllKIRFunctions(in: module).contains { $0.symbol == lambda.symbol })
    }

    @Test
    func countsMergeWritesAndOwnFunctionNonLocalReturnsInLean() {
        let interner = StringInterner()
        let types = TypeSystem()
        let functionSymbol = SymbolID(rawValue: 40)
        let otherFunction = SymbolID(rawValue: 41)
        let mergeSlot = KIRExprID(rawValue: 20)
        let lhs = KIRExprID(rawValue: 21)
        let rhs = KIRExprID(rawValue: 22)
        let function = KIRFunction(
            symbol: functionSymbol,
            name: interner.intern("facts"),
            params: [],
            returnType: types.intType,
            body: [
                .copy(from: lhs, to: mergeSlot),
                .call(callee: interner.intern("call"), arguments: [], result: mergeSlot, canThrow: false),
                .virtualCall(
                    callee: interner.intern("virtualCall"), receiver: lhs, arguments: [],
                    result: mergeSlot, canThrow: false, dispatch: .vtable(slot: 0)
                ),
                .binary(op: .add, lhs: lhs, rhs: rhs, result: mergeSlot),
                .unary(op: .unaryMinus, operand: lhs, result: mergeSlot),
                .constValue(result: mergeSlot, value: .intLiteral(1)),
                .nullAssert(operand: lhs, result: mergeSlot),
                .loadGlobal(result: mergeSlot, symbol: otherFunction),
                .jumpIfEqual(lhs: lhs, rhs: rhs, target: 7),
                .returnValue(lhs),
                .label(7),
                .nonLocalReturn(lhs, target: .function(functionSymbol)),
                .nonLocalReturn(rhs, target: .function(otherFunction)),
                .returnIfEqual(lhs: lhs, rhs: rhs),
                .returnUnit,
            ],
            isSuspend: false,
            isInline: false
        )
        let facts = InlineCalleeFacts(function: function, sema: nil)
        #expect(facts.mergeSlotExprs == [mergeSlot])
        #expect(facts.inlineReturnCount == 3)
        #expect(facts.hasValueReturn)
        #expect(facts.hasReturnIfEqual)
        #expect(facts.bodyOwnsNonLocalReturn)
        #expect(facts.bodyLabelIDs == [7])
    }
}
#endif
