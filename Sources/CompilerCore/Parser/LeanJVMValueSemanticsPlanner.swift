package enum LeanJVMValueSemanticsPlanner {
    package enum Method: CaseIterable {
        case equals
        case hashCode
        case toString

        fileprivate var wireCode: UInt8 {
            switch self {
            case .equals: 0
            case .hashCode: 1
            case .toString: 2
            }
        }

        package var name: String {
            switch self {
            case .equals: "equals"
            case .hashCode: "hashCode"
            case .toString: "toString"
            }
        }
    }

    package enum ResultKind: Equatable {
        case boolean
        case int
        case string

        fileprivate init?(wireCode: UInt8) {
            switch wireCode {
            case 0: self = .boolean
            case 1: self = .int
            case 2: self = .string
            default: return nil
            }
        }

        package var valueType: JVMValueType {
            switch self {
            case .boolean: .boolean
            case .int: .int
            case .string: .string
            }
        }

        package var kotlinName: String {
            switch self {
            case .boolean: "Boolean"
            case .int: "Int"
            case .string: "String"
            }
        }
    }

    package enum EqualityPolicy: Equatable {
        case direct
        case floatCompare
        case doubleCompare

        fileprivate init?(wireCode: UInt8) {
            switch wireCode {
            case 1: self = .direct
            case 2: self = .floatCompare
            case 3: self = .doubleCompare
            default: return nil
            }
        }
    }

    package enum HashPolicy: Equatable {
        case primitiveArray
        case objectArray
        case primitiveSigned
        case primitiveUnsigned
        case objects

        fileprivate init?(wireCode: UInt8) {
            switch wireCode {
            case 1: self = .primitiveArray
            case 2: self = .objectArray
            case 3: self = .primitiveSigned
            case 4: self = .primitiveUnsigned
            case 5: self = .objects
            default: return nil
            }
        }
    }

    package enum RenderPolicy: Equatable {
        case primitiveArray
        case objectArray
        case appendBoolean
        case appendInt
        case appendLong
        case appendFloat
        case appendDouble
        case appendChar
        case appendString
        case appendObject

        fileprivate init?(wireCode: UInt8) {
            switch wireCode {
            case 1: self = .primitiveArray
            case 2: self = .objectArray
            case 3: self = .appendBoolean
            case 4: self = .appendInt
            case 5: self = .appendLong
            case 6: self = .appendFloat
            case 7: self = .appendDouble
            case 8: self = .appendChar
            case 9: self = .appendString
            case 10: self = .appendObject
            default: return nil
            }
        }

        package var appendParameter: JVMValueType? {
            switch self {
            case .primitiveArray, .objectArray: nil
            case .appendBoolean: .boolean
            case .appendInt: .int
            case .appendLong: .long
            case .appendFloat: .float
            case .appendDouble: .double
            case .appendChar: .char
            case .appendString: .string
            case .appendObject: .reference("java/lang/Object", nullable: true)
            }
        }
    }

    package enum Policy: Equatable {
        case equality(EqualityPolicy)
        case hash(HashPolicy)
        case render(RenderPolicy)
    }

    package struct Plan {
        package let method: Method
        let order: UInt8
        package let resultKind: ResultKind
        package let hasAnyParameter: Bool
        package let parameterNamedOther: Bool
        package let kotlinParameterNullable: Bool
        package let isOperator: Bool
        package let nonSynthetic: Bool
        package let javaParameterMetadata: Bool
        package let access: UInt16
        package let policy: Policy
    }

    private static let binding = JVMValueSemanticsScalar(resolve: LeanParser.resolveFeatureSymbol)

    package static func plans(existing: [(name: String, isSynthetic: Bool)], fieldType: JVMValueType) -> [Plan] {
        var planned: [Plan] = []
        for method in Method.allCases {
            let input = JVMValueSemanticsInput(
                method: method.wireCode,
                existingNonSynthetic: existing.contains { $0.name == method.name && !$0.isSynthetic } ? 1 : 0,
                carrier: carrierCode(of: fieldType),
                unsignedArray: fieldType.unsignedName != nil ? 1 : 0
            )
            let result = requireLeanResult(binding?.call(input))
            guard result.generate <= 1 else {
                preconditionFailure("Lean returned an invalid JVM value semantics generation bit.")
            }
            let plan = decode(method: method, result: result)
            if result.generate == 1 { planned.append(plan) }
        }
        return planned.sorted { $0.order < $1.order }
    }

    private static func decode(method: Method, result: JVMValueSemanticsResult) -> Plan {
        guard let resultKind = ResultKind(wireCode: result.signature & 3) else {
            preconditionFailure("Lean returned an invalid JVM value semantics result kind.")
        }
        return Plan(
            method: method,
            order: result.order,
            resultKind: resultKind,
            hasAnyParameter: result.signature & 4 != 0,
            parameterNamedOther: result.signature & 8 != 0,
            kotlinParameterNullable: result.signature & 16 != 0,
            isOperator: result.signature & 32 != 0,
            nonSynthetic: result.signature & 64 != 0,
            javaParameterMetadata: result.signature & 128 != 0,
            access: result.access,
            policy: decodePolicy(method: method, code: result.policy)
        )
    }

    private static func decodePolicy(method: Method, code: UInt8) -> Policy {
        switch method {
        case .equals:
            guard let policy = EqualityPolicy(wireCode: code) else {
                preconditionFailure("Lean returned an invalid JVM value equality policy.")
            }
            return .equality(policy)
        case .hashCode:
            guard let policy = HashPolicy(wireCode: code) else {
                preconditionFailure("Lean returned an invalid JVM value hash policy.")
            }
            return .hash(policy)
        case .toString:
            guard let policy = RenderPolicy(wireCode: code) else {
                preconditionFailure("Lean returned an invalid JVM value render policy.")
            }
            return .render(policy)
        }
    }

    private static func carrierCode(of type: JVMValueType) -> UInt8 {
        switch type {
        case .unit: return 0
        case .boolean: return 1
        case .int: return 2
        case .long: return 3
        case .float: return 4
        case .double: return 5
        case .byte: return 6
        case .short: return 7
        case .char: return 8
        case .uint: return 9
        case .ulong: return 10
        case .ubyte: return 11
        case .ushort: return 12
        case .string: return 13
        case .unsignedArray: return 14
        case let .reference(name, _, _):
            if name.hasPrefix("[") {
                if name.dropFirst().first == "L" || name.hasPrefix("[[") { return 15 }
                return 14
            }
            return 16
        }
    }
}
