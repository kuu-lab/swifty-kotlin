#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceEdgeCasesTests {

    @Test
    func testSequenceRandomReturnsOnlyElementOrThrowsOnEmpty() throws {
        let source = """
        fun main() {
            println(sequenceOf(42).random())
            try {
                emptySequence<Int>().random()
                println("unexpected")
            } catch (e: NoSuchElementException) {
                println("empty")
            }
        }
        """
        try assertKotlinOutput(source, moduleName: "SequenceRandom", expected: "42\nempty\n")
    }

    @Test
    func testSequenceRandomOrNullReturnsOnlyElementOrNullOnEmpty() throws {
        let source = """
        fun main() {
            println(sequenceOf(42).randomOrNull())
            println(emptySequence<Int>().randomOrNull() == null)
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceRandomOrNull", expected: "42\ntrue\n")
    }
}
#endif
