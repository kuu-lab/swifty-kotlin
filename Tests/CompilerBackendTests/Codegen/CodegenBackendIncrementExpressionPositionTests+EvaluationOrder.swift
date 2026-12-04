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
            expected: """
            10/22 receiver;row;column;get(1,2);inc;set(1,2);
            42/42 receiver;row;column;get(1,2);dec;set(1,2);get(1,2);
            42/86 receiver;read;inc;write;
            170/170 receiver;read;dec;write;read;

            """
        )
    }
}
