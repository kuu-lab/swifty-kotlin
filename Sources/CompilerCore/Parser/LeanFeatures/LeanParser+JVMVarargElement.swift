import Foundation

enum JVMVarargElementAction: UInt8 {
    case erased = 0
    case specialized = 1
    case needsSubstitution = 2
}

extension LeanParser {
    private static let jvmVarargElementSelectionScalarBinding: JVMVarargElementSelectionScalar? = {
        JVMVarargElementSelectionScalar(resolve: resolveFeatureSymbol)
    }()
    private static let jvmVarargSpreadPlanScalarBinding: JVMVarargSpreadPlanScalar? = {
        JVMVarargSpreadPlanScalar(resolve: resolveFeatureSymbol)
    }()

    static func jvmVarargElementAction(_ input: JVMVarargElementSelectionInput) -> JVMVarargElementAction? {
        jvmVarargElementSelectionScalarBinding?.call(input).flatMap { JVMVarargElementAction(rawValue: $0.action) }
    }

    static func jvmVarargCopiesSpreadArray(spread: Bool, componentIsReference: Bool) -> Bool? {
        let input = JVMVarargSpreadPlanInput(spread: spread ? 1 : 0, componentIsReference: componentIsReference ? 1 : 0)
        switch jvmVarargSpreadPlanScalarBinding?.call(input)?.copyArray {
        case 0: return false
        case 1: return true
        default: return nil
        }
    }
}
