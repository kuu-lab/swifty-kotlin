#if canImport(Testing)
@testable import CompilerCore
import Testing

@Suite
struct FinallyInstructionPlanTests {
    @Test
    func guardRequirementMatchesInstructionKinds() {
        for kind in LeanFinallyInstructionPlanner.Kind.allCases {
            let plan = LeanFinallyInstructionPlanner.plan(kinds: [kind], hasOuterHandler: false)
            #expect(plan.requiresGuard == (kind != .other))
        }
    }

    @Test
    func emptyAndNonThrowingSequencesSkipGuard() {
        for kinds in [[], [.other], [.other, .other, .other]] as [[LeanFinallyInstructionPlanner.Kind]] {
            let plan = LeanFinallyInstructionPlanner.plan(kinds: kinds, hasOuterHandler: false)
            #expect(!plan.requiresGuard)
            #expect(!plan.routesToOuterHandler)
        }
    }

    @Test
    func outerHandlerAvailabilitySelectsTransferOrRethrow() {
        let kinds: [LeanFinallyInstructionPlanner.Kind] = [.call, .other, .rethrow]
        let outerPlan = LeanFinallyInstructionPlanner.plan(kinds: kinds, hasOuterHandler: true)
        let rethrowPlan = LeanFinallyInstructionPlanner.plan(kinds: kinds, hasOuterHandler: false)

        #expect(outerPlan.requiresGuard)
        #expect(outerPlan.routesToOuterHandler)
        #expect(rethrowPlan.requiresGuard)
        #expect(!rethrowPlan.routesToOuterHandler)
    }
}
#endif
