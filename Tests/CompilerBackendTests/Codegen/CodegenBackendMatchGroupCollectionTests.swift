#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendMatchGroupCollectionTests {

    @Test func testMatchGroupCollectionOutOfBoundsReturnsNull() throws {
        let source = """
        fun main() {
            val r = Regex("(\\\\d+)")
            val m = r.find("42")
            println(m?.groups?.get(0)?.value)
            println(m?.groups?.get(99))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "MatchGroupCollectionOutOfBounds",
            expected:
                """
                42
                null
                """ + "\n"
        )
    }

}
#endif
