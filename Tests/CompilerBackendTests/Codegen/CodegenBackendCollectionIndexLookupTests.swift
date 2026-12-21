#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionIndexLookupTests {

    @Test func testCodegenStringIndexOperatorUsesStringGet() throws {
        let source = """
        fun main() {
            val s = "hello"
            println(s[0])
            println(s[4])
        }
        """

        try assertKotlinOutput(source, moduleName: "StringIndexOperator", expected: "h\no\n")
    }
}
#endif
