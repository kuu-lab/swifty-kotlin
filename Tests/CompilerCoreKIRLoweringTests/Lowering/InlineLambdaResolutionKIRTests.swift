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
    func wireEncodingKeepsUTF8ProducerOrderAndSignedIdentifiers() throws {
        typealias Planner = LeanInlineLambdaResolutionPlanner
        let first = SymbolID(rawValue: Int32.min)
        let second = SymbolID(rawValue: -1)
        let missing = SymbolID(rawValue: Int32.max)
        let capture = KIRExprID(rawValue: Int32.min)
        let symbols: Set<SymbolID> = [first, second]
        let producers: [Planner.ProducerCallSite] = [
            .init(calleeName: "", argumentSymbol: nil, captureArgument: nil),
            .init(calleeName: "非factory🚀", argumentSymbol: first, captureArgument: nil),
            .init(calleeName: "kk_function_create_é\u{0}🚀", argumentSymbol: second, captureArgument: capture),
            .init(calleeName: "kk_suspend_function_create", argumentSymbol: first, captureArgument: nil),
        ]
        let fallback = try #require(Planner.resolve(
            producerCount: 1, directSymbol: missing, functionSymbols: symbols, producers: producers
        ))
        #expect(fallback.symbol == second)
        #expect(fallback.captureArgument == capture)

        let direct = try #require(Planner.resolve(
            producerCount: 1, directSymbol: first, functionSymbols: symbols, producers: producers
        ))
        #expect(direct.symbol == first)
        #expect(direct.captureArgument == nil)
        #expect(Planner.resolve(
            producerCount: 2, directSymbol: first, functionSymbols: symbols, producers: producers
        ) == nil)
        #expect(Planner.resolve(
            producerCount: 0, directSymbol: nil, functionSymbols: [], producers: []
        ) == nil)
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

    @Test(arguments: [false, true])
    func splicesCapturedLambdaWithExplicitValueArgument(usesParameterSymbol: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let callbackType = types.make(.functionType(FunctionType(params: [types.intType], returnType: types.intType)))
        let callback = SymbolID(rawValue: 11)
        let block = SymbolID(rawValue: 12)
        let captureParam = SymbolID(rawValue: 13)
        let valueParam = SymbolID(rawValue: 14)
        let callbackExpr = arena.appendExpr(.symbolRef(callback), type: callbackType)
        let blockExpr = arena.appendExpr(.symbolRef(block), type: callbackType)
        let capture = arena.appendExpr(.intLiteral(7), type: types.intType)
        let value = arena.appendExpr(.intLiteral(31), type: types.intType)
        let captureRef = arena.appendExpr(.symbolRef(captureParam), type: types.intType)
        let valueRef = arena.appendExpr(.symbolRef(valueParam), type: types.intType)
        let sum = arena.appendTemporary(type: types.intType)
        let result = arena.appendTemporary(type: types.intType)
        let invoke = LoweringTestRuntime.callee("function_invoke", interner: interner)
        let lambda = KIRFunction(
            symbol: callback, name: interner.intern("callback"),
            params: [
                KIRParameter(symbol: captureParam, type: types.intType),
                KIRParameter(symbol: valueParam, type: types.intType),
            ],
            returnType: types.intType,
            body: [
                .constValue(result: captureRef, value: .symbolRef(captureParam)),
                .constValue(result: valueRef, value: .symbolRef(valueParam)),
                .binary(op: .add, lhs: captureRef, rhs: valueRef, result: sum),
                .returnValue(sum),
            ], isSuspend: false, isInline: false
        )
        let target = KIRFunction(
            symbol: SymbolID(rawValue: 15), name: interner.intern("apply"),
            params: [KIRParameter(symbol: block, type: callbackType)],
            returnType: types.intType,
            body: [
                .constValue(result: blockExpr, value: .symbolRef(block)),
                .call(symbol: usesParameterSymbol ? block : nil, callee: invoke,
                      arguments: [blockExpr, value], result: result, canThrow: false),
                .returnValue(result),
            ], isSuspend: false, isInline: true
        )
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(moduleName: "InlineSpliceCapturedArguments", interner: interner)
        let pass = InlineLoweringPass()
        pass.functionInvokeCallees = [invoke]
        pass.lambdaCaptureArgsByExpr[callbackExpr] = [capture]
        var facts = InlineCalleeFacts(function: target, sema: nil)
        facts.lambdaParamSymbols = [block]
        var labels = InlineLabelAllocator(callerBody: [])
        let expansion = try #require(pass.expandInlineCall(
            inlineTarget: target, arguments: [callbackExpr], resultType: types.intType,
            allFunctionsBySymbol: [callback: lambda], module: module, ctx: ctx,
            callerBodyIndex: InlineCallerBodyIndex(body: []), calleeFacts: facts, labels: &labels
        ))
        let clonedSum = try #require(expansion.instructions.compactMap { instruction -> KIRExprID? in
            guard case let .binary(.add, lhs, rhs, output) = instruction,
                  lhs == capture, rhs == value else { return nil }
            return output
        }.first)
        #expect(clonedSum != sum)
        #expect(expansion.returnedExpr == clonedSum)
        #expect(!expansion.instructions.contains { instruction in
            if case let .call(_, callee, _, _, _, _, _, _) = instruction { return callee == invoke }
            return false
        })
    }

}
#endif
