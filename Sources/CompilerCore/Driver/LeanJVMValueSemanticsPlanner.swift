enum LeanJVMValueSemanticsPlanner {
    enum Method: UInt8, CaseIterable {
        case equals = 0
        case hashCode = 1
        case toString = 2

        var name: String {
            switch self {
            case .equals: "equals"
            case .hashCode: "hashCode"
            case .toString: "toString"
            }
        }
    }

    enum ResultKind: UInt8 {
        case boolean = 0
        case int = 1
        case string = 2

        var valueType: JVMValueType {
            switch self {
            case .boolean: .boolean
            case .int: .int
            case .string: .string
            }
        }

        var kotlinName: String {
            switch self {
            case .boolean: "Boolean"
            case .int: "Int"
            case .string: "String"
            }
        }
    }

    enum EqualityPolicy: UInt8 {
        case direct = 1
        case floatCompare = 2
        case doubleCompare = 3
    }

    enum HashPolicy: UInt8 {
        case primitiveArray = 1
        case objectArray = 2
        case primitiveSigned = 3
        case primitiveUnsigned = 4
        case objects = 5
    }

    enum RenderPolicy: UInt8 {
        case primitiveArray = 1
        case objectArray = 2
        case appendBoolean = 3
        case appendInt = 4
        case appendLong = 5
        case appendFloat = 6
        case appendDouble = 7
        case appendChar = 8
        case appendString = 9
        case appendObject = 10

        var appendParameter: JVMValueType? {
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

    enum Policy: Equatable {
        case equality(EqualityPolicy)
        case hash(HashPolicy)
        case render(RenderPolicy)
    }

    struct Plan {
        let method: Method
        let order: UInt8
        let resultKind: ResultKind
        let hasAnyParameter: Bool
        let parameterNamedOther: Bool
        let kotlinParameterNullable: Bool
        let isOperator: Bool
        let nonSynthetic: Bool
        let javaParameterMetadata: Bool
        let access: UInt16
        let policy: Policy
    }

    private static let binding = JVMValueSemanticsScalar(resolve: LeanParser.resolveFeatureSymbol)

    static func plans(existing: [JVMFunction], fieldType: JVMValueType) -> [Plan] {
        var planned: [Plan] = []
        for method in Method.allCases {
            let input = JVMValueSemanticsInput(
                method: method.rawValue,
                existingNonSynthetic: existing.contains { $0.reference.name == method.name && !$0.isSynthetic } ? 1 : 0,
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
        guard let resultKind = ResultKind(rawValue: result.signature & 3) else {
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
            guard let policy = EqualityPolicy(rawValue: code) else {
                preconditionFailure("Lean returned an invalid JVM value equality policy.")
            }
            return .equality(policy)
        case .hashCode:
            guard let policy = HashPolicy(rawValue: code) else {
                preconditionFailure("Lean returned an invalid JVM value hash policy.")
            }
            return .hash(policy)
        case .toString:
            guard let policy = RenderPolicy(rawValue: code) else {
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
