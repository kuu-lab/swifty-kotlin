#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceMapIndexedNotNullTests {

    @Test
    func testCodegenSequenceMapIndexedNotNullReturnsLazyFilteredMappedSequence() throws {
        let source = """
        var counter = 0

        fun main() {
            val mapped = sequenceOf(10, 20, 30, 40)
                .mapIndexedNotNull { index, value ->
                    counter++
                    if (index % 2 == 0) index + value else null
                }

            println(mapped.take(1).toList())
            println(counter)
            println(mapped.toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceMapIndexedNotNullRuntime", expected: "[10]\n1\n[10, 32]\n")
    }
}
#endif
