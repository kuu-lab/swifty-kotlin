extension LeanParser {
    typealias BinarySearchArgumentPlan = LeanBindings.Runtime.BinarySearchDefaultArguments.Plan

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
            comparatorOverload: comparatorOverload,
            lastLabelIsToIndex: lastLabelIsToIndex
        )
        guard let result = binarySearchDefaultArgumentsBinding?.call(input) else {
            preconditionFailure("Lean binarySearch default argument planning failed")
        }
        return result.plan
    }
}
