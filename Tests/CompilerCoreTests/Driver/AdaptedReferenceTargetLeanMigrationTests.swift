import Foundation
@testable import CompilerCore
import Testing

@Suite("Adapted reference target Lean migration")
struct AdaptedReferenceTargetLeanMigrationTests {
    typealias Facts = LeanAdaptedReferenceTargetPlanner.Facts
    typealias Plan = LeanAdaptedReferenceTargetPlanner.Plan
    typealias TargetKind = LeanAdaptedReferenceTargetPlanner.TargetKind

    private static func plan(_ facts: Facts) -> Plan {
        LeanAdaptedReferenceTargetPlanner.authoritativePlan(facts: facts)
    }

    @Test("randomized fact rows match the legacy decision chain")
    func randomizedParityWithLegacyChain() {
        var state: UInt64 = 6364136223846793005
        func nextRandom() -> UInt64 {
            state ^= state << 13
            state ^= state >> 7
            state ^= state << 17
            return state
        }
        func randomCandidate() -> LeanAdaptedReferenceTargetPlanner.CandidateFacts {
            var candidate = LeanAdaptedReferenceTargetPlanner.CandidateFacts()
            candidate.present = nextRandom() % 2 == 0
            candidate.isConstructor = nextRandom() % 3 == 0
            candidate.isStatic = nextRandom() % 3 == 0
            candidate.ownerIsInner = nextRandom() % 3 == 0
            return candidate
        }
        for _ in 0 ..< 512 {
            var facts = Facts()
            facts.source = randomCandidate()
            facts.collection = randomCandidate()
            facts.collectionSupported = nextRandom() % 2 == 0
            facts.foreign = randomCandidate()
            facts.text = randomCandidate()
            facts.hasReference = nextRandom() % 2 == 0
            facts.extensionInProgram = nextRandom() % 3 == 0
            facts.extensionInImports = nextRandom() % 3 == 0
            facts.textExtensionReceiver = nextRandom() % 3 == 0
            facts.unbound = nextRandom() % 2 == 0
            #expect(Self.plan(facts) == LeanAdaptedReferenceTargetPlanner.legacyPlan(facts: facts))
        }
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

private extension LeanAdaptedReferenceTargetPlanner {
    static func legacyPlan(facts: Facts) -> Plan {
        let target: TargetKind
        if facts.source.present {
            target = .source
        } else if facts.collection.present && facts.collectionSupported {
            target = .collectionMap
        } else if facts.foreign.present {
            target = .foreign
        } else if facts.text.present {
            target = .text
        } else {
            target = .none
        }
        let candidate: CandidateFacts
        switch target {
        case .source: candidate = facts.source
        case .collectionMap: candidate = facts.collection
        case .foreign: candidate = facts.foreign
        case .text: candidate = facts.text
        case .none: candidate = CandidateFacts()
        }
        let constructor = candidate.present && candidate.isConstructor
        let member = candidate.present && !candidate.isStatic && !constructor
        let extensionMember = facts.extensionInProgram || facts.extensionInImports || facts.textExtensionReceiver
        let innerConstructor = constructor && candidate.ownerIsInner
        return Plan(
            target: target,
            constructor: constructor,
            member: member,
            extensionMember: extensionMember,
            innerConstructor: innerConstructor,
            needsBound: !facts.unbound && (member || extensionMember || innerConstructor),
            needsDispatch: member && extensionMember,
            missingTarget: target == .none && !facts.hasReference
        )
    }
}
