#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendNumericIsCheckExecutionTests {

    @Test
    func testCodegenIsCheckDistinguishesConcretePrimitiveTypesWithoutAny() throws {
        let source = """
        fun main() {
            val x: Int = 5
            println(x is Int)
            println(x is Long)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IsCheckDistinguishesConcretePrimitiveTypesWithoutAny",
            expected:
                """
                true
                false
                """
                + "\n"
        )
    }
}
#endif
