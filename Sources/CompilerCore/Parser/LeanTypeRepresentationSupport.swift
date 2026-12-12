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
        switch primitive {
        case .boolean: return 0
        case .char: return 1
        case .int: return 2
        case .long: return 3
        case .float: return 4
        case .double: return 5
        case .uint: return 6
        case .ulong: return 7
        case .ubyte: return 8
        case .ushort: return 9
        case .byte: return 10
        case .short: return 11
        }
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
        guard let verdicts = try? LeanParser.wordTransport?.call(input) else {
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
            boxIsSuspend: box.isSuspend ? 1 : 0,
            expectedIsSuspend: expected.isSuspend ? 1 : 0,
            boxContextCount: UInt64(box.contextReceivers.count),
            expectedContextCount: UInt64(expected.contextReceivers.count),
            boxHasReceiver: box.receiver == nil ? 0 : 1,
            expectedHasReceiver: expected.receiver == nil ? 0 : 1,
            boxParameterCount: UInt64(box.params.count),
            expectedParameterCount: UInt64(expected.params.count)
        )
        guard let scalars = LeanParser.bindings?.scalars,
              let shape = scalars.functionValueBoxShape.call(shapeInput)
        else {
            preconditionFailure("Lean function value box ABI shape decision failed")
        }
        guard shape.compatible != 0 else { return false }

        let boxParameters = box.contextReceivers + (box.receiver.map { [$0] } ?? []) + box.params
        let expectedParameters = expected.contextReceivers + (expected.receiver.map { [$0] } ?? []) + expected.params
        for (boxParameter, expectedParameter) in zip(boxParameters, expectedParameters) {
            let input = FunctionValueBoxParameterInput(
                expectedIsErased: isErasedParameter(expectedParameter) ? 1 : 0,
                boxTypeID: UInt32(bitPattern: boxParameter.rawValue),
                expectedTypeID: UInt32(bitPattern: expectedParameter.rawValue)
            )
            guard let parameter = scalars.functionValueBoxParameter.call(input) else {
                preconditionFailure("Lean function value box ABI parameter decision failed")
            }
            guard parameter.compatible != 0 else { return false }
        }

        let input = FunctionValueBoxReturnInput(boxIsNonNullValue: isNonNullValueReturn(box.returnType) ? 1 : 0)
        guard let result = scalars.functionValueBoxReturn.call(input) else {
            preconditionFailure("Lean function value box ABI return decision failed")
        }
        let compatibleWithoutBox = result.compatibleWithoutBox != 0
        let compatibleWithBox = result.compatibleWithBox != 0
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
            probeCannotBeNull: input.probeCannotBeNull ? 1 : 0, hasMessage: input.hasMessage ? 1 : 0,
            hasPrimitiveUnbox: input.hasPrimitiveUnbox ? 1 : 0, hasValueClassUnbox: input.hasValueClassUnbox ? 1 : 0
        ),
              let probe = ProbeRoute(rawValue: UInt64(encoded.probeRoute)),
              let result = ResultRoute(rawValue: UInt64(encoded.resultRoute))
        else { return nil }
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
        guard let tag = LeanParser.physicalReprTag(isStringStruct: isStringStruct ? 1 : 0) else { return nil }
        return PhysicalRepr(rawValue: UInt64(tag))
    }


    public static func authoritativeRepr(isStringStruct: Bool) -> PhysicalRepr {
        requireLeanResult(physicalRepr(isStringStruct: isStringStruct))
    }

    public static func usesIntegerZero(isStringStruct: Bool) -> Bool {
        authoritativeRepr(isStringStruct: isStringStruct) == .int64Scalar
    }

    public static func fieldIndex(_ field: StringField) -> Int? {
        guard let index = LeanParser.physicalFieldIndexTag(field: UInt8(field.rawValue)), index <= 3 else { return nil }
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
            executingConstructorThis: input.executingConstructorThis ? 1 : 0,
            valueClassReceiver: input.valueClassReceiver ? 1 : 0,
            nullableUnderlyingReceiver: input.nullableUnderlyingReceiver ? 1 : 0,
            nullableUnderlyingRepresentation: input.nullableUnderlyingRepresentation ? 1 : 0,
            primitivePayloadUnbox: input.primitivePayloadUnbox ? 1 : 0,
            nullableReferenceBackedReceiver: input.nullableReferenceBackedReceiver ? 1 : 0,
            nonNullValueClassReceiver: input.nonNullValueClassReceiver ? 1 : 0,
            receiverAlreadyRawPayload: input.receiverAlreadyRawPayload ? 1 : 0
        ),
              let action = Action(rawValue: UInt64(encoded.action))
        else { return nil }
        return Plan(
            action: action,
            usesZeroClassID: encoded.usesZeroClassID != 0,
            nonNullCopyMarksRawPayload: input.nonNullValueClassReceiver
        )
    }


    public static func authoritativePlan(_ input: Input) -> Plan {
        requireLeanResult(plan(input))
    }
}
