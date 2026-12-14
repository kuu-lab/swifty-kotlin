import Foundation

typealias JVMVarargElementAction = LeanJVMVarargElementElementAction

extension LeanParser {
    private static let jvmVarargElementSelectionScalarBinding: JVMVarargElementSelectionScalar? = {
        JVMVarargElementSelectionScalar(resolve: resolveFeatureSymbol)
    }()
    private static let jvmVarargSpreadPlanScalarBinding: JVMVarargSpreadPlanScalar? = {
        JVMVarargSpreadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmVarargElementAction(_ input: JVMVarargElementSelectionInput) -> JVMVarargElementAction? {
        jvmVarargElementSelectionScalarBinding?.call(input)?.action
    }

    static func jvmVarargCopiesSpreadArray(spread: Bool, componentIsReference: Bool) -> Bool? {
        let input = JVMVarargSpreadPlanInput(spread: spread, componentIsReference: componentIsReference)
        return jvmVarargSpreadPlanScalarBinding?.call(input)?.copyArray
    }
}
