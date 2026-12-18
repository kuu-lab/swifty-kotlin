#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendIterableLastFamilyTests {

    @Test
    func testCodegenIterableLastFamilyMatchesKotlinSemantics() throws {
        let source = """
        fun main() {
            val values: Iterable<Int> = listOf(1, 2, 2, 4)
            println(values.last())
            println(values.last { it % 2 == 0 })
            println(values.lastIndexOf(2))
            println(values.lastOrNull())
            println(values.lastOrNull { it > 10 } ?: -1)
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "IterableLastFamily",
            expected: "4\n4\n2\n4\n-1\n"
        )
    }
}
#endif
