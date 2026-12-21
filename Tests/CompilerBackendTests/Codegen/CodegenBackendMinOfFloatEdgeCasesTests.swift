#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMinOfFloatEdgeCasesTests {

    @Test func testCodegenCompilesMinOfFloatVararg() throws {
        let source = """
        fun main() {
            println(minOf(3.5f, 1.2f, 2.8f, 0.1f))
            println(minOf(-1.0f, -3.5f, -0.5f, -2.0f))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MinOfFloatVararg",
            expected: """
            0.1
            -3.5

            """
        )
    }

    @Test func testCodegenCompilesMinOfFloatNaNMultiArg() throws {
        let source = """
        fun main() {
            println(minOf(1.0f, Float.NaN, 2.0f))
            println(minOf(2.0f, Float.NaN, 1.0f))
            println(minOf(1.0f, Float.NaN, 2.0f, 3.0f))
            println(minOf(0.0f, -0.0f, 0.0f, 0.0f))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MinOfFloatNaNMultiArg",
            expected:
                """
                NaN
                NaN
                NaN
                -0.0

                """
        )
    }
}
#endif
