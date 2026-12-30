#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextCaseAndComparisonEdgeCasesTests {

    @Test func testKotlinTextIfBlankEdgeCases() throws {
        let source = """
        fun choose(value: CharSequence): CharSequence {
            return value.ifBlank { "fallback" }
        }

        fun main() {
            println("[" + "abc".ifBlank { "fallback" } + "]")
            println("[" + "   ".ifBlank { "fallback" } + "]")
            println("[" + "".ifBlank { "empty" } + "]")

            val cs: CharSequence = "   "
            println("[" + choose(cs) + "]")
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextIfBlankEdgeCases",
            expected:
                """
                [abc]
                [fallback]
                [empty]
                [fallback]
                """
                + "\n"
        )
    }

    @Test func testKotlinTextIfEmptyEdgeCases() throws {
        let source = """
        fun choose(value: CharSequence): CharSequence {
            return value.ifEmpty { "fallback" }
        }

        fun main() {
            println("[" + "abc".ifEmpty { "fallback" } + "]")
            println("[" + "   ".ifEmpty { "fallback" } + "]")
            println("[" + "".ifEmpty { "empty" } + "]")

            val cs: CharSequence = ""
            println("[" + choose(cs) + "]")
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "KotlinTextIfEmptyEdgeCases",
            expected:
                """
                [abc]
                [   ]
                [empty]
                [fallback]
                """
                + "\n"
        )
    }
}
#endif
