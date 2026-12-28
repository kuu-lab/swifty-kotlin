@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CoroutineCapturePrefixTests {

    enum ParameterLayout: CaseIterable, Sendable {
        case receiverFirst
        case captureFirst
        case implicitReceiver
    }

    @Test(arguments: [false, true])
    func launcherArgumentStoresPreserveSlotOffsetAndOrder(produce: Bool) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let type = TypeSystem().intType
        let suspendSymbol = SymbolID(rawValue: 410)
        let parameters = (0..<(produce ? 3 : 2)).map {
            KIRParameter(symbol: SymbolID(rawValue: Int32(420 + $0)), type: type)
        }
        let suspendFunction = KIRFunction(
            symbol: suspendSymbol, name: interner.intern("capturedBody"),
            params: parameters, returnType: type,
            body: [.returnValue(arena.appendExpr(.symbolRef(parameters[1].symbol), type: type))],
            isSuspend: true, isInline: false
        )
        let first = arena.appendExpr(.intLiteral(41), type: type)
        let second = arena.appendExpr(.intLiteral(82), type: type)
        let block = arena.appendExpr(.symbolRef(suspendSymbol), type: type)
        let result = arena.appendTemporary(type: type)
        let caller = KIRFunction(
            symbol: SymbolID(rawValue: 411), name: interner.intern("main"),
            params: [], returnType: type,
            body: [
                .constValue(result: block, value: .symbolRef(suspendSymbol)),
                .call(callee: interner.intern(produce ? "produce" : "launch"),
                      arguments: [block, first, second], result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        let callerID = arena.appendDecl(.function(caller))
        let suspendID = arena.appendDecl(.function(suspendFunction))
        let module = KIRModule(
            files: [KIRFile(fileID: FileID(rawValue: 0), decls: [callerID, suspendID])],
            arena: arena
        )
        let ctx = try runLowering(module: module, interner: interner, moduleName: "LauncherArgumentOrder")
        #expect(ctx.errorDiagnostics.isEmpty)
        let lowered = try #require(arena.decl(callerID)?.function)
        let setArg = interner.intern("kk_coroutine_launcher_arg_set")
        let stores = lowered.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                  name == setArg else { return nil }
            return arguments
        }
        try #require(stores.count == 2)
        try #require(stores.allSatisfy { $0.count == 3 })
        #expect(stores.map { $0[2] } == [first, second])
        #expect(stores[0][0] == stores[1][0])
        #expect(arena.expr(stores[0][1]) == .intLiteral(produce ? 1 : 0))
        #expect(arena.expr(stores[1][1]) == .intLiteral(produce ? 2 : 1))
        let launchCallee = interner.intern(produce ? "kk_kxmini_produce_with_cont" : "kk_kxmini_launch_with_cont")
        let launch = try #require(lowered.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(_, name, arguments, _, _, _, _, _) = instruction,
                  name == launchCallee else { return nil }
            return arguments
        }.first)
        #expect(launch.count == 2)
        #expect(launch.last == stores[0][0])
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

    @Test(arguments: [0, 2])
    func closureWrapperKeepsCaptureTypesAndValueParameterOrder(captureCount: Int) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let lambdaSymbol = SymbolID(rawValue: 2)
        let lambdaName = interner.intern("kk_lambda_7")
        let captures = Array([
            KIRParameter(symbol: SymbolID(rawValue: -2_000_007), type: types.intType),
            KIRParameter(symbol: SymbolID(rawValue: -2_000_008), type: types.stringType),
        ].prefix(captureCount))
        let values = [
            KIRParameter(symbol: SymbolID(rawValue: -1_000_007), type: types.intType),
            KIRParameter(symbol: SymbolID(rawValue: -1_000_008), type: types.longType),
        ]
        let params = captures + values
        let lambdaValue = arena.appendExpr(.symbolRef(values[0].symbol), type: types.intType)
        let lambda = KIRFunction(
            symbol: lambdaSymbol, name: lambdaName, params: params, returnType: types.intType,
            body: [.returnValue(lambdaValue)], isSuspend: false, isInline: false
        )
        let captureArgs = captures.map { parameter in
            let value: KIRExprKind = parameter.type == types.stringType
                ? .stringLiteral(interner.intern("captured")) : .intLiteral(42)
            return arena.appendExpr(value, type: parameter.type)
        }
        let valueArgs = values.map { arena.appendExpr(.intLiteral(7), type: $0.type) }
        let result = arena.appendTemporary(type: types.intType)
        let main = KIRFunction(
            symbol: SymbolID(rawValue: 1), name: interner.intern("main"), params: [], returnType: types.intType,
            body: [
                .call(symbol: lambdaSymbol, callee: lambdaName, arguments: captureArgs + valueArgs,
                      result: result, canThrow: false),
                .returnValue(result),
            ],
            isSuspend: false, isInline: false
        )
        _ = arena.appendDecl(.function(main))
        _ = arena.appendDecl(.function(lambda))
        let module = KIRModule(files: [], arena: arena)
        let ctx = makeKIRContext(interner: interner, sema: makeSemaModule(types: types).ctx)
        let pass = LambdaClosureConversionPass()
        #expect(pass.shouldRun(module: module, ctx: ctx) == (captureCount > 0))
        try pass.run(module: module, ctx: ctx)
        let wrappers = findAllKIRFunctions(in: module).filter { $0.symbol != main.symbol && $0.symbol != lambdaSymbol }
        guard captureCount > 0 else {
            #expect(wrappers.isEmpty)
            #expect(arena.function(for: main.symbol)?.body == main.body)
            return
        }
        #expect(wrappers.count == 1)
        let wrapper = try #require(wrappers.first)
        #expect(wrapper.params.dropFirst().map(\.symbol) == values.map(\.symbol))
        #expect(wrapper.params.dropFirst().map(\.type) == values.map(\.type))
        let environment = try #require(wrapper.params.first)
        let loadedTypes = wrapper.body.compactMap { instruction -> TypeID? in
            guard case let .call(_, _, args, result?, _, _, _, _) = instruction,
                  args.count == 2, arena.expr(args[0]) == .symbolRef(environment.symbol),
                  case .intLiteral(_)? = arena.expr(args[1]) else { return nil }
            return arena.exprType(result)
        }
        #expect(loadedTypes == captures.map(\.type))
        let forwarded = try #require(wrapper.body.compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, _, arguments, _, _, _, _, _) = instruction,
                  symbol == lambdaSymbol else { return nil }
            return arguments
        }.first)
        #expect(forwarded.count == params.count)
        #expect(forwarded.suffix(values.count).map { arena.expr($0) }
                == values.map { Optional(KIRExprKind.symbolRef($0.symbol)) })
    }

}
#endif
