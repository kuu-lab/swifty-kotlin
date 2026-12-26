import Testing
import RuntimeABI
@testable import CompilerCore
@testable import CompilerTestSupport

@Suite
struct SequenceNoneCallbackABIContractTests {
    @Test
    func bareSequenceNoneRetainsCallbackEnvironment() throws {
        let ctx = try kirContext(from: """
        fun direct(values: Sequence<Int>): Boolean = values.none { it > 9 }
        fun captured(values: Sequence<Int>, cutoff: Int): Boolean = values.none { it > cutoff }
        fun opaque(values: Sequence<Int>, predicate: (Int) -> Boolean): Boolean = values.none(predicate)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let abi = try #require(RuntimeABISpec.byName["kk_sequence_none"])
        #expect(abi.isThrowing)
        #expect(abi.parameters.last?.isThrownResult == true)
        for name in ["direct", "captured", "opaque"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            let calls = body.compactMap { instruction -> ([KIRExprID], Bool)? in
                guard case let .call(_, callee, arguments, _, canThrow, _, _, _) = instruction,
                      ctx.interner.resolve(callee) == abi.name
                else { return nil }
                return (arguments, canThrow)
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(call.1)
            try #require(call.0.count == abi.parameters.count - 1)
            if name == "captured" {
                #expect(!body.contains { instruction in
                    guard case let .constValue(result, .intLiteral(value)) = instruction else { return false }
                    return result == call.0[2] && value == 0
                })
            }
            if name == "opaque" {
                let extraction = body.compactMap { instruction -> (String, KIRExprID)? in
                    guard case let .call(_, callee, _, result?, _, _, _, _) = instruction else { return nil }
                    return (ctx.interner.resolve(callee), result)
                }
                #expect(extraction.contains { $0.0 == "kk_function_value_fn_ptr" && $0.1 == call.0[1] })
                #expect(extraction.contains { $0.0 == "kk_function_value_closure_raw" && $0.1 == call.0[2] })
            }
        }
    }

    @Test
    func sourceSelectedNoneKeepsOrdinaryDeclaration() throws {
        let ctx = try kirContext(from: """
        fun Sequence<Int>.none(predicate: (Int) -> Boolean): Boolean = predicate(7)
        fun ordinary(values: Sequence<Int>, predicate: (Int) -> Boolean): Boolean = values.none(predicate)
        """, includeStdlib: false)
        let module = try #require(ctx.kir)
        let selected = try findKIRFunction(named: "none", in: module, interner: ctx.interner)
        let body = try findKIRFunctionBody(named: "ordinary", in: module, interner: ctx.interner)
        #expect(body.contains {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == selected.symbol
        })
    }
}
