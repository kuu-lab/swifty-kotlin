@testable import CompilerCore
import Testing

@Suite("Adapted reference target Lean migration")
struct AdaptedReferenceTargetLeanMigrationTests {
    typealias Facts = LeanAdaptedReferenceTargetPlanner.Facts
    typealias Plan = LeanAdaptedReferenceTargetPlanner.Plan

    private static func plan(_ facts: Facts) -> Plan {
        LeanAdaptedReferenceTargetPlanner.authoritativePlan(facts: facts)
    }

    @Test("target priority is source, collection, foreign, then text")
    func targetPriorityOrder() {
        var facts = Facts()
        facts.source.present = true
        facts.collection.present = true
        facts.collectionSupported = true
        facts.foreign.present = true
        facts.text.present = true
        #expect(Self.plan(facts).target == .source)
        facts.source.present = false
        #expect(Self.plan(facts).target == .collectionMap)
        facts.collectionSupported = false
        #expect(Self.plan(facts).target == .foreign)
        facts.foreign.present = false
        #expect(Self.plan(facts).target == .text)
        facts.text.present = false
        #expect(Self.plan(facts).target == .none)
    }

    @Test("unsupported collection candidate falls through to foreign")
    func unsupportedCollectionFallsThrough() {
        var facts = Facts()
        facts.collection.present = true
        facts.collectionSupported = false
        facts.foreign.present = true
        #expect(Self.plan(facts).target == .foreign)
        facts.collectionSupported = true
        #expect(Self.plan(facts).target == .collectionMap)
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

    @Test("a member extension captures both receivers")
    func memberExtensionCapturesBothReceivers() {
        var facts = Facts()
        facts.source.present = true
        facts.extensionInProgram = true
        let plan = Self.plan(facts)
        #expect(plan.member)
        #expect(plan.extensionMember)
        #expect(plan.needsBound)
        #expect(plan.needsDispatch)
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

    @Test("an inner constructor captures the enclosing instance")
    func innerConstructorCapture() {
        var facts = Facts()
        facts.source.present = true
        facts.source.isConstructor = true
        facts.source.ownerIsInner = true
        let plan = Self.plan(facts)
        #expect(plan.constructor)
        #expect(plan.innerConstructor)
        #expect(!plan.member)
        #expect(plan.needsBound)
        #expect(!plan.needsDispatch)
    }

    @Test("a static target captures nothing")
    func staticTargetCapturesNothing() {
        var facts = Facts()
        facts.source.present = true
        facts.source.isStatic = true
        let plan = Self.plan(facts)
        #expect(!plan.member)
        #expect(!plan.needsBound)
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

    @Test("the missing target diagnostic requires no method and no reference")
    func missingTargetDiagnostic() {
        var facts = Facts()
        #expect(Self.plan(facts).missingTarget)
        facts.hasReference = true
        #expect(!Self.plan(facts).missingTarget)
        facts.hasReference = false
        facts.text.present = true
        #expect(!Self.plan(facts).missingTarget)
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
