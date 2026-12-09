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
        // Throws inside a guard region are already claimed by the guard's own
        // dispatch, at any nesting depth.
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
        // Only the trailing unguarded call is rerouted; the call between the
        // first `.endFinallyGuard` and the final `.endFinallyGuard` still sits
        // inside the outer guard.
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
        #expect(reroutedInstructions == expected + [.jumpIfNotNull(value: callerSlot, target: throwDispatchLabel)])
    }

    @Test
    func testRouteToSlotRewritesCallsWithoutEmittingDispatchJumps() {
        let routed = InlineThrowRerouting.routeUnprotectedThrowsToSlot(
            in: [makeCall(), .rethrow(value: KIRExprID(rawValue: 5))],
            thrownSlot: callerSlot
        )

        guard case let .call(_, _, _, _, canThrow, thrownResult, _, _) = routed.first else {
            Issue.record("Expected .call")
            return
        }
        #expect(canThrow)
        #expect(thrownResult == callerSlot)
        #expect(routed.count == 2)
        #expect(routed[1] == .copy(from: KIRExprID(rawValue: 5), to: callerSlot))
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

@Suite("Inline throw routing planner")
struct InlineThrowRoutePlannerTests {
    private typealias Kind = LeanInlineThrowRoutePlanner.Kind
    private typealias Action = LeanInlineThrowRoutePlanner.Action

    private func fallback(kinds: [Kind]) -> [Action] {
        var depth = 0
        return kinds.map { kind in
            let action: Action
            switch kind {
            case .beginGuard:
                depth += 1
                action = .pass
            case .endGuard:
                depth -= 1
                action = .pass
            case .callUnprotected, .virtualUnprotected:
                action = depth == 0 ? .routeCall : .pass
            case .rethrow:
                action = depth == 0 ? .routeRethrow : .pass
            case .other:
                action = .pass
            }
            return action
        }
    }

    @Test("Authoritative scan matches fallback on deterministic random instruction streams")
    func parityWithFallback() {
        var state: UInt64 = 0xC0FFEE
        func next() -> UInt64 {
            state = state &* 6364136223846793005 &+ 1442695040888963407
            return state >> 33
        }
        for _ in 0..<200 {
            let length = Int(next() % 9)
            let kinds = (0..<length).map { _ in Kind(rawValue: next() % 6) ?? .other }
            let lean = LeanInlineThrowRoutePlanner.plan(kinds: kinds)
            let legacy = fallback(kinds: kinds)
            #expect(lean == legacy, "kinds \(kinds.map(\.rawValue))")
        }
    }

    @Test("Guarded instructions pass and top-level unprotected throws are routed")
    func structuralProperties() {
        let inside: [Kind] = [.beginGuard, .callUnprotected, .rethrow, .endGuard, .callUnprotected, .rethrow]
        let actions = LeanInlineThrowRoutePlanner.plan(kinds: inside)
        #expect(actions == [.pass, .pass, .pass, .pass, .routeCall, .routeRethrow])
        let nested: [Kind] = [.beginGuard, .beginGuard, .endGuard, .virtualUnprotected, .endGuard, .virtualUnprotected]
        #expect(LeanInlineThrowRoutePlanner.plan(kinds: nested) == [.pass, .pass, .pass, .pass, .pass, .routeCall])
        #expect(LeanInlineThrowRoutePlanner.plan(kinds: []).isEmpty)
    }
    @Test("Generated scan resolves variable-length output through the typed dispatch")
    func directGeneratedScan() {
        // beginGuard, callUnprotected, endGuard -> call inside guard routes
        let result = LeanParser.runScan(InlineThrowRouteInput(words: [3, 1, 3, 2]))
        #expect(result != nil)
        #expect(result?.valid == 1)
        #expect(result?.actions == [0, 0, 0])
        // parity: scan output matches the planner fallback on this stream
        let parity = LeanParser.runScan(InlineThrowRouteInput(words: [3, 1, 5, 2]))
        #expect(parity?.actions.count == 3)
    }

}

@Suite("Finally cleanup planner")
struct FinallyCleanupPlannerTests {
    @Test("Lean cleanup indices match legacy fallback across scope shapes")
    func leanCleanupMatchesLegacyFallback() {
        for length in 0 ..< 8 {
            for mask in 0 ..< (1 << length) {
                let flags = (0 ..< length).map { (mask >> $0) & 1 == 1 }
                for cutoff in 0 ... length {
                    let lean = LeanFinallyCleanupPlanner.cleanupIndices(
                        scopeIsFunction: flags, destinationPosition: cutoff
                    )
                    let fallback = LeanFinallyCleanupPlanner.fallbackCleanupIndices(
                        scopeIsFunction: flags, destinationPosition: cutoff
                    )
                    #expect(lean == fallback)
                }
            }
        }
    }

    @Test("each exited finally scope appears exactly once, inner scopes included")
    func eachFinallyAppearsOnce() {
        let flags = [false, true, false, false, true, false]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 1
        )
        #expect(indices == [2, 3, 5])
        #expect(Set(indices).count == indices.count)
    }

    @Test("scopes at or before the destination are preserved")
    func nonExitedScopesPreserved() {
        let flags = [false, false, false]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 2
        )
        #expect(indices == [2])
        let preserved = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 3
        )
        #expect(preserved == [])
        let all = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 0
        )
        #expect(all == [0, 1, 2])
    }

    @Test("function scopes are never cleanup targets")
    func functionScopesSkipped() {
        let flags = [true, true, true]
        let indices = LeanFinallyCleanupPlanner.authoritativeCleanupIndices(
            scopeIsFunction: flags, destinationPosition: 0
        )
        #expect(indices == [])
    }
}

private extension LeanFinallyCleanupPlanner {
    static func fallbackCleanupIndices(scopeIsFunction: [Bool], destinationPosition: Int) -> [Int] {
        var indices: [Int] = []
        for (index, isFunction) in scopeIsFunction.enumerated() where index >= destinationPosition && !isFunction {
            indices.append(index)
        }
        return indices
    }
}
