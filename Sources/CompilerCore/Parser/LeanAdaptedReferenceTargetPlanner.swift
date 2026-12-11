import Foundation

enum LeanAdaptedReferenceTargetPlanner {
    enum TargetKind: UInt8 {
        case none = 0
        case source = 1
        case collectionMap = 2
        case foreign = 3
        case text = 4
    }

    struct CandidateFacts: Equatable {
        var present = false
        var isConstructor = false
        var isStatic = false
        var ownerIsInner = false
    }

    struct Facts: Equatable {
        var source = CandidateFacts()
        var collection = CandidateFacts()
        var collectionSupported = false
        var foreign = CandidateFacts()
        var text = CandidateFacts()
        var hasReference = false
        var extensionInProgram = false
        var extensionInImports = false
        var textExtensionReceiver = false
        var unbound = false
    }

    struct Plan: Equatable {
        let target: TargetKind
        let constructor: Bool
        let member: Bool
        let extensionMember: Bool
        let innerConstructor: Bool
        let needsBound: Bool
        let needsDispatch: Bool
        let missingTarget: Bool
    }

    static func plan(facts: Facts) -> Plan? {
        guard let output = LeanParser.adaptedReferenceTarget(AdaptedReferenceTargetInput(
            sourcePresent: facts.source.present,
            sourceConstructor: facts.source.isConstructor,
            sourceStatic: facts.source.isStatic,
            sourceOwnerInner: facts.source.ownerIsInner,
            collectionPresent: facts.collection.present,
            collectionConstructor: facts.collection.isConstructor,
            collectionStatic: facts.collection.isStatic,
            collectionOwnerInner: facts.collection.ownerIsInner,
            collectionSupported: facts.collectionSupported,
            foreignPresent: facts.foreign.present,
            foreignConstructor: facts.foreign.isConstructor,
            foreignStatic: facts.foreign.isStatic,
            foreignOwnerInner: facts.foreign.ownerIsInner,
            textPresent: facts.text.present,
            textConstructor: facts.text.isConstructor,
            textStatic: facts.text.isStatic,
            textOwnerInner: facts.text.ownerIsInner,
            hasReference: facts.hasReference,
            extensionInProgram: facts.extensionInProgram,
            extensionInImports: facts.extensionInImports,
            textExtensionReceiver: facts.textExtensionReceiver,
            unbound: facts.unbound
        )), let target = TargetKind(rawValue: output.target) else { return nil }
        return Plan(
            target: target,
            constructor: output.constructor,
            member: output.member,
            extensionMember: output.extensionMember,
            innerConstructor: output.innerConstructor,
            needsBound: output.needsBound,
            needsDispatch: output.needsDispatch,
            missingTarget: output.missingTarget
        )
    }

    static func authoritativePlan(facts: Facts) -> Plan {
        requireLeanResult(plan(facts: facts))
    }
}
