import Foundation

enum JVMSequenceAggregateProjection: UInt64 {
    case unavailable = 0
    case typed = 1
    case star = 2
}

enum JVMSequenceAggregateElementKind: UInt64 {
    case unsupported = 0
    case byte = 1
    case short = 2
    case int = 3
    case long = 4
    case float = 5
    case double = 6
    case ubyte = 7
    case ushort = 8
    case uint = 9
    case ulong = 10
    case char = 11
    case boolean = 12

    init(_ primitive: PrimitiveType) {
        switch primitive {
        case .byte: self = .byte
        case .short: self = .short
        case .int: self = .int
        case .long: self = .long
        case .float: self = .float
        case .double: self = .double
        case .ubyte: self = .ubyte
        case .ushort: self = .ushort
        case .uint: self = .uint
        case .ulong: self = .ulong
        case .char: self = .char
        case .boolean: self = .boolean
        }
    }

    init(_ jvmType: JVMValueType) {
        switch jvmType {
        case .byte: self = .byte
        case .short: self = .short
        case .int: self = .int
        case .long: self = .long
        case .float: self = .float
        case .double: self = .double
        case .ubyte: self = .ubyte
        case .ushort: self = .ushort
        case .uint: self = .uint
        case .ulong: self = .ulong
        case .char: self = .char
        case .boolean: self = .boolean
        case .unsignedArray, .string, .unit, .reference: self = .unsupported
        }
    }
}

enum JVMSequenceAggregateNumericType: UInt64 {
    case int = 1
    case long = 2
    case float = 3
    case double = 4
    case uint = 5
    case ulong = 6

    var jvmValueType: JVMValueType {
        switch self {
        case .int: .int
        case .long: .long
        case .float: .float
        case .double: .double
        case .uint: .uint
        case .ulong: .ulong
        }
    }

    func semaType(in types: TypeSystem) -> TypeID {
        switch self {
        case .int: types.intType
        case .long: types.longType
        case .float: types.floatType
        case .double: types.doubleType
        case .uint: types.uintType
        case .ulong: types.ulongType
        }
    }
}

struct JVMSequenceAggregatePlan {
    let resultType: JVMSequenceAggregateNumericType
    let accumulatorType: JVMSequenceAggregateNumericType
    let usesCounter: Bool
    let emptyAverageIsNaN: Bool
}

enum LeanJVMSequenceAggregatePlanner {
    static func plan(
        member: String,
        projection: JVMSequenceAggregateProjection,
        element: JVMSequenceAggregateElementKind
    ) -> JVMSequenceAggregatePlan? {
        let operation: UInt64 = switch member {
        case "sum": 1
        case "average": 2
        default: 0
        }
        guard let result = LeanParser.runScan(JVMSequenceAggregatePlanInput(
            operation: operation,
            projection: projection.rawValue,
            elementType: element.rawValue
        )), result.output.count == 5, result.output[0] == 1,
           let resultType = JVMSequenceAggregateNumericType(rawValue: result.output[1]),
           let accumulatorType = JVMSequenceAggregateNumericType(rawValue: result.output[2]),
           result.output[3] <= 1, result.output[4] <= 1
        else {
            return nil
        }
        return JVMSequenceAggregatePlan(
            resultType: resultType,
            accumulatorType: accumulatorType,
            usesCounter: result.output[3] != 0,
            emptyAverageIsNaN: result.output[4] != 0
        )
    }
}
