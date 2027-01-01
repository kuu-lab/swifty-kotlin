package enum LeanJVMTypeCheckPlanner {
    package enum MutableCollectionKind: Hashable, Sendable {
        case mutableIterable, mutableIterator, mutableCollection, mutableList, mutableSet, mutableMap

        fileprivate var wire: LeanBindings.JVMTypeCheckSelection.MutableCollectionKind {
            switch self {
            case .mutableIterable: .mutableIterable
            case .mutableIterator: .mutableIterator
            case .mutableCollection: .mutableCollection
            case .mutableList: .mutableList
            case .mutableSet: .mutableSet
            case .mutableMap: .mutableMap
            }
        }
    }

    package enum CastRoute: Hashable, Sendable {
        case runtimeToken, inlineReified, mutableUnsafeNullable, mutableUnsafeNonNull, mutableSafe
        case referenceUnsafeNullError, referenceUnsafeConvert, referenceSafeInstanceOf, unsupportedSafeCast

        fileprivate init(_ route: LeanBindings.JVMTypeCheckSelection.CastRoute) {
            switch route {
            case .runtimeToken: self = .runtimeToken
            case .inlineReified: self = .inlineReified
            case .mutableUnsafeNullable: self = .mutableUnsafeNullable
            case .mutableUnsafeNonNull: self = .mutableUnsafeNonNull
            case .mutableSafe: self = .mutableSafe
            case .referenceUnsafeNullError: self = .referenceUnsafeNullError
            case .referenceUnsafeConvert: self = .referenceUnsafeConvert
            case .referenceSafeInstanceOf: self = .referenceSafeInstanceOf
            case .unsupportedSafeCast: self = .unsupportedSafeCast
            }
        }
    }

    package enum InstanceCheckRoute: Hashable, Sendable {
        case runtimeToken, inlineReified, needReferenceFacts, mutableCollectionCheck, referenceInstanceOf, unsupported

        fileprivate init(_ route: LeanBindings.JVMTypeCheckSelection.InstanceCheckRoute) {
            switch route {
            case .runtimeToken: self = .runtimeToken
            case .inlineReified: self = .inlineReified
            case .needReferenceFacts: self = .needReferenceFacts
            case .mutableCollectionCheck: self = .mutableCollectionCheck
            case .referenceInstanceOf: self = .referenceInstanceOf
            case .unsupported: self = .unsupported
            }
        }
    }

    package struct InstanceFacts {
        package let runtimeTokenAvailable: Bool
        package let inlineReifiedAvailable: Bool
        package let mutableCollection: MutableCollectionKind?
        package let referenceFactsKnown: Bool
        package let referenceTargetSupported: Bool
        package let nullableTarget: Bool

        package init(runtimeTokenAvailable: Bool, inlineReifiedAvailable: Bool,
                     mutableCollection: MutableCollectionKind?, referenceFactsKnown: Bool,
                     referenceTargetSupported: Bool, nullableTarget: Bool) {
            self.runtimeTokenAvailable = runtimeTokenAvailable
            self.inlineReifiedAvailable = inlineReifiedAvailable
            self.mutableCollection = mutableCollection
            self.referenceFactsKnown = referenceFactsKnown
            self.referenceTargetSupported = referenceTargetSupported
            self.nullableTarget = nullableTarget
        }
    }

    package static func mutableCollectionSelection(kind: String) -> MutableCollectionKind? {
        switch kind {
        case "MutableIterable": .mutableIterable
        case "MutableIterator": .mutableIterator
        case "MutableCollection": .mutableCollection
        case "MutableList": .mutableList
        case "MutableSet": .mutableSet
        case "MutableMap": .mutableMap
        default: nil
        }
    }

    private static let castBinding = JVMCastSelectionScalar(resolve: LeanParser.resolveFeatureSymbol)
    private static let instanceCheckBinding = JVMInstanceCheckSelectionScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func cast(
        safe: Bool, hasSemanticTarget: Bool, runtimeTokenAvailable: Bool, inlineReifiedAvailable: Bool,
        mutableCollection: MutableCollectionKind?, targetNullable: Bool, objectNullable: Bool,
        referenceTargetSupported: Bool
    ) -> (route: CastRoute, inlineOperation: Int) {
        let input = JVMCastSelectionInput(
            safe: safe, hasSemanticTarget: hasSemanticTarget, runtimeTokenAvailable: runtimeTokenAvailable,
            inlineReifiedAvailable: inlineReifiedAvailable, mutableCollection: mutableCollection?.wire,
            targetNullable: targetNullable, objectNullable: objectNullable, referenceTargetSupported: referenceTargetSupported
        )
        let output = requireLeanResult(castBinding?.call(input))
        return (CastRoute(output.route), Int(output.inlineOperation))
    }

    package static func instanceCheck(_ facts: InstanceFacts) -> (route: InstanceCheckRoute, nullIsInstance: Bool) {
        let input = JVMInstanceCheckSelectionInput(
            runtimeTokenAvailable: facts.runtimeTokenAvailable, inlineReifiedAvailable: facts.inlineReifiedAvailable,
            mutableCollection: facts.mutableCollection?.wire, referenceFactsKnown: facts.referenceFactsKnown,
            referenceTargetSupported: facts.referenceTargetSupported, nullableTarget: facts.nullableTarget
        )
        let output = requireLeanResult(instanceCheckBinding?.call(input))
        return (InstanceCheckRoute(output.route), output.nullIsInstance)
    }
}
