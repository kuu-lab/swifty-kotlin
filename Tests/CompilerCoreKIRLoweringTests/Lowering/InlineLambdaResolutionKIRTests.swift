#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineLambdaResolutionKIRTests {
    @Test
    func functionCreateProducerBindsItsCaptureArgument() throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 1)
        let lambdaRef = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let capture = arena.appendExpr(.intLiteral(7), type: types.intType)
        let callable = arena.appendTemporary(type: types.anyType)
        let body: [KIRInstruction] = [
            .call(
                callee: interner.intern("kk_function_create_1"),
                arguments: [lambdaRef, capture],
                result: callable,
                canThrow: false
            ),
        ]
        let lambda = KIRFunction(
            symbol: symbol,
            name: interner.intern("$captured"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let pass = InlineLoweringPass()
        let decision = pass.resolveLambdaFunction(
            argExpr: callable,
            arena: arena,
            allFunctionsBySymbol: [symbol: lambda],
            callerBodyIndex: InlineCallerBodyIndex(body: body),
            ctx: makeKIRContext(moduleName: "InlineLambdaCapture", interner: interner)
        )
        #expect(decision?.symbol == symbol)
        #expect(pass.lambdaCaptureArgsByExpr[callable] == [capture])
    }

    @Test
    func multiplyDefinedCallableRemainsDynamic() {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let symbol = SymbolID(rawValue: 2)
        let lambdaRef = arena.appendExpr(.symbolRef(symbol), type: types.anyType)
        let callable = arena.appendTemporary(type: types.anyType)
        let body: [KIRInstruction] = [
            .call(
                callee: interner.intern("kk_function_create_1"),
                arguments: [lambdaRef],
                result: callable,
                canThrow: false
            ),
            .call(
                callee: interner.intern("kk_function_create_1"),
                arguments: [lambdaRef],
                result: callable,
                canThrow: false
            ),
        ]
        let lambda = KIRFunction(
            symbol: symbol,
            name: interner.intern("$rebound"),
            params: [],
            returnType: types.unitType,
            body: [.returnUnit],
            isSuspend: false,
            isInline: false
        )
        let pass = InlineLoweringPass()
        let decision = pass.resolveLambdaFunction(
            argExpr: callable,
            arena: arena,
            allFunctionsBySymbol: [symbol: lambda],
            callerBodyIndex: InlineCallerBodyIndex(body: body),
            ctx: makeKIRContext(moduleName: "InlineLambdaDynamic", interner: interner)
        )
        #expect(decision == nil)
        #expect(pass.lambdaCaptureArgsByExpr[callable] == nil)
    }

    @Test
    func tailrecReboundParameterKeepsDynamicInvokeInKIR() throws {
        let ctx = try loweringContext(
            from: """
            tailrec fun rebind(n: Int, callback: (Int) -> Int): Int {
                if (n == 0) return callback(n)
                return rebind(n - 1) { value -> callback(value + 1) }
            }

            fun main(): Int = rebind(2) { it }
            """,
            moduleName: "KUU3222TailrecRebind",
            includeStdlib: false
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "rebind", in: module, interner: ctx.interner)
        let callees = extractCallees(from: body, interner: ctx.interner)
        #expect(callees.contains { $0.hasPrefix("kk_function_invoke") }, "\(callees)")
    }
}
#endif
