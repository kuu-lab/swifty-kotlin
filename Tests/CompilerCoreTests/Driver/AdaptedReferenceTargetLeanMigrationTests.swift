@testable import CompilerCore
import Testing

@Suite("Adapted reference target Lean migration")
struct AdaptedReferenceTargetLeanMigrationTests {
    typealias Facts = LeanAdaptedReferenceTargetPlanner.Facts
    typealias Plan = LeanAdaptedReferenceTargetPlanner.Plan

    private static func plan(_ facts: Facts) -> Plan {
        LeanAdaptedReferenceTargetPlanner.authoritativePlan(facts: facts)
    }

    @Test("a plain member captures only the bound receiver")
    func memberCapturesBoundOnly() {
        var facts = Facts()
        facts.source.present = true
        let plan = Self.plan(facts)
        #expect(plan.member)
        #expect(!plan.constructor)
        #expect(plan.needsBound)
        #expect(!plan.needsDispatch)
    }

    @Test("a non-member extension captures the bound receiver without dispatch")
    func extensionCapturesBoundWithoutDispatch() {
        var facts = Facts()
        facts.source.present = true
        facts.source.isStatic = true
        facts.extensionInProgram = true
        let plan = Self.plan(facts)
        #expect(!plan.member)
        #expect(plan.extensionMember)
        #expect(plan.needsBound)
        #expect(!plan.needsDispatch)
    }

    @Test("unbound references never capture the bound receiver")
    func unboundCapturesNothing() {
        var facts = Facts()
        facts.source.present = true
        facts.extensionInProgram = true
        facts.unbound = true
        let plan = Self.plan(facts)
        #expect(!plan.needsBound)
        #expect(plan.needsDispatch)
    }

    @Test("candidate facts of non-selected targets do not leak into the plan")
    func nonSelectedCandidateFactsAreDead() {
        var facts = Facts()
        facts.source.present = true
        facts.source.isStatic = true
        facts.foreign.present = true
        facts.foreign.isConstructor = true
        facts.foreign.ownerIsInner = true
        let plan = Self.plan(facts)
        #expect(plan.target == .source)
        #expect(!plan.constructor)
        #expect(!plan.innerConstructor)
        facts.source.present = false
        let foreignPlan = Self.plan(facts)
        #expect(foreignPlan.target == .foreign)
        #expect(foreignPlan.constructor)
        #expect(foreignPlan.innerConstructor)
    }
}
