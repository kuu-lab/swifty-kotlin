#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct SequenceBuilderCallRewriteExecutionTests {
    @Test
    func testNativeSequenceBuilderRewriteKeepsBoxingOwnerAndThrowSemantics() throws {
        let source = try diffCaseSource("sequence_builder_call_rewrite.kt", file: #filePath)
        try assertKotlinOutput(
            source,
            moduleName: "SequenceBuilderCallRewrite",
            expected: "[2, 3]\n[5, 6]\n[14]\n[7]\n"
        )
    }
}
#endif
