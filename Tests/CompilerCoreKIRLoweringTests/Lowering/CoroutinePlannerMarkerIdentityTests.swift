@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CoroutinePlannerMarkerIdentityTests {
    @Test
    func resumeDecisionPreservesAllSixInputFlags() throws {
        for flags in 0 ..< 64 {
            let input = LeanCoroutineResumePlanner.Input(
                isFirstBlock: flags & 1 != 0, hasTransition: flags & 2 != 0,
                hasThrownResultSlot: flags & 4 != 0, isMutexAcquisition: flags & 8 != 0,
                hasOverrideSlot: flags & 16 != 0, hasPlanSlot: flags & 32 != 0
            )
            let decision = try #require(LeanCoroutineResumePlanner.decision(input))
            #expect(decision.needsDispatcherEntry == (input.isFirstBlock || input.hasTransition))
            #expect(decision.exceptionRoute == (input.hasThrownResultSlot ? .copyIntoThrownSlot : .exitContinuationAndRethrow))
            #expect(decision.skipCancellationCheck == input.isMutexAcquisition)
            #expect(decision.slotSource == (input.hasOverrideSlot ? .override : (input.hasPlanSlot ? .plan : .none)))
        }
    }

    @Test
    func ordinaryDeclarationInSuspendBodyDoesNotCreateSuspensionPoint() throws {
        let ctx = try kirContext(from: """
        package sample
        fun suspendCoroutineUninterceptedOrReturn(x: Int): Int = x + 1
        suspend fun user(): Int = suspendCoroutineUninterceptedOrReturn(7)
        """, emit: .kirDump, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let module = try #require(ctx.kir)
        let target = try findKIRFunction(named: "suspendCoroutineUninterceptedOrReturn",
                                         in: module, interner: ctx.interner)
        let original = try findKIRFunction(named: "user", in: module, interner: ctx.interner)
        #expect(!target.isSuspend)
        #expect(original.isSuspend)
        let sourceCall = try #require(original.body.first {
            guard case let .call(symbol, _, _, _, _, _, _, _) = $0 else { return false }
            return symbol == target.symbol
        })
        guard case let .call(_, _, sourceArguments, _, _, _, _, _) = sourceCall else {
            Issue.record("Expected original selected call")
            return
        }
        let pass = CoroutineLoweringPass()
        try pass.run(module: module, ctx: makeKIRContext(from: ctx))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let retainedCalls = module.arena.declarations.compactMap { declaration -> KIRFunction? in
            guard case let .function(function) = declaration else { return nil }
            return function
        }.flatMap(\.body).compactMap { instruction -> [KIRExprID]? in
            guard case let .call(symbol, callee, arguments, _, _, _, _, _) = instruction,
                  symbol == target.symbol, callee == target.name else { return nil }
            return arguments
        }
        #expect(retainedCalls == [sourceArguments])
    }
}
