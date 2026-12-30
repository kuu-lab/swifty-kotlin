@testable import CompilerCore
import Foundation
#if canImport(Testing)
import Testing

@Suite(.serialized)
struct CodegenBackendCollectionWindowedEdgeCasesTests {

    @Test
    func testCodegenConcreteArrayChunkedRejectsNonPositiveSizes() throws {
        let source = """
        fun main() {
            val array = arrayOf(1, 2, 3)
            try {
                array.asList().chunked(0)
                println("array-zero:missing")
            } catch (e: IllegalArgumentException) {
                println("array-zero:ok")
            }
            try {
                array.asList().chunked(-2)
                println("array-negative:missing")
            } catch (e: IllegalArgumentException) {
                println("array-negative:ok")
            }
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "ConcreteArrayChunkedInvalidSize",
            expected:
                """
                array-zero:ok
                array-negative:ok
                """ + "\n"
        )
    }
}
#endif
