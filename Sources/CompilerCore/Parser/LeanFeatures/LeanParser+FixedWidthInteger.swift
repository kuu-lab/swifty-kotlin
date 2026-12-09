extension LeanParser {
    enum IntegerWidth: UInt8 {
        case int32 = 32
        case int64 = 64
    }

    enum IntegerOperation: UInt8 {
        case add = 0
        case subtract = 1
        case multiply = 2
        case divide = 3
        case remainder = 4
        case bitwiseAnd = 5
        case bitwiseOr = 6
        case bitwiseXor = 7
        case shl = 8
        case shr = 9
        case ushr = 10
        case signedNarrow = 11
        case unsignedNarrow = 12
        case narrowedShr = 13
    }

    enum IntegerEvaluationError: Error {
        case divisionByZero
        case unavailable
    }

    static func evaluateFixedWidthInteger(
        width: IntegerWidth, operation: IntegerOperation, lhs: Int64, rhs: Int64
    ) throws(IntegerEvaluationError) -> Int64 {
        guard let result = runWordBatch([ConstantIntegerArithmeticInput(
            widthCode: width.rawValue,
            opCode: operation.rawValue,
            lhs: UInt64(bitPattern: lhs),
            rhs: UInt64(bitPattern: rhs)
        )])?.first else {
            throw .unavailable
        }
        guard result.valid != 0 else { throw .divisionByZero }
        return Int64(bitPattern: result.value)
    }
}
