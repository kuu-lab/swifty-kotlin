extension LeanParser {
    enum ConstantFloatingPointOperation: UInt8 {
        case equal = 0
        case notEqual
        case lessThan
        case lessOrEqual
        case greaterThan
        case greaterOrEqual
        case compareTo
    }

    static func evaluateConstantFloatingPoint(
        width: UInt8, semantics: UInt8, operation: ConstantFloatingPointOperation, lhs: UInt64, rhs: UInt64
    ) -> UInt8 {
        guard let result = runWordBatch([ConstantFloatingPointComparisonInput(
            widthCode: width,
            semanticsCode: semantics,
            opCode: operation.rawValue,
            lhs: lhs,
            rhs: rhs
        )])?.first, result.valid == 1 else {
            preconditionFailure("Lean constant floating-point comparison is unavailable")
        }
        return result.value
    }
}
