import Foundation

extension LeanParser {
    static func flowBuilderRewriteDecision(
        _ input: FlowBuilderRewritePlanInput
    ) -> FlowBuilderRewritePlanResult? {
        runWordBatch([input])?.first
    }
}
