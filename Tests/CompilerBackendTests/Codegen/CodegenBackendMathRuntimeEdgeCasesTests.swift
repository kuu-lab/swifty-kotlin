#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendMathRuntimeEdgeCasesTests {

    @Test
    func testCodegenCompilesMathPowFloatingSpecialCases() throws {
        let source = """
        import kotlin.math.*

        fun main() {
            println((-2.0).pow(0.5).isNaN())
            println((-2.0f).pow(0.5f).isNaN())

            println((-1.0).pow(Double.POSITIVE_INFINITY) == 1.0)
            println((-1.0).pow(Double.NEGATIVE_INFINITY) == 1.0)
            println((-1.0f).pow(Float.POSITIVE_INFINITY) == 1.0f)
            println((-1.0f).pow(Float.NEGATIVE_INFINITY) == 1.0f)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MathPowFloatingSpecialCases",
            expected:
                """
                true
                true
                true
                true
                true
                true
                """
                + "\n"
        )
    }
}
#endif
