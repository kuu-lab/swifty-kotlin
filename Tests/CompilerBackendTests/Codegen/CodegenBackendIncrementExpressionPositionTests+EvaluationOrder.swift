import Foundation
import Testing

extension CodegenBackendIncrementExpressionPositionTests {
    @Test
    func capturesAddressBeforeReadingAndPreservesIncrementDecrementResults() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        let source = try String(contentsOf: root.appendingPathComponent(
            "Scripts/diff_cases/ast_incdec_evaluation_order.kt"
        ), encoding: .utf8)
        try assertKotlinOutput(
            source,
            moduleName: "IncrementDecrementEvaluationOrder",
            expected: "",
            includeStdlib: false
        )
    }
}
