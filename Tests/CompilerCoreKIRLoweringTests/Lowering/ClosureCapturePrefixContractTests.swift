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
