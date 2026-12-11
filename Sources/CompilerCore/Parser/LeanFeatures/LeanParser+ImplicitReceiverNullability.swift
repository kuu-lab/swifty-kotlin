import Foundation

/// Nullability encoding shared with `ImplicitReceiverNullability.lean`.
enum LeanNullabilityTag: UInt8 {
    case nonNull = 0
    case nullable = 1
    case platformType = 2

    init(_ nullability: Nullability) {
        switch nullability {
        case .nonNull:
            self = .nonNull
        case .nullable:
            self = .nullable
        case .platformType:
            self = .platformType
        }
    }
}

/// Oracle stage shared with `ImplicitReceiverNullability.lean` for the
/// compatibility question.
enum LeanImplicitReceiverCompatStage: UInt8 {
    case initial = 0
    case subtype = 1
    case typeParamShape = 2
    case bounds = 3
}

/// Host action returned by the Lean compatibility policy.
enum LeanImplicitReceiverCompatAction: UInt8 {
    case compatible = 0
    case incompatible = 1
    case needSubtype = 2
    case needTypeParamShape = 3
    case needBoundNullability = 4
}

/// Mutable host-side fact accumulator for one receiver-compatibility
/// question. Oracle fields are filled only when Lean requests that oracle,
/// preserving the production short-circuit order: the subtype query never
/// runs for a non-nullable receiver, and the upper bounds are fetched only
/// for a type-parameter declared receiver.
struct LeanImplicitReceiverCompatFacts {
    var callSiteNullability: LeanNullabilityTag = .nonNull
    var subtypeMatch = false
    var declaredIsTypeParam = false
    var boundsExhausted = false
    var boundNullability: LeanNullabilityTag = .nonNull

    func input(stage: LeanImplicitReceiverCompatStage) -> ImplicitReceiverNullabilityCompatibilityInput {
        ImplicitReceiverNullabilityCompatibilityInput(
            stage: stage.rawValue,
            callSiteNullability: callSiteNullability.rawValue,
            subtypeMatch: subtypeMatch,
            declaredIsTypeParam: declaredIsTypeParam,
            boundsExhausted: boundsExhausted,
            boundNullability: boundNullability.rawValue
        )
    }
}

/// Oracle stage shared with `ImplicitReceiverNullability.lean` for the
/// unsafe-call question.
enum LeanUnsafeImplicitReceiverCallStage: UInt8 {
    case initial = 0
    case afterSignature = 1
    case afterCompat = 2
}

/// Host action returned by the Lean unsafe-call policy.
enum LeanUnsafeImplicitReceiverCallAction: UInt8 {
    case safe = 0
    case unsafeCall = 1
    case needSignature = 2
    case needCompatibility = 3
}

/// Host-encoded name class shared with `ImplicitReceiverNullability.lean`.
/// `toString`, `hashCode` and `equals` are the `Any` members that stay
/// callable on a nullable receiver when their arity matches.
enum LeanImplicitReceiverNameClass: UInt8 {
    case other = 0
    case toString = 1
    case hashCode = 2
    case equals = 3
}

/// Mutable host-side fact accumulator for one unsafe-call question. The
/// member-extension, name and arity fields are consumed only after the
/// compatibility oracle answered, so the host fills them inside the
/// compatibility branch exactly as production evaluates them.
struct LeanUnsafeImplicitReceiverCallFacts {
    var supplyingNullability: LeanNullabilityTag = .nonNull
    var hasSignature = false
    var hasDeclaredReceiver = false
    var compatible = false
    var isMemberExtension = false
    var hasName = false
    var nameClass: LeanImplicitReceiverNameClass = .other
    var argCount: UInt64 = 0

    func input(stage: LeanUnsafeImplicitReceiverCallStage) -> UnsafeNullableImplicitReceiverCallInput {
        UnsafeNullableImplicitReceiverCallInput(
            stage: stage.rawValue,
            supplyingNullability: supplyingNullability.rawValue,
            hasSignature: hasSignature,
            hasDeclaredReceiver: hasDeclaredReceiver,
            compatible: compatible,
            isMemberExtension: isMemberExtension,
            hasName: hasName,
            nameClass: nameClass.rawValue,
            argCount: argCount
        )
    }
}

extension LeanParser {
    static func implicitReceiverCompatAction(
        facts: LeanImplicitReceiverCompatFacts,
        stage: LeanImplicitReceiverCompatStage
    ) -> LeanImplicitReceiverCompatAction {
        requireLeanResult(runWordBatch([facts.input(stage: stage)])?.first.flatMap {
            LeanImplicitReceiverCompatAction(rawValue: $0.action)
        })
    }

    static func unsafeImplicitReceiverCallAction(
        facts: LeanUnsafeImplicitReceiverCallFacts,
        stage: LeanUnsafeImplicitReceiverCallStage
    ) -> LeanUnsafeImplicitReceiverCallAction {
        requireLeanResult(runWordBatch([facts.input(stage: stage)])?.first.flatMap {
            LeanUnsafeImplicitReceiverCallAction(rawValue: $0.action)
        })
    }
}
