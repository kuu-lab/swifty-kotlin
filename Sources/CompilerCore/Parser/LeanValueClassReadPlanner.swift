import Foundation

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

        var flags: UInt64 {
            (executingConstructorThis ? 1 : 0)
                | (valueClassReceiver ? 2 : 0)
                | (nullableUnderlyingReceiver ? 4 : 0)
                | (nullableUnderlyingRepresentation ? 8 : 0)
                | (primitivePayloadUnbox ? 16 : 0)
                | (nullableReferenceBackedReceiver ? 32 : 0)
                | (nonNullValueClassReceiver ? 64 : 0)
                | (receiverAlreadyRawPayload ? 128 : 0)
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

    public static func fallbackPlan(_ input: Input) -> Plan {
        let action: Action
        if input.executingConstructorThis || !input.valueClassReceiver || input.nullableUnderlyingReceiver {
            action = .keepRuntimeRead
        } else if input.nullableUnderlyingRepresentation {
            action = .copyNullableUnderlyingRawPayload
        } else if input.primitivePayloadUnbox {
            action = .normalizePrimitivePayload
        } else if input.nullableReferenceBackedReceiver {
            action = .unboxNullableReferenceBox
        } else {
            action = .copyPayload
        }
        return Plan(
            action: action,
            usesZeroClassID: action == .normalizePrimitivePayload && input.receiverAlreadyRawPayload,
            nonNullCopyMarksRawPayload: input.nonNullValueClassReceiver
        )
    }

    public static func authoritativePlan(_ input: Input) -> Plan {
        plan(input) ?? fallbackPlan(input)
    }
}
