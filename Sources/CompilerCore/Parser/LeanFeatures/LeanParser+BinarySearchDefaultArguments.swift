extension LeanParser {
    enum BinarySearchArgumentPlan: UInt8 {
        case keepSource = 0
        case appendBounds = 1
        case insertZero = 2
        case appendSize = 3
        case replaceFromIndex = 4
        case replaceToIndex = 5
        case replaceBounds = 6
    }

    private static let binarySearchDefaultArgumentsBinding =
        BinarySearchDefaultArgumentsScalar(resolve: resolveFeatureSymbol)

    static func binarySearchArgumentPlan(
        defaultMask: Int64,
        argumentCount: Int,
        comparatorOverload: Bool,
        lastLabelIsToIndex: Bool
    ) -> BinarySearchArgumentPlan {
        let input = BinarySearchDefaultArgumentsInput(
            defaultMask: UInt64(bitPattern: defaultMask),
            argumentCount: UInt64(argumentCount),
            comparatorOverload: comparatorOverload ? 1 : 0,
            lastLabelIsToIndex: lastLabelIsToIndex ? 1 : 0
        )
        guard let result = binarySearchDefaultArgumentsBinding?.call(input),
              let plan = BinarySearchArgumentPlan(rawValue: result.tag)
        else {
            preconditionFailure("Lean binarySearch default argument planning failed")
        }
        return plan
    }
}
