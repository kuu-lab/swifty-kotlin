#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct InlineExpansionBudgetLeanTests {
    private func function(symbol: Int32, bodyCount: Int = 0) -> KIRFunction {
        let interner = StringInterner()
        return KIRFunction(
            symbol: SymbolID(rawValue: symbol), name: interner.intern("f\(symbol)"), params: [],
            returnType: TypeSystem().unitType,
            body: Array(repeating: .nop, count: bodyCount), isSuspend: false, isInline: false
        )
    }

    @Test
    func reentryIsRejectedAfterAncestryChargingAndLeavePermitsReentry() {
        let arena = KIRArena()
        let budget = InlineExpansionBudget(arena: arena, limits: .init(work: 20))
        let target = function(symbol: 7)

        #expect(budget.enter(target, arena: arena, isInline: true))
        #expect(budget.work == 1)
        #expect(!budget.enter(target, arena: arena, isInline: true))
        #expect(budget.work == 2)
        #expect(budget.ancestry.map(\.rawValue) == [7])

        budget.leave()
        #expect(budget.ancestry.isEmpty)
        #expect(budget.inlineSymbols.contains(target.symbol))
        #expect(budget.enter(target, arena: arena))
        #expect(budget.work == 3)
    }

    @Test
    func depthInstructionAndOutputLimitsAreEnforced() {
        let arena = KIRArena()
        var nestingLimits = InlineExpansionBudget.Limits()
        nestingLimits.nesting = 0
        #expect(!InlineExpansionBudget(arena: arena, limits: nestingLimits).enter(function(symbol: 1), arena: arena))

        var instructionLimits = InlineExpansionBudget.Limits()
        instructionLimits.instructions = 1
        let instructionBudget = InlineExpansionBudget(arena: arena, limits: instructionLimits)
        #expect(!instructionBudget.enter(function(symbol: 2, bodyCount: 2), arena: arena))
        #expect(instructionBudget.permitsOutput(1, arena: arena))
        #expect(!instructionBudget.permitsOutput(2, arena: arena))
        #expect(instructionBudget.permitsAdditional(1, outputCount: 0, arena: arena))
        #expect(!instructionBudget.permitsAdditional(2, outputCount: 0, arena: arena))
        #expect(!instructionBudget.permitsAdditional(0, outputCount: 2, arena: arena))
    }

    @Test
    func workAndExpressionBoundariesMatchTheBudgetContract() {
        let arena = KIRArena()
        let budget = InlineExpansionBudget(arena: arena, limits: .init(work: 3, expressions: 0))
        #expect(budget.consumeWork(3, arena: arena))
        #expect(!budget.consumeWork(1, arena: arena))
        #expect(budget.work == 3)

        let expressionBudget = InlineExpansionBudget(arena: arena, limits: .init(expressions: 0))
        _ = arena.appendExpr(.temporary(0))
        #expect(!expressionBudget.consumeWork(1, arena: arena))
        #expect(!expressionBudget.permitsOutput(0, arena: arena))
        #expect(!expressionBudget.permitsAdditional(0, outputCount: 0, arena: arena))
    }

    @Test
    func leanBridgeReturnsVerifiedBudgetDecisions() throws {
        let enterInput: [UInt64] = [
            1, 20, 100, 200, 128,
            0, 0, 0, 7, 0, 1, 0, 0, 0,
        ]
        let enterResult = try #require(LeanInlineExpansionBudget.evaluate(enterInput))
        #expect(enterResult == [1, 1, 1])

        let reentryInput: [UInt64] = [
            1, 20, 100, 200, 128,
            1, 1, 0, 7, 0, 1, 0, 0, 1,
            7,
        ]
        let reentryResult = try #require(LeanInlineExpansionBudget.evaluate(reentryInput))
        #expect(reentryResult == [0, 2, 1])

        let additionalInput: [UInt64] = [
            4, 20, 1, 1, 128,
            0, 0, 0, 0, 0, 0, 0, 2, 0,
        ]
        let additionalResult = try #require(LeanInlineExpansionBudget.evaluate(additionalInput))
        #expect(additionalResult == [0])
    }
}

struct InlineExprAliasingTests {
    @Test
    func testResolveAliasReturnsExprUnchangedWhenMapIsEmpty() {
        let expr = KIRExprID(rawValue: 5)
        #expect(InlineExprAliasing.resolveAlias(of: expr, aliases: [:]) == expr)
    }

    @Test
    func testResolveAliasFollowsAChainToItsEnd() {
        let a = KIRExprID(rawValue: 1)
        let b = KIRExprID(rawValue: 2)
        let c = KIRExprID(rawValue: 3)
        #expect(InlineExprAliasing.resolveAlias(of: a, aliases: [a: b, b: c]) == c)
    }

    @Test
    func testResolveAliasStopsAtASelfAlias() {
        let a = KIRExprID(rawValue: 1)
        #expect(InlineExprAliasing.resolveAlias(of: a, aliases: [a: a]) == a)
    }

    @Test
    func testResolveAliasFollowsALongChainToItsEnd() {
        let ids = (1 ... 9).map { KIRExprID(rawValue: Int32($0)) }
        let aliases = Dictionary(uniqueKeysWithValues: zip(ids.dropLast(), ids.dropFirst()))
        #expect(InlineExprAliasing.resolveAlias(of: ids[0], aliases: aliases) == ids[8])
    }

    @Test
    func testResolveAliasBreaksOutOfATwoCycleAtTheStartingExpr() {
        let a = KIRExprID(rawValue: 1)
        let b = KIRExprID(rawValue: 2)
        #expect(InlineExprAliasing.resolveAlias(of: a, aliases: [a: b, b: a]) == a)
    }

    @Test
    func testResolveAliasBreaksOutOfATwoCycleAtTheSecondStartingExpr() {
        let a = KIRExprID(rawValue: 1)
        let b = KIRExprID(rawValue: 2)
        #expect(InlineExprAliasing.resolveAlias(of: b, aliases: [a: b, b: a]) == b)
    }

    @Test
    func testResolveAliasReturnsTheFirstRevisitedExprWhenATailEntersACycle() {
        let tail = KIRExprID(rawValue: 1)
        let entry = KIRExprID(rawValue: 2)
        let middle = KIRExprID(rawValue: 3)
        let last = KIRExprID(rawValue: 4)
        let aliases: [KIRExprID: KIRExprID] = [tail: entry, entry: middle, middle: last, last: entry]
        #expect(InlineExprAliasing.resolveAlias(of: tail, aliases: aliases) == entry)
        #expect(InlineExprAliasing.resolveAlias(of: middle, aliases: aliases) == middle)
    }

    @Test
    func testRewriteInstructionResolvesCallArgumentsButLeavesSymbolAndChannelsAlone() {
        let interner = StringInterner()
        let argument = KIRExprID(rawValue: 1)
        let resolvedArgument = KIRExprID(rawValue: 2)
        let result = KIRExprID(rawValue: 3)
        let thrown = KIRExprID(rawValue: 4)
        let symbol = SymbolID(rawValue: 10)
        let qualifier = SymbolID(rawValue: 11)
        let instruction = KIRInstruction.call(
            symbol: symbol, callee: interner.intern("target"),
            arguments: [argument], result: result, canThrow: true,
            thrownResult: thrown, isSuperCall: true, qualifiedSuperType: qualifier
        )

        let rewritten = InlineExprAliasing.rewriteInstruction(instruction, aliases: [argument: resolvedArgument])

        guard case let .call(rSymbol, rCallee, rArgs, rResult, rCanThrow, rThrown, rIsSuper, rQualifier) = rewritten else {
            Issue.record("Expected .call")
            return
        }
        #expect(rSymbol == symbol)
        #expect(rCallee == interner.intern("target"))
        #expect(rArgs == [resolvedArgument])
        #expect(rResult == result)
        #expect(rCanThrow)
        #expect(rThrown == thrown)
        #expect(rIsSuper)
        #expect(rQualifier == qualifier)
    }

    @Test
    func testRewriteInstructionResolvesVirtualCallReceiverAndArgumentsButKeepsDispatch() {
        let interner = StringInterner()
        let receiver = KIRExprID(rawValue: 1)
        let resolvedReceiver = KIRExprID(rawValue: 2)
        let argument = KIRExprID(rawValue: 3)
        let resolvedArgument = KIRExprID(rawValue: 4)
        let result = KIRExprID(rawValue: 5)
        let symbol = SymbolID(rawValue: 10)
        let dispatch = KIRDispatchKind.itableDynamic(interfaceTypeID: 77, methodSlot: 2)
        let instruction = KIRInstruction.virtualCall(
            symbol: symbol, callee: interner.intern("virtualTarget"),
            receiver: receiver, arguments: [argument], result: result,
            canThrow: false, dispatch: dispatch
        )

        let rewritten = InlineExprAliasing.rewriteInstruction(
            instruction,
            aliases: [receiver: resolvedReceiver, argument: resolvedArgument]
        )

        guard case let .virtualCall(rSymbol, _, rReceiver, rArgs, rResult, _, _, rDispatch) = rewritten else {
            Issue.record("Expected .virtualCall")
            return
        }
        #expect(rSymbol == symbol)
        #expect(rReceiver == resolvedReceiver)
        #expect(rArgs == [resolvedArgument])
        #expect(rResult == result)
        #expect(rDispatch == dispatch)
    }

    @Test
    func testRewriteInstructionResolvesBothSidesOfACopy() {
        let from = KIRExprID(rawValue: 1)
        let to = KIRExprID(rawValue: 2)
        let resolvedFrom = KIRExprID(rawValue: 3)
        let resolvedTo = KIRExprID(rawValue: 4)

        let rewritten = InlineExprAliasing.rewriteInstruction(
            .copy(from: from, to: to),
            aliases: [from: resolvedFrom, to: resolvedTo]
        )

        #expect(rewritten == .copy(from: resolvedFrom, to: resolvedTo))
    }

    @Test
    func testRewriteInstructionLeavesLabelAndJumpTargetsUnchanged() {
        let aliases: [KIRExprID: KIRExprID] = [KIRExprID(rawValue: 1): KIRExprID(rawValue: 2)]
        #expect(InlineExprAliasing.rewriteInstruction(.label(7), aliases: aliases) == .label(7))
        #expect(InlineExprAliasing.rewriteInstruction(.jump(7), aliases: aliases) == .jump(7))
    }

    @Test
    func testDefinedResultReturnsTheWrittenExprForRegisterDefiningCases() {
        let result = KIRExprID(rawValue: 1)
        #expect(InlineExprAliasing.definedResult(in: .constValue(result: result, value: .unit)) == result)
        #expect(InlineExprAliasing.definedResult(in: .loadGlobal(result: result, symbol: SymbolID(rawValue: 1))) == result)
    }

    // `.copy`'s destination is intentionally not a "defined result" here --
    // it is invalidation state for a *different* alias map than the one the
    // copy itself writes through, matching current `expandInlineCalls`
    // behavior. `KIRVerifier`'s own def notion (`exprIsDefined` in
    // `InlineLoweringPass`) does count it; the two are deliberately not the
    // same set.
    @Test
    func testDefinedResultIgnoresACopysDestination() {
        let from = KIRExprID(rawValue: 1)
        let to = KIRExprID(rawValue: 2)
        #expect(InlineExprAliasing.definedResult(in: .copy(from: from, to: to)) == nil)
    }
}

struct InlineExprCloningTests {
    @Test
    func testCloneOrReuseExprClonesANewExpressionWithTheSameKindAndType() {
        let arena = KIRArena()
        let types = TypeSystem()
        let source = arena.appendExpr(.intLiteral(42), type: types.intType)
        var localExprMap: [KIRExprID: KIRExprID] = [:]

        let cloned = InlineExprCloning.cloneOrReuseExpr(source, localExprMap: &localExprMap, in: arena)

        #expect(cloned != source)
        #expect(arena.expr(cloned) == .intLiteral(42))
        #expect(arena.exprType(cloned) == types.intType)
    }

    @Test
    func testCloneOrReuseExprReusesTheSameCloneForARepeatedSource() {
        let arena = KIRArena()
        let types = TypeSystem()
        let source = arena.appendExpr(.intLiteral(1), type: types.intType)
        var localExprMap: [KIRExprID: KIRExprID] = [:]

        let first = InlineExprCloning.cloneOrReuseExpr(source, localExprMap: &localExprMap, in: arena)
        let countAfterFirst = arena.expressions.count
        let second = InlineExprCloning.cloneOrReuseExpr(source, localExprMap: &localExprMap, in: arena)

        #expect(second == first)
        #expect(arena.expressions.count == countAfterFirst)
    }

    @Test
    func testCloneOrReuseExprAppliesTheSubstituteTypeClosureToTheClonesType() {
        let arena = KIRArena()
        let types = TypeSystem()
        let source = arena.appendExpr(.intLiteral(1), type: types.intType)
        var localExprMap: [KIRExprID: KIRExprID] = [:]

        let cloned = InlineExprCloning.cloneOrReuseExpr(
            source,
            localExprMap: &localExprMap,
            in: arena,
            substituteType: { _ in types.stringType }
        )

        #expect(arena.expr(cloned) == .intLiteral(1))
        #expect(arena.exprType(cloned) == types.stringType)
    }

    @Test
    func testCloneOrReuseExprDefaultsToLeavingTheTypeUnchanged() {
        let arena = KIRArena()
        let types = TypeSystem()
        let source = arena.appendExpr(.intLiteral(1), type: types.intType)
        var localExprMap: [KIRExprID: KIRExprID] = [:]

        let cloned = InlineExprCloning.cloneOrReuseExpr(source, localExprMap: &localExprMap, in: arena)

        #expect(arena.exprType(cloned) == types.intType)
    }

    // A serialized imported-inline body can carry a `KIRExprID` with no
    // backing expression. `appendTemporary` and this fallback both derive
    // their new id from `arena.expressions.count` at the same point, so they
    // agree on the id the clone receives.
    @Test
    func testCloneOrReuseExprFallsBackToATemporaryWhenTheSourceHasNoRecordedExpression() {
        let arena = KIRArena()
        let types = TypeSystem()
        let missingSource = KIRExprID(rawValue: 999)
        var localExprMap: [KIRExprID: KIRExprID] = [:]
        let expectedID = Int32(arena.expressions.count)

        let cloned = InlineExprCloning.cloneOrReuseExpr(
            missingSource,
            localExprMap: &localExprMap,
            in: arena,
            substituteType: { _ in types.intType }
        )

        #expect(cloned.rawValue == expectedID)
        #expect(arena.expr(cloned) == .temporary(expectedID))
        #expect(arena.exprType(cloned) == types.intType)
    }
}

struct InlineLabelAllocatorTests {
    private func labelIDs(of instructions: [KIRInstruction]) -> [Int32] {
        instructions.flatMap { KIRLabelRelocation.labelIDs(of: $0) }
    }

    @Test
    func testCallerLabelsStartAboveEveryLabelTheCallerAlreadyReferences() {
        // The highest ID sits on a jump whose label is never defined in this
        // slice, so scanning only `.label` would hand it out again.
        var allocator = InlineLabelAllocator(callerBody: [
            .label(10000),
            .jump(10007),
            .returnUnit,
        ])
        #expect(allocator.allocateCallerLabel() == 10008)
        #expect(allocator.allocateCallerLabel() == 10009)
    }

    @Test
    func testCallerLabelsStartAtZeroForABodyWithoutLabels() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.returnUnit])
        #expect(allocator.allocateCallerLabel() == 0)
    }

    @Test
    func testScratchLabelsStayAboveTheFloorAndTheCallersLabels() {
        var lowLabels = InlineLabelAllocator(callerBody: [KIRInstruction.label(10)])
        #expect(lowLabels.allocateScratchLabel() == 9000)

        var highLabels = InlineLabelAllocator(callerBody: [KIRInstruction.label(12000)])
        #expect(highLabels.allocateScratchLabel() == 12001)
    }

    @Test
    func testRelocateRewritesDefinitionsAndAllThreeJumpKinds() {
        let arena = KIRArena()
        let types = TypeSystem()
        let lhs = arena.appendExpr(.intLiteral(1), type: types.intType)
        let rhs = arena.appendExpr(.intLiteral(2), type: types.intType)
        let value = arena.appendTemporary(type: types.intType)

        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        let relocated = allocator.relocate([
            .jumpIfEqual(lhs: lhs, rhs: rhs, target: 9001),
            .jumpIfNotNull(value: value, target: 9002),
            .label(9000),
            .jump(9002),
            .label(9001),
            .label(9002),
        ])

        // Sorted source IDs 9000/9001/9002 take consecutive caller IDs, so the
        // stream's branching structure is unchanged.
        #expect(relocated == [
            .jumpIfEqual(lhs: lhs, rhs: rhs, target: 10002),
            .jumpIfNotNull(value: value, target: 10003),
            .label(10001),
            .jump(10003),
            .label(10002),
            .label(10003),
        ])
        #expect(allocator.allocateCallerLabel() == 10004)
    }

    @Test
    func testRelocateLeavesLabelFreeInstructionsAndEmptyStreamsAlone() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        let instructions: [KIRInstruction] = [.nop, .returnUnit]
        #expect(allocator.relocate(instructions) == instructions)
        #expect(allocator.relocate([]) == [])
        // Neither call may consume an ID.
        #expect(allocator.allocateCallerLabel() == 10001)
    }

    @Test
    func testRelocateSharesTargetsAcrossLoopMarkersAndNonLocalReturnScopes() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(10000)])
        var mapping: [Int32: Int32] = [:]
        let value = KIRExprID(rawValue: 0)
        let relocated = allocator.relocate([
            .jump(KIRExternalLoopJump.marker(for: 9002)),
            .beginNonLocalReturnScope(value: value, target: 9002),
            .jump(9002),
            .jump(KIRExternalLoopJump.marker(for: 8999)),
            .label(9002),
            .label(Int32.min),
        ], labelMapping: &mapping)

        #expect(mapping == [Int32.min: 10001, 9002: 10002])
        #expect(relocated == [
            .jump(KIRExternalLoopJump.marker(for: 10002)),
            .beginNonLocalReturnScope(value: value, target: 10002),
            .jump(10002),
            .jump(KIRExternalLoopJump.marker(for: 8999)),
            .label(10002),
            .label(10001),
        ])
    }

    @Test
    func testRelocateAtEndOfCallerLabelRange() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(Int32.max - 2)])
        var mapping: [Int32: Int32] = [:]
        let instructions: [KIRInstruction] = [.jump(9000), .label(9000)]
        #expect(allocator.relocate(instructions, labelMapping: &mapping) == [
            .jump(Int32.max - 1), .label(Int32.max - 1),
        ])
        #expect(mapping == [9000: Int32.max - 1])
        #expect(!allocator.hasOverflowed)

        #expect(allocator.relocate(instructions, labelMapping: &mapping) == instructions)
        #expect(mapping.isEmpty)
        #expect(allocator.hasOverflowed)
    }

    @Test
    func testRelocatedExpansionsNeverShareALabelWithEachOtherOrTheCaller() throws {
        let callerBody: [KIRInstruction] = [.label(10000), .jump(10001), .label(10001)]
        var allocator = InlineLabelAllocator(callerBody: callerBody)

        // Two expansions built from the same callee body, plus the exit label
        // a non-local return needs between them.
        let calleeBody: [KIRInstruction] = [.jump(9000), .label(9000)]
        let firstRelocation = allocator.relocate(calleeBody)
        let first = try #require(firstRelocation)
        let exitLabel = allocator.allocateCallerLabel()
        let secondRelocation = allocator.relocate(calleeBody)
        let second = try #require(secondRelocation)

        let all = labelIDs(of: callerBody) + labelIDs(of: first) + [exitLabel] + labelIDs(of: second)
        let defined = (callerBody + first + second).compactMap { instruction -> Int32? in
            guard case let .label(id) = instruction else { return nil }
            return id
        } + [exitLabel]
        #expect(Set(defined).count == defined.count)
        #expect(Set(all).isSubset(of: Set(defined)))
    }

    @Test
    func testInitialisationWithInt32MaxDefinedLabelDetectsOverflowWithoutTrapping() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.label(Int32.max)])
        #expect(allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == Int32.max)
        #expect(allocator.allocateCallerLabel() == Int32.max)
    }

    @Test
    func testInitialisationWithInt32MaxReferencedLabelDetectsOverflowWithoutTrapping() {
        var allocator = InlineLabelAllocator(callerBody: [KIRInstruction.jump(Int32.max)])
        #expect(allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == Int32.max)
        #expect(allocator.allocateCallerLabel() == Int32.max)
    }

    @Test
    func testInitialisationWithMaxSupportedLabelSucceedsWithoutOverflow() {
        var allocator = InlineLabelAllocator(callerBody: [
            .label(InlineLabelAllocator.maxSupportedLabel),
            .jump(InlineLabelAllocator.maxSupportedLabel),
        ])
        #expect(!allocator.hasOverflowed)
        #expect(allocator.allocateScratchLabel() == InlineLabelAllocator.maxSupportedLabel + 1)
        #expect(allocator.allocateCallerLabel() == InlineLabelAllocator.maxSupportedLabel + 1)
        #expect(!allocator.hasOverflowed)
    }
}
#endif
