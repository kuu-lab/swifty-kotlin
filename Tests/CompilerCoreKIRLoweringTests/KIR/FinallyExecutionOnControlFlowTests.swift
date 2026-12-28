#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct FinallyExecutionOnControlFlowTests {

    @Test func testReturnInsideTryFinallyInlinesFinallyBeforeReturn() throws {
        let source = """
        fun cleanup(): Unit {}
        fun compute(): Int {
            try {
                return 42
            } finally {
                cleanup()
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "compute", in: module, interner: ctx.interner)

        let cleanup = try findKIRFunction(named: "cleanup", in: module, interner: ctx.interner)
        let cleanupCallIndices = kirCalls(to: cleanup.symbol, in: body).map(\.index)
        let returnValueIndices = body.indices.filter { index in
            if case .returnValue = body[index] { return true }
            return false
        }

        #expect(
            cleanupCallIndices.count >= 1,
            "Expected at least one inlined cleanup() call for finally block"
        )
        #expect(
            returnValueIndices.count >= 1,
            "Expected at least one returnValue instruction"
        )

        let hasCleanupBeforeReturn = cleanupCallIndices.contains { cleanupIndex in
            returnValueIndices.contains { returnIndex in
                cleanupIndex < returnIndex
            }
        }
        #expect(
            hasCleanupBeforeReturn,
            "finally block (cleanup()) must execute before returnValue"
        )
    }

    @Test func testReturnUnitInsideTryFinallyInlinesFinallyBeforeReturn() throws {
        let source = """
        fun cleanup(): Unit {}
        fun doWork(): Unit {
            try {
                return
            } finally {
                cleanup()
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "doWork", in: module, interner: ctx.interner)

        let cleanup = try findKIRFunction(named: "cleanup", in: module, interner: ctx.interner)
        let cleanupCallIndices = kirCalls(to: cleanup.symbol, in: body).map(\.index)
        let returnUnitIndices = body.indices.filter { index in
            if case .returnUnit = body[index] { return true }
            return false
        }

        #expect(
            cleanupCallIndices.count >= 1,
            "Expected at least one inlined cleanup() for finally on return unit"
        )

        let hasCleanupBeforeReturn = cleanupCallIndices.contains { cleanupIndex in
            returnUnitIndices.contains { returnIndex in
                cleanupIndex < returnIndex
            }
        }
        #expect(
            hasCleanupBeforeReturn,
            "finally block (cleanup()) must execute before returnUnit"
        )
    }

    @Test func testReturnBareLocalInsideTryFinallyDoesNotObserveFinallyMutation() throws {
        let source = """
        fun f4(): Int {
            var i = 0
            try {
                i = 1
                return i
            } finally {
                i = 99
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "f4", in: module, interner: ctx.interner)

        let ninetyNineExprs: Set<KIRExprID> = Set(body.compactMap { instr -> KIRExprID? in
            guard case let .constValue(result, value) = instr, value == .intLiteral(99) else { return nil }
            return result
        })
        let iStorageRegisters: [KIRExprID] = body.compactMap { instr -> KIRExprID? in
            guard case let .copy(from, to) = instr, ninetyNineExprs.contains(from) else { return nil }
            return to
        }
        #expect(!iStorageRegisters.isEmpty, "Expected to find the copy lowering `i = 99` in the finally block")

        let returnValueOperands: [KIRExprID] = body.compactMap { instr -> KIRExprID? in
            guard case let .returnValue(value) = instr else { return nil }
            return value
        }
        #expect(!returnValueOperands.isEmpty, "Expected at least one returnValue instruction")

        for iStorage in iStorageRegisters {
            #expect(
                !returnValueOperands.contains(iStorage),
                "returnValue must not alias `i`'s storage register, or it would observe the finally's `i = 99` mutation"
            )
        }
    }

    @Test func testBreakInsideTryFinallyInlinesFinallyBeforeBreak() throws {
        let source = """
        fun cleanup(): Unit {}
        fun loopWithBreak(): Unit {
            while (true) {
                try {
                    break
                } finally {
                    cleanup()
                }
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "loopWithBreak", in: module, interner: ctx.interner)

        let firstLabelIndex = body.firstIndex(where: { if case .label = $0 { return true }; return false })
        var conditionLabel: Int32?
        if let idx = firstLabelIndex, case let .label(l) = body[idx] {
            conditionLabel = l
        }

        let cleanup = try findKIRFunction(named: "cleanup", in: module, interner: ctx.interner)
        let cleanupCallIndices = kirCalls(to: cleanup.symbol, in: body).map(\.index)

        let breakJumpIndices = body.indices.filter { index in
            guard case let .jump(target) = body[index] else { return false }
            return target != conditionLabel
        }

        #expect(
            cleanupCallIndices.count >= 1,
            "Expected at least one inlined cleanup() call for finally block on break"
        )
        #expect(
            breakJumpIndices.count >= 1,
            "Expected at least one jump instruction for break"
        )

        let hasCleanupBeforeBreakJump = cleanupCallIndices.contains { cleanupIndex in
            breakJumpIndices.contains { jumpIndex in
                cleanupIndex < jumpIndex
            }
        }
        #expect(
            hasCleanupBeforeBreakJump,
            "finally block (cleanup()) must execute before the break jump"
        )
    }

    @Test func testContinueInsideTryFinallyInlinesFinallyBeforeContinue() throws {
        let source = """
        fun cleanup(): Unit {}
        fun counter(): Boolean = false
        fun loopWithContinue(): Unit {
            while (counter()) {
                try {
                    continue
                } finally {
                    cleanup()
                }
            }
        }
        """
        let ctx = try kirContext(from: source, includeStdlib: true)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "loopWithContinue", in: module, interner: ctx.interner)

        var conditionLabel: Int32?
        for instr in body {
            if case let .label(l) = instr {
                conditionLabel = l
                break
            }
        }

        let cleanup = try findKIRFunction(named: "cleanup", in: module, interner: ctx.interner)
        let cleanupCallIndices = kirCalls(to: cleanup.symbol, in: body).map(\.index)

        let continueJumpIndices: [Int]
        if let target = conditionLabel {
            continueJumpIndices = body.indices.filter { index in
                guard case let .jump(dest) = body[index] else { return false }
                return dest == target
            }
        } else {
            continueJumpIndices = body.indices.filter { index in
                if case .jump = body[index] { return true }
                return false
            }
        }

        #expect(
            cleanupCallIndices.count >= 1,
            "Expected at least one inlined cleanup() call for finally block on continue"
        )
        #expect(
            continueJumpIndices.count >= 1,
            "Expected at least one jump instruction for continue"
        )

        let hasCleanupBeforeContinueJump = cleanupCallIndices.contains { cleanupIndex in
            continueJumpIndices.contains { jumpIndex in
                cleanupIndex < jumpIndex
            }
        }
        #expect(
            hasCleanupBeforeContinueJump,
            "finally block (cleanup()) must execute before the continue jump"
        )
    }

    @Test func testBreakAndContinueInsideTryFinallyHaveNoNormalFinallySuccessor() throws {
        let source = """
        fun breakThroughTryFinally() {
            var total = 0
            while (true) {
                try { total = 1; break }
                finally { total = 10 }
            }
        }

        fun continueThroughTryFinally() {
            var total = 0
            var remaining = 1
            while (remaining > 0) {
                try { remaining = 0; continue }
                finally { total = 10 }
            }
        }
        """

        let ctx = try kirContext(from: source, includeStdlib: false)

        let module = try #require(ctx.kir)
        for functionName in ["breakThroughTryFinally", "continueThroughTryFinally"] {
            let body = try findKIRFunctionBody(named: functionName, in: module, interner: ctx.interner)
            #expect(
                unconditionalJumpCountInsideFirstFinallyGuard(body) == 1,
                "The try body must contain only its break/continue jump, with no normal jump to finally"
            )
        }
    }

    private func unconditionalJumpCountInsideFirstFinallyGuard(_ body: [KIRInstruction]) -> Int {
        var guardDepth = 0
        var foundGuard = false
        var jumpCount = 0
        for instruction in body {
            switch instruction {
            case .beginFinallyGuard:
                foundGuard = true
                guardDepth += 1
            case .endFinallyGuard:
                guardDepth -= 1
                if foundGuard, guardDepth == 0 {
                    return jumpCount
                }
            case .jump where foundGuard:
                jumpCount += 1
            default:
                break
            }
        }
        return 0
    }

    @Test func testFinallyBlockStackPushPopSymmetry() {
        let ctx = KIRLoweringContext()
        #expect(ctx.enclosingFinallyBlocks().isEmpty)

        let expr1 = ExprID(rawValue: 100)
        let expr2 = ExprID(rawValue: 200)
        ctx.pushFinallyBlock(expr1)
        ctx.pushFinallyBlock(expr2)
        #expect(ctx.enclosingFinallyBlocks().count == 2)

        let popped = ctx.popFinallyBlock()
        #expect(popped == expr2)
        #expect(ctx.enclosingFinallyBlocks().count == 1)

        let popped2 = ctx.popFinallyBlock()
        #expect(popped2 == expr1)
        #expect(ctx.enclosingFinallyBlocks().isEmpty)
    }

    @Test func testResetScopeForFunctionClearsFinallyBlockStack() {
        let ctx = KIRLoweringContext()
        ctx.pushFinallyBlock(ExprID(rawValue: 50))
        ctx.resetScopeForFunction()
        #expect(ctx.enclosingFinallyBlocks().isEmpty)
    }

    @Test func testScopeSaveRestorePreservesFinallyBlockStack() {
        let ctx = KIRLoweringContext()
        let expr1 = ExprID(rawValue: 42)
        ctx.pushFinallyBlock(expr1)

        let snapshot = ctx.saveScope()
        ctx.resetScopeForFunction()
        #expect(ctx.enclosingFinallyBlocks().isEmpty)

        ctx.restoreScope(snapshot)
        #expect(ctx.enclosingFinallyBlocks().count == 1)
        #expect(ctx.enclosingFinallyBlocks().first == expr1)
    }

    @Test func testLoopLabelsPreferNearestLocalAndOnlyPermittedEnclosingTargets() {
        let ctx = KIRLoweringContext()
        let interner = StringInterner()
        let outer = interner.intern("outer")
        let shadowed = interner.intern("shadowed")
        let missing = interner.intern("missing")
        ctx.enclosingLoopControlStack = [
            (continueLabel: 100, breakLabel: 101, name: outer),
            (continueLabel: 110, breakLabel: 111, name: shadowed),
            (continueLabel: 120, breakLabel: 121, name: shadowed),
        ]
        ctx.pushLoopControl(continueLabel: 200, breakLabel: 201, name: shadowed)
        ctx.pushLoopControl(continueLabel: 210, breakLabel: 211, name: shadowed)
        ctx.pushLoopControl(continueLabel: 220, breakLabel: 221, name: nil)

        func expectLabels(_ name: InternedString?, expectedBreak: Int32?, expectedContinue: Int32?) {
            #expect(ctx.breakLabel(for: name) == expectedBreak)
            #expect(ctx.continueLabel(for: name) == expectedContinue)
        }
        expectLabels(nil, expectedBreak: 221, expectedContinue: 220)
        expectLabels(shadowed, expectedBreak: 211, expectedContinue: 210)
        expectLabels(outer, expectedBreak: nil, expectedContinue: nil)
        expectLabels(missing, expectedBreak: nil, expectedContinue: nil)

        ctx.currentLambdaAllowsNonLocalBreakContinue = true
        expectLabels(outer, expectedBreak: -101, expectedContinue: -100)
        expectLabels(shadowed, expectedBreak: 211, expectedContinue: 210)
        ctx.popLoopControl()
        ctx.popLoopControl()
        expectLabels(shadowed, expectedBreak: 201, expectedContinue: 200)
        ctx.popLoopControl()
        expectLabels(nil, expectedBreak: -121, expectedContinue: -120)
        expectLabels(shadowed, expectedBreak: -121, expectedContinue: -120)
        expectLabels(missing, expectedBreak: nil, expectedContinue: nil)

        ctx.currentLambdaAllowsNonLocalBreakContinue = false
        expectLabels(nil, expectedBreak: nil, expectedContinue: nil)
        expectLabels(shadowed, expectedBreak: nil, expectedContinue: nil)
    }

    @Test func testFilteredFinallyBlocksLowerInnerFirstWithOriginalStackIndices() {
        let fixture = makeKIRDirectLoweringFixture()
        let ctx = fixture.driver.ctx
        let outer = appendTypedExpr(.intLiteral(1, makeRange()), type: fixture.types.intType, fixture: fixture)
        let middle = appendTypedExpr(.intLiteral(2, makeRange()), type: fixture.types.intType, fixture: fixture)
        let inner = appendTypedExpr(.intLiteral(3, makeRange()), type: fixture.types.intType, fixture: fixture)
        ctx.pushFinallyBlock(outer)
        ctx.pushLoopControl(continueLabel: 100, breakLabel: 101, name: nil)
        ctx.pushFinallyBlock(middle)
        ctx.pushFinallyBlock(inner)

        let shared = fixture.makeShared()
        var instructions: [KIRInstruction] = []
        fixture.driver.exprLowerer.inlineFinallyBlocksForBreakOrContinue(
            label: nil, ast: shared.ast, sema: shared.sema, arena: shared.arena,
            interner: shared.interner, propertyConstantInitializers: shared.propertyConstantInitializers,
            instructions: &instructions
        )
        let skips = instructions.compactMap { instruction -> Int? in
            if case let .beginFinallyCleanup(skipping) = instruction { return skipping }
            return nil
        }
        let literals = instructions.compactMap { instruction -> Int64? in
            if case let .constValue(_, .intLiteral(value)) = instruction { return value }
            return nil
        }
        #expect(skips == [1, 2])
        #expect(literals == [3, 2])
        #expect(ctx.enclosingFinallyBlocks() == [outer, middle, inner])
    }

    @Test func testFinallyBlockScopeFilteringSkipsInnerTryForBreak() {
        let ctx = KIRLoweringContext()
        ctx.pushLoopControl(continueLabel: 100, breakLabel: 101, name: nil)
        ctx.pushFinallyBlock(ExprID(rawValue: 42))

        let targetDepth = ctx.breakTargetLoopDepth(for: nil)
        let blocks = ctx.enclosingFinallyBlocksForBreakOrContinue(targetLoopDepth: targetDepth)
        #expect(blocks.count == 1, "break exiting try scope should inline the finally block")

        ctx.popFinallyBlock()
        ctx.popLoopControl()
    }

    @Test func testFinallyBlockScopeFilteringSkipsWhenLoopInsideTry() {
        let ctx = KIRLoweringContext()
        ctx.pushFinallyBlock(ExprID(rawValue: 42))
        ctx.pushLoopControl(continueLabel: 200, breakLabel: 201, name: nil)

        let targetDepth = ctx.breakTargetLoopDepth(for: nil)
        let blocks = ctx.enclosingFinallyBlocksForBreakOrContinue(targetLoopDepth: targetDepth)
        #expect(blocks.count == 0, "break inside try scope should NOT inline the finally block")

        ctx.popLoopControl()
        ctx.popFinallyBlock()
    }
}
#endif
