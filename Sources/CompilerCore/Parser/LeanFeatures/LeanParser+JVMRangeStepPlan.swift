import Foundation

extension LeanParser {
    private static let jvmRangeStepPlanScalarBinding: JVMRangeStepPlanScalar? = {
        JVMRangeStepPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmRangeStepPlan(_ input: JVMRangeStepPlanInput) -> UInt8? {
        jvmRangeStepPlanScalarBinding?.call(input)?.planCode
    }
}
