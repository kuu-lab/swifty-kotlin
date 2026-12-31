@testable import CompilerCore
import Testing

struct InlineThrowReroutingTests {
    private let interner = StringInterner()
    private let callerSlot = KIRExprID(rawValue: 100)
    private let localSlot = KIRExprID(rawValue: 200)

    private func makeCall(thrownResult: KIRExprID? = nil) -> KIRInstruction {
        .call(
            symbol: SymbolID(rawValue: 10),
            callee: interner.intern("callee"),
            arguments: [KIRExprID(rawValue: 1)],
            result: KIRExprID(rawValue: 2),
            canThrow: false,
            thrownResult: thrownResult,
            isSuperCall: true,
            qualifiedSuperType: SymbolID(rawValue: 11)
        )
    }

    @Test
    func testLazyThrowRouteInputVisitsEachKindOnceAndPreservesGuardDecisions() {
        typealias Planner = LeanInlineThrowRoutePlanner
        let kinds: [Planner.Kind] = [
            .callUnprotected, .beginGuard, .virtualUnprotected, .beginGuard,
            .rethrow, .endGuard, .callUnprotected, .endGuard, .rethrow, .other,
        ]
        var visits = 0
        let actions = Planner.planStreaming(kinds: kinds.lazy.map { kind in
            visits += 1
            return kind
        })
        #expect(visits == kinds.count)
        #expect(actions == [
            .routeCall, .pass, .pass, .pass, .routeRethrow,
            .pass, .pass, .pass, .routeRethrow, .pass,
        ])
        #expect(actions == Planner.plan(kinds: kinds))
        #expect(Planner.planStreaming(kinds: [Planner.Kind]().lazy).isEmpty)
    }

    @Test
    func testUnprotectedCallSitePassesThroughWithoutAllocatingALabel() {
        let body: [KIRInstruction] = [makeCall(), .rethrow(value: KIRExprID(rawValue: 3))]
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: body,
            callerThrownResult: nil,
            labels: &labels
        )

        #expect(reroutedInstructions == body)
        #expect(throwDispatchLabel == nil)
        // No label may be consumed for an unprotected call site.
        #expect(labels.allocateCallerLabel() == 10001)
    }

    @Test
    func testUnprotectedCallIsRoutedToTheCallerSlotAndDispatchLabel() {
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: [makeCall()],
            callerThrownResult: callerSlot,
            labels: &labels
        )

        #expect(throwDispatchLabel == 10001)
        guard case let .call(symbol, callee, arguments, result, canThrow, thrownResult, isSuperCall, qualifiedSuperType) = reroutedInstructions.first else {
            Issue.record("Expected .call")
            return
        }
        #expect(symbol == SymbolID(rawValue: 10))
        #expect(callee == interner.intern("callee"))
        #expect(arguments == [KIRExprID(rawValue: 1)])
        #expect(result == KIRExprID(rawValue: 2))
        #expect(canThrow)
        #expect(thrownResult == callerSlot)
        #expect(isSuperCall)
        #expect(qualifiedSuperType == SymbolID(rawValue: 11))
        #expect(reroutedInstructions.last == .jumpIfNotNull(value: callerSlot, target: 10001))
        #expect(reroutedInstructions.count == 2)
    }

    @Test
    func testUnprotectedVirtualCallIsRoutedKeepingReceiverAndDispatch() {
        let dispatch = KIRDispatchKind.itableDynamic(interfaceTypeID: 77, methodSlot: 2)
        let call = KIRInstruction.virtualCall(
            symbol: SymbolID(rawValue: 10),
            callee: interner.intern("virtualCallee"),
            receiver: KIRExprID(rawValue: 1),
            arguments: [KIRExprID(rawValue: 3)],
            result: KIRExprID(rawValue: 4),
            canThrow: false,
            dispatch: dispatch
        )
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction]())

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: [call],
            callerThrownResult: callerSlot,
            labels: &labels
        )

        guard let throwDispatchLabel else {
            Issue.record("Expected a dispatch label")
            return
        }
        #expect(reroutedInstructions == [
            .virtualCall(
                symbol: SymbolID(rawValue: 10),
                callee: interner.intern("virtualCallee"),
                receiver: KIRExprID(rawValue: 1),
                arguments: [KIRExprID(rawValue: 3)],
                result: KIRExprID(rawValue: 4),
                canThrow: true,
                thrownResult: callerSlot,
                dispatch: dispatch
            ),
            .jumpIfNotNull(value: callerSlot, target: throwDispatchLabel),
        ])
    }

    @Test
    func testRethrowBecomesCopyIntoCallerSlotPlusJump() {
        let thrown = KIRExprID(rawValue: 5)
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction]())

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: [.rethrow(value: thrown)],
            callerThrownResult: callerSlot,
            labels: &labels
        )

        guard let throwDispatchLabel else {
            Issue.record("Expected a dispatch label")
            return
        }
        #expect(reroutedInstructions == [
            .copy(from: thrown, to: callerSlot),
            .jump(throwDispatchLabel),
        ])
    }

    @Test
    func testAlreadyLocallyRoutedCallsAreNotRewrittenASecondTime() {
        // The callee's own try/catch already claims this call's throw; routing
        // it to the caller slot as well would steal it from the local handler.
        let body: [KIRInstruction] = [makeCall(thrownResult: localSlot)]
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction]())

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: body,
            callerThrownResult: callerSlot,
            labels: &labels
        )

        #expect(reroutedInstructions == body)
        // The dispatch label is still allocated eagerly so numbering does not
        // depend on the expansion's contents.
        #expect(throwDispatchLabel != nil)
    }

    @Test
    func testFinallyGuardRegionsPassThroughUntouched() {
        // Calls inside a guard region are already claimed by the guard's own
        // dispatch, at any nesting depth. A terminal rethrow has already
        // escaped the callee's local handlers and must reach the caller.
        let body: [KIRInstruction] = [
            .beginFinallyGuard,
            .beginFinallyGuard,
            makeCall(),
            .rethrow(value: KIRExprID(rawValue: 5)),
            .endFinallyGuard,
            makeCall(),
            .endFinallyGuard,
            makeCall(),
        ]
        var labels = InlineLabelAllocator(callerBody: [KIRInstruction]())

        let (reroutedInstructions, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: body,
            callerThrownResult: callerSlot,
            labels: &labels
        )

        guard let throwDispatchLabel else {
            Issue.record("Expected a dispatch label")
            return
        }
        var expected = body
        // Only the trailing unguarded call is rerouted among calls; the call
        // between the first `.endFinallyGuard` and the final `.endFinallyGuard`
        // still sits inside the outer guard.
        expected[7] = .call(
            symbol: SymbolID(rawValue: 10),
            callee: interner.intern("callee"),
            arguments: [KIRExprID(rawValue: 1)],
            result: KIRExprID(rawValue: 2),
            canThrow: true,
            thrownResult: callerSlot,
            isSuperCall: true,
            qualifiedSuperType: SymbolID(rawValue: 11)
        )
        expected.replaceSubrange(3...3, with: [
            .copy(from: KIRExprID(rawValue: 5), to: callerSlot),
            .jump(throwDispatchLabel),
        ])
        #expect(reroutedInstructions == expected + [.jumpIfNotNull(value: callerSlot, target: throwDispatchLabel)])
    }

    @Test
    func testDispatchLabelComesFromTheCallerNamespace() {
        // The label must sit above every label the caller already references,
        // sharing the cursor with the expansion's relocated labels and the
        // non-local-return exit label.
        var labels = InlineLabelAllocator(callerBody: [
            .label(10000),
            .jump(10007),
        ])

        let (_, throwDispatchLabel) = InlineThrowRerouting.rerouteUnprotectedThrows(
            in: [makeCall()],
            callerThrownResult: callerSlot,
            labels: &labels
        )

        #expect(throwDispatchLabel == 10008)
        #expect(labels.allocateCallerLabel() == 10009)
    }
}

extension InlineThrowReroutingTests {
    @Test(arguments: [0, 1, 2, 3])
    func finallyCleanupSkipsOnlyInnermostNonFunctionScopesAndRestoresThem(skipping: Int) {
        let arena = KIRArena()
        let types = TypeSystem()
        let function = SymbolID(rawValue: 200)
        let nestedFunction = SymbolID(rawValue: 201)
        let value = arena.appendExpr(.intLiteral(31), type: types.intType)
        let result = arena.appendTemporary(type: types.intType)
        let outer = arena.appendTemporary()
        let nestedResult = arena.appendTemporary()
        let inner = arena.appendTemporary()
        let body: [KIRInstruction] = [
            .beginNonLocalReturnScope(value: result, target: 30, function: .function(function)),
            .beginNonLocalReturnScope(value: outer, target: 10),
            .beginNonLocalReturnScope(value: nestedResult, target: 40, function: .function(nestedFunction)),
            .beginNonLocalReturnScope(value: inner, target: 20),
            .beginFinallyCleanup(skipping: skipping),
            .nonLocalReturn(value, target: .function(function)),
            .endFinallyCleanup,
            .nonLocalReturn(value, target: .function(function)),
            .endNonLocalReturnScope, .label(20), .resumeNonLocalReturn(inner),
            .endNonLocalReturnScope, .label(40),
            .endNonLocalReturnScope, .label(10), .resumeNonLocalReturn(outer),
            .endNonLocalReturnScope, .label(30),
        ]
        let lowered = InlineLoweringPass().resolveNonLocalReturnScopes(
            body, locations: [], arena: arena, unitType: types.unitType
        )
        let initialSlot = skipping == 0 ? inner : skipping == 1 ? outer : result
        let initialLabel: Int32 = skipping == 0 ? 20 : skipping == 1 ? 10 : 30
        #expect(lowered.body == [
            .copy(from: value, to: initialSlot), .jump(initialLabel),
            .copy(from: value, to: inner), .jump(20), .label(20),
            .copy(from: inner, to: outer), .jump(10), .label(40), .label(10),
            .copy(from: outer, to: result), .jump(30), .label(30),
        ])
        #expect(lowered.locations == Array(repeating: nil, count: lowered.body.count))
    }
}

#if canImport(Testing)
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
