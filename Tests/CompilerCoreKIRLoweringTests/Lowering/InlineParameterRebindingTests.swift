@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

struct InlineParameterRebindingTests {
    enum CopyBack: CaseIterable, Sendable {
        case originalArgument
        case replacement
        case acrossLabel
    }

    @Test(arguments: CopyBack.allCases)
    func copyBackControlsDevirtualizationDuringInlineExpansion(_ copyBack: CopyBack) throws {
        let interner = StringInterner()
        let arena = KIRArena()
        let types = TypeSystem()
        let callbackType = types.make(.functionType(FunctionType(params: [], returnType: types.intType)))
        let callback = SymbolID(rawValue: 1)
        let inlineSymbol = SymbolID(rawValue: 2)
        let callerSymbol = SymbolID(rawValue: 3)
        let block = SymbolID(rawValue: 4)
        let nextBlock = SymbolID(rawValue: 5)
        let nextParameter = SymbolID(rawValue: 6)
        let callbackExpr = arena.appendExpr(.symbolRef(callback), type: callbackType)
        let blockExpr = arena.appendExpr(.symbolRef(block), type: callbackType)
        let nextBlockExpr = arena.appendExpr(.symbolRef(nextBlock), type: callbackType)
        let savedBlock = arena.appendTemporary(type: callbackType)
        let inlineResult = arena.appendTemporary(type: types.intType)
        let callerResult = arena.appendTemporary(type: types.intType)
        let lambdaResult = arena.appendExpr(.intLiteral(47), type: types.intType)
        let invoke = LoweringTestRuntime.callee("function_invoke", interner: interner)
        let lambda = KIRFunction(
            symbol: callback, name: interner.intern("callback"), params: [], returnType: types.intType,
            body: [.constValue(result: lambdaResult, value: .intLiteral(47)), .returnValue(lambdaResult)],
            isSuspend: false, isInline: false
        )

        var inlineBody: [KIRInstruction] = [
            .constValue(result: blockExpr, value: .symbolRef(block)),
            .constValue(result: nextBlockExpr, value: .symbolRef(nextBlock)),
            .label(1),
            .copy(from: copyBack == .replacement ? nextBlockExpr : blockExpr, to: savedBlock),
        ]
        if copyBack == .acrossLabel {
            inlineBody.append(.label(2))
        }
        inlineBody += [
            .copy(from: savedBlock, to: blockExpr),
            .call(callee: invoke, arguments: [blockExpr], result: inlineResult, canThrow: false),
            .returnValue(inlineResult),
        ]
        let inline = KIRFunction(
            symbol: inlineSymbol, name: interner.intern("applyBlock"),
            params: [KIRParameter(symbol: block, type: callbackType), KIRParameter(symbol: nextBlock, type: callbackType)],
            returnType: types.intType, body: inlineBody, isSuspend: false, isInline: true, isTailrec: true
        )
        let nextArgument = arena.appendExpr(.symbolRef(nextParameter), type: callbackType)
        let caller = KIRFunction(
            symbol: callerSymbol, name: interner.intern("caller"),
            params: [KIRParameter(symbol: nextParameter, type: callbackType)], returnType: types.intType,
            body: [
                .constValue(result: callbackExpr, value: .symbolRef(callback)),
                .constValue(result: nextArgument, value: .symbolRef(nextParameter)),
                .call(symbol: inline.symbol, callee: inline.name, arguments: [callbackExpr, nextArgument],
                      result: callerResult, canThrow: false),
                .returnValue(callerResult),
            ], isSuspend: false, isInline: false
        )

        let callerID = arena.appendDecl(.function(caller))
        for function in [inline, lambda] {
            _ = arena.appendDecl(.function(function))
        }
        let module = KIRModule(files: [], arena: arena)
        let context = makeKIRContext(moduleName: "InlineParameterRebinding", interner: interner)
        try InlineLoweringPass().run(module: module, ctx: context)
        #expect(!context.diagnostics.hasError)

        let lowered = try #require(arena.decl(callerID)?.function)
        let callees = lowered.body.compactMap { instruction -> InternedString? in
            guard case let .call(_, callee, _, _, _, _, _, _) = instruction else { return nil }
            return callee
        }
        let hasLambdaBody = lowered.body.contains { instruction in
            if case .constValue(_, .intLiteral(47)) = instruction { return true }
            return false
        }
        #expect(!callees.contains(inline.name))
        #expect(callees.contains(invoke) == (copyBack != .originalArgument))
        #expect(hasLambdaBody == (copyBack == .originalArgument))
    }

    @Test
    func classifiesCallResultsThrownResultsAndReturnScopesAsWrites() {
        let callee = StringInterner().intern("callee")
        let destinations = (-7 ... -2).map { KIRExprID(rawValue: Int32($0)) }
        let symbols = (-13 ... -8).map { SymbolID(rawValue: Int32($0)) }
        let bindings = zip(destinations, symbols).map { destination, symbol in
            KIRInstruction.constValue(result: destination, value: .symbolRef(symbol))
        }
        let body = bindings + [
            .call(callee: callee, arguments: [], result: destinations[0], canThrow: true,
                  thrownResult: destinations[1]),
            .virtualCall(callee: callee, receiver: destinations[5], arguments: [], result: destinations[2],
                         canThrow: true, thrownResult: destinations[3],
                         dispatch: .itableDynamic(interfaceTypeID: 1, methodSlot: 2)),
            .beginNonLocalReturnScope(value: destinations[4], target: 1, function: .function(symbols[0])),
            .beginNonLocalReturnScope(value: destinations[5], target: 2),
        ]

        #expect(LeanParser.inlineReboundSymbols(in: body) == Set(symbols.prefix(5)))
    }
}
