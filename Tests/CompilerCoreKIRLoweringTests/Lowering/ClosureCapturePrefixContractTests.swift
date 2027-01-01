@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CoroutineCapturePrefixTests {

    @Test(arguments: [(false, 0), (false, 1), (false, 3), (true, 1), (true, 3)])
    func thunkBodyPreservesReceiverSlotParameterTypesAndCallOrder(sequence: Bool, parameterCount: Int) throws {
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
        #expect(arena.expr(continuation) == .symbolRef(contSymbol) && arena.exprType(continuation) == contType)
        let getters = calls.dropLast()
        var argumentResults: [KIRExprID] = []
        for (index, call) in getters.enumerated() {
            try #require(call.arguments.count == 2)
            let slot = call.arguments[1], result = try #require(call.result)
            #expect(call.callee == getter && call.arguments[0] == continuation && !call.canThrow)
            #expect(arena.exprType(result) == parameterTypes[index] && call.index < targetCall.index)
            #expect(arena.expr(slot) == .intLiteral(Int64(index + (sequence ? 1 : 0))))
            #expect(arena.exprType(slot) == types.intType)
            argumentResults.append(result)
        }
        #expect(targetCall.symbol == target.symbol && targetCall.callee == target.name && targetCall.canThrow)
        #expect(targetCall.arguments == argumentResults + [continuation])
        let result = try #require(targetCall.result)
        #expect(arena.exprType(result) == contType && body.last == .returnValue(result))
    }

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

    @Test(arguments: [
        "createCoroutine", "createCoroutineUnintercepted", "startCoroutineUninterceptedOrReturn",
        "startCoroutine", "kk_create_coroutine_unintercepted_with_receiver",
        "kk_start_coroutine_unintercepted_or_return_with_receiver",
    ])
    func resolvedCoroutineIntrinsicKeepsCompletionAndLauncherSlots(route: String) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        let mainSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["main"])
        let blockSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["block"])
        let captureSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["block", "capture"])
        let receiverSymbol = defineSemanticSymbol(in: fixture, kind: .valueParameter, fqName: ["block", "receiver"])
        let block = arena.appendExpr(.symbolRef(blockSymbol))
        let capture = arena.appendExpr(.intLiteral(41), type: type)
        let receiver = arena.appendExpr(.intLiteral(82), type: type)
        let completion = arena.appendExpr(.intLiteral(7), type: type)
        let result = arena.appendTemporary(type: type)
        let thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        let packed = route.hasPrefix("kk_")
        if !packed {
            arena.registerLambdaCaptureArgs(blockSymbol, captureArgs: [capture])
        }
        let blockFunction = KIRFunction(
            symbol: blockSymbol, name: fixture.interner.intern("block"),
            params: [KIRParameter(symbol: captureSymbol, type: type), KIRParameter(symbol: receiverSymbol, type: type)],
            returnType: type, body: [.returnValue(arena.appendExpr(.symbolRef(captureSymbol), type: type))],
            isSuspend: true, isInline: false
        )
        let main = KIRFunction(
            symbol: mainSymbol, name: fixture.interner.intern("main"), params: [], returnType: type,
            body: [
                .constValue(result: block, value: .symbolRef(blockSymbol)),
                .call(callee: fixture.interner.intern(route),
                      arguments: packed ? [block, capture, receiver, completion] : [block, receiver, completion],
                      result: result, canThrow: true, thrownResult: thrown),
                .returnValue(result),
            ], isSuspend: false, isInline: false
        )
        let mainID = arena.appendDecl(.function(main))
        let blockID = arena.appendDecl(.function(blockFunction))
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: [mainID, blockID])], arena: arena)
        let ctx = makeKIRContext(moduleName: "IntrinsicLauncherSlots", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: mainSymbol))
        let calls = kirCalls(in: lowered.body)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let factory = try #require(calls.first { $0.callee == runtime("create_coroutine_unintercepted") })
        let stores = calls.filter { $0.callee == runtime("coroutine_launcher_arg_set") }
        try #require(factory.arguments.count == 2 && stores.count == 2)
        try #require(stores.allSatisfy { $0.arguments.count == 3 })
        let continuation = try #require(factory.result)
        #expect(factory.arguments[1] == completion && !factory.canThrow)
        #expect(stores.map { $0.arguments[2] } == [capture, receiver])
        #expect(stores.allSatisfy { $0.arguments[0] == continuation })
        #expect(stores.map { arena.expr($0.arguments[1]) } == [.intLiteral(0), .intLiteral(1)])
        #expect(factory.index < stores[0].index && stores[0].index < stores[1].index)
        if route == "startCoroutine" {
            let resume = try #require(calls.last)
            try #require(resume.arguments.count == 2)
            #expect(stores[1].index < resume.index && resume.arguments[0] == continuation)
            #expect(arena.expr(resume.arguments[1]) == .unit && !resume.canThrow)
            #expect(lowered.body.contains(.constValue(result: result, value: .unit)))
        } else if route.contains("OrReturn") || route.contains("_or_return") {
            let launch = try #require(calls.first { $0.callee == runtime("start_coroutine_unintercepted_or_return") })
            #expect(stores[1].index < launch.index && launch.arguments == [factory.arguments[0], continuation])
            #expect(launch.result == result && launch.canThrow && launch.thrownResult == thrown)
        } else {
            #expect(continuation == result)
        }
    }
}

extension CoroutineCapturePrefixTests {
    @Test(arguments: ["dispatcher", "scope", "runBlocking", "produce", "channel"], [false, true])
    func argumentBearingLauncherKeepsItsRouteChannels(route: String, canThrow: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        let caller = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["caller"])
        let blockSymbol = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["block"])
        let count = route == "produce" || route == "channel" ? 3 : 2
        let params = (0..<count).map { index in
            KIRParameter(symbol: defineSemanticSymbol(in: fixture, kind: .valueParameter,
                                                      fqName: ["block", "param\(index)"]), type: type)
        }
        let first = arena.appendExpr(.intLiteral(41), type: type), second = arena.appendExpr(.intLiteral(82), type: type)
        let extra = arena.appendExpr(.intLiteral(19), type: type)
        let block = arena.appendExpr(.symbolRef(blockSymbol))
        let result = arena.appendTemporary(type: type), thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let source: InternedString, operation: String
        let arguments: [KIRExprID]
        switch route {
        case "dispatcher":
            source = fixture.interner.intern("launch"); operation = "kxmini_launch_with_dispatcher_and_cont"
            arguments = [extra, block, first, second]
        case "scope":
            source = runtime("coroutine_scope_launch"); operation = "coroutine_scope_launch_with_cont"
            arguments = [extra, block, first, second]
        case "runBlocking":
            source = fixture.interner.intern("runBlocking"); operation = "kxmini_run_blocking_with_cont"
            arguments = [block, first, second]
        case "produce":
            source = fixture.interner.intern("produce"); operation = "kxmini_produce_with_cont"
            arguments = [block, first, second]
        default:
            source = runtime("produce_launch"); operation = "produce_launch_with_cont"
            arguments = [extra, block, first, second]
            arena.callableValueInfoByExprID[block] = KIRCallableValueInfo(
                symbol: blockSymbol, callee: fixture.interner.intern("block"),
                captureArguments: [first, second], hasClosureParam: true
            )
        }
        let child = KIRFunction(symbol: blockSymbol, name: fixture.interner.intern("block"), params: params,
                                returnType: fixture.types.unitType, body: [.returnUnit], isSuspend: true, isInline: false)
        let main = KIRFunction(symbol: caller, name: fixture.interner.intern("caller"), params: [], returnType: type,
                               body: [.call(callee: source, arguments: arguments, result: result,
                                            canThrow: canThrow, thrownResult: thrown), .returnValue(result)],
                               isSuspend: false, isInline: false)
        let ids = [main, child].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: ids)], arena: arena)
        let ctx = makeKIRContext(moduleName: "LauncherRouteChannels", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: caller))
        let calls = kirCalls(in: lowered.body)
        let launch = try #require(calls.first { $0.callee == runtime(operation) })
        let factory = try #require(calls.first { $0.callee == runtime("coroutine_continuation_new") })
        let continuation = try #require(factory.result)
        let slots = calls.filter { $0.callee == runtime("coroutine_launcher_arg_set") }
        try #require(slots.allSatisfy { $0.arguments.count == 3 })
        let expectedSlots = route == "channel" ? [first, second, extra] : [first, second]
        #expect(slots.map { $0.arguments[2] } == expectedSlots)
        let firstSlot = route == "produce" ? 1 : 0
        #expect(slots.map { arena.expr($0.arguments[1]) } == expectedSlots.indices.map { .intLiteral(Int64($0 + firstSlot)) })
        #expect(slots.allSatisfy { $0.arguments[0] == continuation && factory.index < $0.index && $0.index < launch.index })
        let leading = route == "scope" || route == "channel"
        try #require(launch.arguments.count == (leading || route == "dispatcher" ? 3 : 2))
        #expect(launch.arguments[leading ? 2 : 1] == continuation)
        if leading { #expect(launch.arguments[0] == extra) }
        if route == "dispatcher" { #expect(launch.arguments[2] == extra) }
        let entry = launch.arguments[leading ? 1 : 0]
        #expect(lowered.body[..<launch.index].contains { instruction in
            guard case let .constValue(target, .symbolRef(_)) = instruction else { return false }
            return target == entry
        })
        #expect(launch.result == result && launch.canThrow == (canThrow || route == "runBlocking"))
        #expect(launch.thrownResult == (route == "dispatcher" ? nil : thrown))
    }
}

#if canImport(Testing)
@Suite
struct LambdaClosureCapturePrefixTests {

    @Test(arguments: ["symbol", "name", "otherSymbol"], [false, true])
    func callSiteArityIsIndexedBySymbolOrLambdaName(mode: String, cached: Bool) throws {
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
                    symbol: mode == "symbol" ? lambdaSymbol
                        : mode == "otherSymbol" ? SymbolID(rawValue: 3) : nil,
                    callee: mode == "symbol" ? interner.intern("different_name") : lambdaName,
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
        let ctx = makeKIRContext(moduleName: "ClosureCaptureCallSiteIndex", interner: interner,
                                 sema: makeSemaModule(types: types).ctx)
        let pass = LambdaClosureConversionPass()
        if cached {
            #expect(pass.shouldRun(module: module, ctx: ctx))
        }
        try pass.run(module: module, ctx: ctx)
        let wrappers = findAllKIRFunctions(in: module).filter { $0.symbol != main.symbol && $0.symbol != lambdaSymbol }
        #expect(wrappers.count == 1)
    }

    @Test(arguments: [0, 2], [false, true])
    func closureWrapperKeepsCaptureTypesAndValueParameterOrder(captureCount: Int, cached: Bool) throws {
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
        if cached {
            #expect(pass.shouldRun(module: module, ctx: ctx) == (captureCount > 0))
        }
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
extension CoroutineCapturePrefixTests {
    @Test(arguments: ["opaque", "empty", "packed", "adapter"], [false, true])
    func boxedLauncherEnvironmentRetainsEntryAndCaptureValues(mode: String, scoped: Bool) throws {
        let fixture = makeKIRDirectLoweringFixture()
        let arena = fixture.kirArena
        let type = fixture.types.intType
        let caller = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["caller"])
        let callable = defineSemanticSymbol(in: fixture, kind: .function, fqName: ["callable"])
        let name = fixture.interner.intern(mode == "adapter" ? "kk_function_value_adapter_fixture" : "callable")
        let block = arena.appendTemporary(type: type)
        let receiver = arena.appendExpr(.intLiteral(19), type: type)
        let zero = arena.appendExpr(.intLiteral(0), type: type)
        let captures = [arena.appendExpr(.intLiteral(41), type: type), arena.appendExpr(.intLiteral(82), type: type)]
        let result = arena.appendTemporary(type: type), thrown = arena.appendTemporary(type: fixture.types.nullableAnyType)
        if mode != "opaque" {
            arena.callableValueInfoByExprID[block] = KIRCallableValueInfo(
                symbol: callable, callee: name, captureArguments: mode == "empty" ? [] : captures, hasClosureParam: true
            )
        }
        func runtime(_ operation: String) -> InternedString {
            LoweringTestRuntime.callee(operation, interner: fixture.interner)
        }
        let callee = runtime(scoped ? "coroutine_scope_async" : "produce_launch")
        let arguments = scoped ? [receiver, zero, zero, block] : [receiver, block]
        let main = KIRFunction(symbol: caller, name: fixture.interner.intern("caller"), params: [], returnType: type,
                               body: [.call(callee: callee, arguments: arguments, result: result,
                                            canThrow: true, thrownResult: thrown), .returnValue(result)],
                               isSuspend: false, isInline: false)
        let callback = KIRFunction(symbol: callable, name: name, params: [], returnType: fixture.types.unitType,
                                   body: [.returnUnit], isSuspend: false, isInline: false)
        let ids = [main, callback].map { arena.appendDecl(.function($0)) }
        let module = KIRModule(files: [KIRFile(fileID: FileID(rawValue: 0), decls: ids)], arena: arena)
        let ctx = makeKIRContext(moduleName: "BoxedLauncherEnvironment", interner: fixture.interner, sema: fixture.sema)
        try CoroutineLoweringPass().run(module: module, ctx: ctx)
        #expect(!ctx.diagnostics.hasError)
        let lowered = try #require(arena.function(for: caller))
        let calls = kirCalls(in: lowered.body)
        let launch = try #require(calls.first { $0.callee == callee && $0.result == result })
        try #require(launch.arguments.count == (scoped ? 5 : 3))
        #expect(launch.arguments.first == receiver && launch.canThrow && launch.thrownResult == thrown)
        let entry = launch.arguments[scoped ? 3 : 1], env = try #require(launch.arguments.last)
        let opaque = mode == "opaque" || (scoped && mode == "adapter")
        if opaque {
            #expect(entry == block)
        } else {
            #expect(lowered.body[..<launch.index].contains(.constValue(result: entry, value: .symbolRef(callable))))
        }
        let stores = calls.filter { $0.callee == runtime("array_set") && $0.arguments.first == env }
        if opaque || mode == "empty" {
            #expect(arena.expr(env) == .intLiteral(0))
            #expect(stores.isEmpty)
            #expect(lowered.body[..<launch.index].contains(.constValue(result: env, value: .intLiteral(0))))
        } else {
            let allocation = try #require(calls.first { $0.callee == runtime("object_new") && $0.result == env })
            try #require(allocation.arguments.count == 2 && stores.allSatisfy { $0.arguments.count == 3 })
            #expect(arena.expr(allocation.arguments[0]) == .intLiteral(Int64(2 + captures.count)))
            #expect(arena.expr(allocation.arguments[1]) == .intLiteral(0))
            #expect(stores.map { $0.arguments[2] } == captures)
            #expect(stores.map { arena.expr($0.arguments[1]) } == [.intLiteral(2), .intLiteral(3)])
            #expect(stores.allSatisfy { allocation.index < $0.index && $0.index < launch.index })
        }
    }
}

#endif
