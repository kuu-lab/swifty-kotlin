@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CoroutineCapturePrefixTests {

    @Test(arguments: [(false, 0), (false, 1), (false, 3), (true, 1), (true, 3)])
    func thunkBodyPreservesReceiverSlotParameterTypesAndArenaOrder(sequence: Bool, parameterCount: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let contType = types.nullableAnyType
        let parameterTypes = [types.intType, types.booleanType, types.longType]
        let params = (0..<parameterCount).map { index in
            KIRParameter(symbol: SymbolID(rawValue: Int32(20 + index)), type: parameterTypes[index])
        }
        let function = KIRFunction(symbol: SymbolID(rawValue: 10), name: interner.intern("body"),
                                   params: params, returnType: types.unitType,
                                   body: [.returnUnit], isSuspend: true, isInline: false)
        let module = KIRModule(files: [], arena: arena)
        let target = (name: interner.intern("loweredBody"), symbol: SymbolID(rawValue: 11))
        let contSymbol = SymbolID(rawValue: 12)
        let getter = LoweringTestRuntime.callee("coroutine_launcher_arg_get", interner: interner)
        let sentinel = arena.appendExpr(.intLiteral(99), type: types.intType)
        let pass = CoroutineLoweringPass()
        let body = sequence
            ? pass.buildSequenceBuilderReceiverThunkBody(
                suspendFunction: function, loweredTarget: target, thunkContParamSymbol: contSymbol,
                module: module, intType: types.intType, contType: contType, launcherArgGetCallee: getter
            )
            : pass.buildLauncherThunkBody(
                suspendFunction: function, loweredTarget: target, thunkContParamSymbol: contSymbol,
                module: module, intType: types.intType, contType: contType, launcherArgGetCallee: getter
            )
        let count = sequence ? 1 : parameterCount
        let calls = kirCalls(in: body)
        try #require(calls.count == count + 1 && body.count == count + 2)
        let targetCall = try #require(calls.last)
        let continuation = try #require(targetCall.arguments.last)
        #expect(continuation.rawValue == sentinel.rawValue + 1)
        #expect(arena.expr(continuation) == .symbolRef(contSymbol) && arena.exprType(continuation) == contType)
        let getters = calls.dropLast()
        var argumentResults: [KIRExprID] = []
        for (index, call) in getters.enumerated() {
            try #require(call.arguments.count == 2)
            let slot = call.arguments[1], result = try #require(call.result)
            #expect(call.callee == getter && call.arguments[0] == continuation && !call.canThrow)
            #expect(slot.rawValue == continuation.rawValue + Int32(2 * index + 1))
            #expect(result.rawValue == slot.rawValue + 1 && arena.exprType(result) == parameterTypes[index])
            #expect(arena.expr(slot) == .intLiteral(Int64(index + (sequence ? 1 : 0))))
            #expect(arena.exprType(slot) == types.intType)
            argumentResults.append(result)
        }
        #expect(targetCall.symbol == target.symbol && targetCall.callee == target.name && targetCall.canThrow)
        #expect(targetCall.arguments == argumentResults + [continuation])
        let result = try #require(targetCall.result)
        #expect(result.rawValue == continuation.rawValue + Int32(2 * count + 1))
        #expect(arena.exprType(result) == contType && body.last == .returnValue(result))
    }

    enum ParameterLayout: CaseIterable, Sendable {
        case receiverFirst
        case captureFirst
        case implicitReceiver
    }

    @Test(arguments: ["kk_coroutine_scope_async", "kk_test_run_blocking"], ParameterLayout.allCases)
    func launcherScopeSlotFollowsParameterLayout(callee: String, layout: ParameterLayout) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let type = TypeSystem().intType
        let suspendSymbol = SymbolID(rawValue: 400)
        let captureParam = KIRParameter(symbol: SymbolID(rawValue: -2_000_512), type: type)
        let receiverParam = KIRParameter(symbol: SymbolID(rawValue: -1_000_512), type: type)
        let parameters = switch layout {
        case .receiverFirst: [receiverParam, captureParam]
        case .captureFirst: [captureParam, receiverParam]
        case .implicitReceiver: [captureParam]
        }
        let suspendFunction = KIRFunction(
            symbol: suspendSymbol,
            name: interner.intern("kk_lambda_2"),
            params: parameters,
            returnType: type,
            body: [.returnValue(arena.appendExpr(.symbolRef(captureParam.symbol), type: type))],
            isSuspend: true,
            isInline: false
        )
        if layout == .receiverFirst {
            arena.receiverFirstLauncherLambdaSymbols.insert(suspendSymbol)
        }
        let zero = arena.appendExpr(.intLiteral(0), type: type)
        let capture = arena.appendExpr(.intLiteral(42), type: type)
        let block = arena.appendExpr(.symbolRef(suspendSymbol), type: type)
        let result = arena.appendTemporary(type: type)
        let prefix = callee == "kk_test_run_blocking" ? [zero, zero] : [zero, zero, zero]
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 401),
            name: interner.intern("main"),
            params: [],
            returnType: type,
            body: [
                .constValue(result: block, value: .symbolRef(suspendSymbol)),
                .call(callee: interner.intern(callee), arguments: prefix + [block, capture], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let callerID = arena.appendDecl(.function(caller))
        let suspendID = arena.appendDecl(.function(suspendFunction))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID, suspendID])],
            arena: arena
        )

        let ctx = try runLowering(module: module, interner: interner, moduleName: "CoroutineCapturePrefix")
        #expect(ctx.errorDiagnostics.isEmpty)
        let loweredCaller = try #require(arena.decl(callerID)?.function)
        let continuationCallee = interner.intern(callee + "_with_cont")
        let continuationCall = try #require(loweredCaller.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                  name == continuationCallee
            else { return nil }
            return arguments
        }.first)
        let scopeSlot = try #require(continuationCall.last)
        #expect(arena.expr(scopeSlot) == .intLiteral(layout == .receiverFirst ? 0 : 1))

        let setArgument = interner.intern("kk_coroutine_launcher_arg_set")
        let captureSlots = loweredCaller.body.compactMap { instruction -> KIRExprID? in
            guard case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                  name == setArgument, arguments[2] == capture
            else { return nil }
            return arguments[1]
        }
        let captureSlot = try #require(captureSlots.first)
        #expect(captureSlots.count == 1)
        #expect(arena.expr(captureSlot) == .intLiteral(layout == .receiverFirst ? 1 : 0))
    }
}

#if canImport(Testing)
@Suite
struct LambdaClosureCapturePrefixTests {

    @Test(arguments: [true, false])
    func callSiteArityIsIndexedBySymbolOrLambdaName(symbolCall: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let lambdaSymbol = SymbolID(rawValue: 2)
        let lambdaName = interner.intern("kk_lambda_7")
        let captureSymbol = SymbolID(rawValue: -2_000_007)
        let valueSymbol = SymbolID(rawValue: -1_000_007)
        let lambdaValue = arena.appendExpr(.symbolRef(valueSymbol), type: types.intType)
        let lambda = KIRFunction(
            symbol: lambdaSymbol,
            name: lambdaName,
            params: [
                KIRParameter(symbol: captureSymbol, type: types.intType),
                KIRParameter(symbol: valueSymbol, type: types.intType),
            ],
            returnType: types.intType,
            body: [.returnValue(lambdaValue)],
            isSuspend: false,
            isInline: false
        )
        let result = arena.appendExpr(.temporary(0), type: types.intType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 1),
            name: interner.intern("main"),
            params: [],
            returnType: types.intType,
            body: [
                .call(
                    symbol: symbolCall ? lambdaSymbol : nil,
                    callee: symbolCall ? interner.intern("different_name") : lambdaName,
                    arguments: [
                        arena.appendExpr(.intLiteral(40), type: types.intType),
                        arena.appendExpr(.intLiteral(2), type: types.intType),
                    ],
                    result: result,
                    canThrow: false
                ),
                .returnValue(result),
            ],
            isSuspend: false,
            isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        let lambdaID = arena.appendDecl(.function(lambda))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, lambdaID])],
            arena: arena
        )
        let ctx = makeKIRContext(moduleName: "ClosureCaptureCallSiteIndex", interner: interner)

        #expect(LambdaClosureConversionPass().shouldRun(module: module, ctx: ctx))
    }
}
#endif
