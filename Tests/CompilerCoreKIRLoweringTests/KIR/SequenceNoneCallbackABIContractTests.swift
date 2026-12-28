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

    @Test(arguments: [0, 1], ["opaque", "primitive", "reference"])
    func generateSequenceCallbackKeepsOriginalAndAdaptedPointerShapes(arity: Int, route: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let interner = fixture.interner
        let returnType = route == "primitive" ? fixture.types.intType : fixture.types.anyType
        let functionType = fixture.types.make(.functionType(FunctionType(
            params: Array(repeating: fixture.types.anyType, count: arity),
            returnType: returnType, isSuspend: false, nullability: .nonNull
        )))
        let source = appendTypedExpr(.nameRef(interner.intern("next"), makeRange()), type: functionType, fixture: fixture)
        let callable = fixture.kirArena.appendTemporary(type: functionType)
        let environment = fixture.kirArena.appendTemporary(type: fixture.types.intType)
        let target = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["probe", "next"])
        if route != "opaque" {
            fixture.driver.ctx.registerCallableValue(
                callable, symbol: target, callee: interner.intern("next"),
                captureArguments: arity == 0 ? [] : [environment], hasClosureParam: true
            )
        }
        var instructions: [KIRInstruction] = []
        let expanded = fixture.driver.callLowerer.expandGenerateSequenceNextFunction(
            loweredArgID: callable, argExprID: source, valueParameterCount: arity,
            sema: fixture.sema, arena: fixture.kirArena, interner: interner,
            instructions: &instructions
        )
        guard case let .symbolRef(pointer)? = fixture.kirArena.expr(expanded.fnPtr) else {
            Issue.record("Expected a callable pointer")
            return
        }
        if route == "opaque" {
            #expect(expanded.closureRaw == callable)
            #expect(instructions == [.constValue(result: expanded.fnPtr, value: .symbolRef(pointer))])
            let adapter = try #require(fixture.kirArena.function(for: pointer))
            #expect(adapter.params.count == arity + 1)
            let invoke = try #require(kirCalls(in: adapter.body).first)
            #expect(invoke.callee == KIRRuntimeFunction.functionInvoke(arity: arity).name(in: interner))
            #expect(invoke.arguments.count == arity + 1)
            #expect(invoke.canThrow)
            #expect(invoke.thrownResult != nil)
            return
        }
        if arity == 0 {
            #expect(fixture.kirArena.expr(expanded.closureRaw) == .intLiteral(0))
        } else {
            #expect(expanded.closureRaw == environment)
        }
        guard case let .constValue(_, value) = try #require(instructions.first) else {
            Issue.record("Expected the original callable reference before any adapter")
            return
        }
        #expect(value == .symbolRef(target))
        if route == "reference" {
            #expect(pointer == target)
        } else {
            #expect(pointer != target)
            let adapter = try #require(fixture.kirArena.function(for: pointer))
            #expect(adapter.params.count == arity + 1)
            let calls = kirCalls(in: adapter.body)
            let original = try #require(calls.first)
            #expect(original.symbol == target)
            #expect(original.arguments.count == arity + 1)
            let boxed = try #require(calls.last)
            let expectedBox = try #require(BoxingCalleeTable(interner: interner).boxCallee(
                for: .primitive(.int, .nonNull), requireNonNull: false
            ))
            #expect(boxed.callee == expectedBox)
            let originalResult = try #require(original.result)
            let boxedResult = try #require(boxed.result)
            #expect(boxed.arguments == [originalResult])
            #expect(adapter.body.contains(.returnValue(boxedResult)))
        }
    }
}
