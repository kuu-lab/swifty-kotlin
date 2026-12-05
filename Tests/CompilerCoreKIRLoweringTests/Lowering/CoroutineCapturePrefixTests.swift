@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CoroutineCapturePrefixTests {
    @Test(arguments: [
        ("kk_lambda_2", [-1_500_513, -2_000_512, -1_500_512, -2_000_513], 2),
        ("kk_lambda_2", [-2_000_512, -2_000_513], 2),
        ("kk_lambda_2", [-1_500_511, -2_000_512], 0),
        ("kk_lambda_2", [], 0),
        ("kk_lambda_+0002", [-1_500_513, -1_500_512], 1),
        ("kk_lambda_-2", [-1_499_489, -1_499_488], 1),
        ("kk_lambda_-2147483648", [Int32.max, Int32.min], 2),
        ("kk_lambda_-2147483649", [Int32.min], 0),
        ("kk_lambda_2147483647", [Int32.min], 0),
        ("kk_lambda_", [Int32.min], 0),
        ("kk_lambda_-", [Int32.min], 0),
        ("kk_lambda_+-2", [Int32.min], 0),
        ("kk_lambda_2_tail", [Int32.min], 0),
        ("kk_lambda_２", [Int32.min], 0),
        ("kk_lambda_2\0", [Int32.min], 0),
        ("namedSuspend", [Int32.min], 0),
    ] as [(String, [Int32], Int)])
    func countsOnlyLeadingCaptureSymbols(testCase: (String, [Int32], Int)) {
        let (name, rawSymbols, expectedCount) = testCase
        let type = TypeSystem().intType
        let parameters = rawSymbols.map { KIRParameter(symbol: SymbolID(rawValue: $0), type: type) }

        #expect(LeanParser.leadingCoroutineCaptureCount(name: name, parameters: parameters) == expectedCount)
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
