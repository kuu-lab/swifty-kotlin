@testable import CompilerCore
import Foundation
#if canImport(Testing)
import Testing

@Suite
struct CodegenBackendCollectionLastTests {
    @Test
    func testCodegenMapValuesFirstAndLast() throws {
        let source = """
        fun main() {
            val map = mutableMapOf("k" to 1)
            println(map.values.first())
            println(map.values.last())
        }
        """

        try assertKotlinOutput(source, moduleName: "IterableLastRuntime", expected: "1\n1\n")
    }
}
#endif
