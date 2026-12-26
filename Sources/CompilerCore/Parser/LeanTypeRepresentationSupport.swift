import Foundation

/// Planner for the ABI boxing/unboxing necessity decision (KUU-4859).
public enum LeanBoxingDecisionPlanner {
    public static let catAnyOrNullableAny = 0
    public static let catNonValueClassReference = 1
    public static let catTypeParam = 2
    public static let catPrimitiveNullable = 3
    public static let catPrimitiveNonNull = 4
    public static let catOther = 5

    public static func primitiveEncoding(_ primitive: PrimitiveType) -> Int {
        Int(primitive.transportOrdinal)
    }

    public static func decisions(
        sourceCategory: Int,
        sourcePrimitive: Int,
        targetIsPrimitiveNonNull: Bool,
        targetPrimitive: Int,
        targetIsPrimitiveNullable: Bool,
        targetIsNonNullStringStruct: Bool
    ) -> (unbox: Bool, boxForCopy: Bool) {
        let input = BoxingDecisionInput(
            sourceCategory: UInt64(sourceCategory), sourcePrimitive: UInt64(sourcePrimitive),
            targetIsPrimitiveNonNull: targetIsPrimitiveNonNull, targetPrimitive: UInt64(targetPrimitive),
            targetIsPrimitiveNullable: targetIsPrimitiveNullable, targetIsNonNullStringStruct: targetIsNonNullStringStruct
        )
        guard let verdicts = LeanParser.bindings?.scalars.boxingDecision.call(input) else {
            preconditionFailure("LeanBoxingDecisionPlanner did not return a valid result")
        }
        return (verdicts.unbox, verdicts.boxForCopy)
    }

    static func functionValueBoxSatisfiesExpectedABI(
        _ box: FunctionType,
        expected: FunctionType,
        isErasedParameter: (TypeID) -> Bool,
        isNonNullValueReturn: (TypeID) -> Bool,
        boxedReturnType: (TypeID, TypeID) -> TypeID?
    ) -> Bool {
        let shapeInput = FunctionValueBoxShapeInput(
            boxIsSuspend: box.isSuspend,
            expectedIsSuspend: expected.isSuspend,
            boxContextCount: UInt64(box.contextReceivers.count),
            expectedContextCount: UInt64(expected.contextReceivers.count),
            boxHasReceiver: box.receiver != nil,
            expectedHasReceiver: expected.receiver != nil,
            boxParameterCount: UInt64(box.params.count),
            expectedParameterCount: UInt64(expected.params.count)
        )
        guard let scalars = LeanParser.bindings?.scalars,
              let shape = scalars.functionValueBoxShape.call(shapeInput)
        else {
            preconditionFailure("Lean function value box ABI shape decision failed")
        }
        guard shape.compatible else { return false }

        let boxParameters = box.contextReceivers + (box.receiver.map { [$0] } ?? []) + box.params
        let expectedParameters = expected.contextReceivers + (expected.receiver.map { [$0] } ?? []) + expected.params
        for (boxParameter, expectedParameter) in zip(boxParameters, expectedParameters) {
            let input = FunctionValueBoxParameterInput(
                expectedIsErased: isErasedParameter(expectedParameter),
                boxTypeID: UInt32(bitPattern: boxParameter.rawValue),
                expectedTypeID: UInt32(bitPattern: expectedParameter.rawValue)
            )
            guard let parameter = scalars.functionValueBoxParameter.call(input) else {
                preconditionFailure("Lean function value box ABI parameter decision failed")
            }
            guard parameter.compatible else { return false }
        }

        let input = FunctionValueBoxReturnInput(boxIsNonNullValue: isNonNullValueReturn(box.returnType))
        guard let result = scalars.functionValueBoxReturn.call(input) else {
            preconditionFailure("Lean function value box ABI return decision failed")
        }
        let compatibleWithoutBox = result.compatibleWithoutBox
        let compatibleWithBox = result.compatibleWithBox
        guard compatibleWithoutBox != compatibleWithBox else { return compatibleWithoutBox }
        return boxedReturnType(box.returnType, expected.returnType) == nil ? compatibleWithoutBox : compatibleWithBox
    }
}

public enum LeanNullAssertPlanner {
    public struct Input: Equatable, Sendable {
        public var probeCannotBeNull: Bool
        public var hasMessage: Bool
        public var hasPrimitiveUnbox: Bool
        public var hasValueClassUnbox: Bool

        public init(probeCannotBeNull: Bool, hasMessage: Bool, hasPrimitiveUnbox: Bool, hasValueClassUnbox: Bool) {
            self.probeCannotBeNull = probeCannotBeNull
            self.hasMessage = hasMessage
            self.hasPrimitiveUnbox = hasPrimitiveUnbox
            self.hasValueClassUnbox = hasValueClassUnbox
        }

    }

    public enum ProbeRoute: UInt64, Equatable, Sendable {
        case skipProbe = 0
        case notnull = 1
        case notnullMsg = 2
    }

    public enum ResultRoute: UInt64, Equatable, Sendable {
        case copyOperand = 0
        case primitiveUnbox = 1
        case valueClassUnbox = 2
    }

    public struct Decision: Equatable, Sendable {
        public let probeRoute: ProbeRoute
        public let resultRoute: ResultRoute
    }

    public static func decision(_ input: Input) -> Decision? {
        guard let encoded = LeanParser.nullAssertDecision(
            probeCannotBeNull: input.probeCannotBeNull, hasMessage: input.hasMessage,
            hasPrimitiveUnbox: input.hasPrimitiveUnbox, hasValueClassUnbox: input.hasValueClassUnbox
        ) else { return nil }
        let probe: ProbeRoute = switch encoded.probeRoute {
        case .skipProbe: .skipProbe
        case .notnull: .notnull
        case .notnullMsg: .notnullMsg
        }
        let result: ResultRoute = switch encoded.resultRoute {
        case .copyOperand: .copyOperand
        case .primitiveUnbox: .primitiveUnbox
        case .valueClassUnbox: .valueClassUnbox
        }
        return Decision(probeRoute: probe, resultRoute: result)
    }


    public static func authoritativeDecision(_ input: Input) -> Decision {
        requireLeanResult(decision(input))
    }
}

public enum LeanPhysicalTypeLowering {
    public enum PhysicalRepr: UInt64, Equatable, Sendable {
        case int64Scalar = 0
        case stringStructAggregate = 1
    }

    public enum StringField: UInt64, Equatable, Sendable {
        case data = 0
        case length = 1
        case byteCount = 2
        case hash = 3
    }

    public static func physicalRepr(isStringStruct: Bool) -> PhysicalRepr? {
        guard let repr = LeanParser.physicalReprTag(isStringStruct: isStringStruct) else { return nil }
        return switch repr {
        case .int64Scalar: .int64Scalar
        case .stringStructAggregate: .stringStructAggregate
        }
    }


    public static func authoritativeRepr(isStringStruct: Bool) -> PhysicalRepr {
        requireLeanResult(physicalRepr(isStringStruct: isStringStruct))
    }

    public static func usesIntegerZero(isStringStruct: Bool) -> Bool {
        authoritativeRepr(isStringStruct: isStringStruct) == .int64Scalar
    }

    public static func fieldIndex(_ field: StringField) -> Int? {
        let leanField: LeanBindings.StringField = switch field {
        case .data: .data
        case .length: .length
        case .byteCount: .byteCount
        case .hash: .hash
        }
        guard let index = LeanParser.physicalFieldIndexTag(field: leanField), index <= 3 else { return nil }
        return Int(index)
    }


    public static func authoritativeFieldIndex(_ field: StringField) -> Int {
        requireLeanResult(fieldIndex(field))
    }
}

public enum LeanValueClassCarrierPlanner {
    public enum Choice {
        case eraseUnderlying
        case nullableReferenceUnderlying
        case keepBoxed
    }

    public static func choice(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Choice? {
        LeanParser.valueClassCarrier(nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable).map {
            switch $0 {
            case 0: return .eraseUnderlying
            case 1: return .nullableReferenceUnderlying
            default: return .keepBoxed
            }
        }
    }

    public static func authoritativeChoice(nullable: Bool, underlyingIsReference: Bool, underlyingIsNullable: Bool) -> Choice {
        requireLeanResult(choice(nullable: nullable, underlyingIsReference: underlyingIsReference, underlyingIsNullable: underlyingIsNullable))
    }
}

public enum LeanValueClassReadPlanner {
    public struct Input: Equatable, Sendable {
        public var executingConstructorThis: Bool
        public var valueClassReceiver: Bool
        public var nullableUnderlyingReceiver: Bool
        public var nullableUnderlyingRepresentation: Bool
        public var primitivePayloadUnbox: Bool
        public var nullableReferenceBackedReceiver: Bool
        public var nonNullValueClassReceiver: Bool
        public var receiverAlreadyRawPayload: Bool

        public init(
            executingConstructorThis: Bool,
            valueClassReceiver: Bool,
            nullableUnderlyingReceiver: Bool,
            nullableUnderlyingRepresentation: Bool,
            primitivePayloadUnbox: Bool,
            nullableReferenceBackedReceiver: Bool,
            nonNullValueClassReceiver: Bool,
            receiverAlreadyRawPayload: Bool
        ) {
            self.executingConstructorThis = executingConstructorThis
            self.valueClassReceiver = valueClassReceiver
            self.nullableUnderlyingReceiver = nullableUnderlyingReceiver
            self.nullableUnderlyingRepresentation = nullableUnderlyingRepresentation
            self.primitivePayloadUnbox = primitivePayloadUnbox
            self.nullableReferenceBackedReceiver = nullableReferenceBackedReceiver
            self.nonNullValueClassReceiver = nonNullValueClassReceiver
            self.receiverAlreadyRawPayload = receiverAlreadyRawPayload
        }

    }

    public enum Action: UInt64, Equatable, Sendable {
        case keepRuntimeRead = 0
        case copyNullableUnderlyingRawPayload = 1
        case normalizePrimitivePayload = 2
        case unboxNullableReferenceBox = 3
        case copyPayload = 4
    }

    public struct Plan: Equatable, Sendable {
        public let action: Action
        public let usesZeroClassID: Bool

        public var marksRawPayload: Bool {
            action == .copyNullableUnderlyingRawPayload
                || (action == .copyPayload && nonNullCopyMarksRawPayload)
        }

        private let nonNullCopyMarksRawPayload: Bool

        init(action: Action, usesZeroClassID: Bool, nonNullCopyMarksRawPayload: Bool) {
            self.action = action
            self.usesZeroClassID = usesZeroClassID
            self.nonNullCopyMarksRawPayload = nonNullCopyMarksRawPayload
        }
    }

    public static func plan(_ input: Input) -> Plan? {
        guard let encoded = LeanParser.valueClassReadPlan(
            executingConstructorThis: input.executingConstructorThis,
            valueClassReceiver: input.valueClassReceiver,
            nullableUnderlyingReceiver: input.nullableUnderlyingReceiver,
            nullableUnderlyingRepresentation: input.nullableUnderlyingRepresentation,
            primitivePayloadUnbox: input.primitivePayloadUnbox,
            nullableReferenceBackedReceiver: input.nullableReferenceBackedReceiver,
            nonNullValueClassReceiver: input.nonNullValueClassReceiver,
            receiverAlreadyRawPayload: input.receiverAlreadyRawPayload
        ) else { return nil }
        let action: Action = switch encoded.action {
        case .keepRuntimeRead: .keepRuntimeRead
        case .copyNullableUnderlyingRawPayload: .copyNullableUnderlyingRawPayload
        case .normalizePrimitivePayload: .normalizePrimitivePayload
        case .unboxNullableReferenceBox: .unboxNullableReferenceBox
        case .copyPayload: .copyPayload
        }
        return Plan(
            action: action,
            usesZeroClassID: encoded.usesZeroClassID,
            nonNullCopyMarksRawPayload: input.nonNullValueClassReceiver
        )
    }


    public static func authoritativePlan(_ input: Input) -> Plan {
        requireLeanResult(plan(input))
    }
}
