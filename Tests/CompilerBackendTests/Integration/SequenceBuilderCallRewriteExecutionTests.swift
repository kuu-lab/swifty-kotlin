#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct SequenceBuilderCallRewriteExecutionTests {
    @Test(arguments: [false, true])
    func testNativeSequenceFactoryReceiverConstraintsAndSuspendABI(useStdlibArtifact: Bool) throws {
        let source = """
        import kotlin.sequences.sequence as fromScope

        fun main() {
            val base = 3
            val values = fromScope { yield(base); yieldAll(listOf(base + 1)) }
            val it = kotlin.sequences.iterator { yieldAll(listOf("a", "b")) }
            val outer = fromScope { yield(fromScope { yield(5) }) }
            val explicit = fromScope<Long> { yield(6L) }
            println(values.toList())
            println(it.next() + it.next())
            println(outer.first().first())
            println(explicit.first())
        }
        """
        try assertKotlinOutput(
            source, moduleName: "SequenceFactoryReceiverConstraints",
            expected: "[3, 4]\nab\n5\n6\n",
            allowDefaultStdlibLibrary: useStdlibArtifact,
            prepareTestStdlibCache: useStdlibArtifact
        )
    }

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
