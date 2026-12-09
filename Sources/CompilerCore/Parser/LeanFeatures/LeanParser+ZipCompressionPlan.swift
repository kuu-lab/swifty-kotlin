import Foundation

extension LeanParser {
    /// Lean-decided compression action for a ZIP entry method.
    /// 0 = stored, 1 = deflate, 2 = unsupported.
    static func zipCompressionAction(method: UInt16) -> UInt8? {
        guard let result = bindings?.scalars.zipCompressionPlan.call(ZipCompressionPlanInput(method: method))
        else { return nil }
        return result.action
    }
}
