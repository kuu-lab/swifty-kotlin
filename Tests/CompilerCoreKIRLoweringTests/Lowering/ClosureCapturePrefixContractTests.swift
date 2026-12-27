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
