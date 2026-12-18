#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceMapIndexedTests {

    @Test
    func testCodegenSequenceMapIndexedReturnsLazyIndexedMappedSequence() throws {
        let source = """
        var counter = 0

        fun main() {
            val mapped = sequenceOf(10, 20, 30, 40)
                .mapIndexed { index, value -> counter++; index + value }

            println(mapped.take(2).toList())
            println(counter)
            println(mapped.toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceMapIndexedRuntime", expected: "[10, 21]\n2\n[10, 21, 32, 43]\n")
    }
}

@Suite
struct CodegenBackendSequenceMapNotNullTests {

    @Test
    func testCodegenSequenceMapNotNullFiltersNullMappedValues() throws {
        let source = """
        fun main() {
            val mapped = sequenceOf(1, 2, 3, 4).mapNotNull {
                if (it % 2 == 0) it * 10 else null
            }
            println(mapped.toList())
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceMapNotNullRuntime", expected: "[20, 40]\n")
    }
}
#endif
