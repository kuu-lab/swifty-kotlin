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

}
#endif
