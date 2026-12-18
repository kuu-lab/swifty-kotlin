#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceLastOrNullTests {

    @Test
    func testCodegenSequenceLastOrNullReturnsLastElementOrNull() throws {
        let source = """
        fun main() {
            val ints = sequenceOf(1, 2, 3)
            println(ints.lastOrNull() ?: -1)

            val emptyInts = emptySequence<Int>()
            println(emptyInts.lastOrNull() ?: -1)

            val words = sequenceOf("alpha", "beta")
            println(words.lastOrNull() ?: "missing")

            val emptyWords = emptySequence<String>()
            println(emptyWords.lastOrNull() ?: "missing")
        }
        """

        try assertKotlinOutput(source, moduleName: "SequenceLastOrNullRuntime", expected: "3\n-1\nbeta\nmissing\n")
    }
}

@Suite
struct CodegenBackendSequenceLastTests {

    @Test
    func testCodegenSequenceLastReturnsFinalElement() throws {
        let source = """
        fun main() {
            println(sequenceOf(1, 2, 3).last())
            println(sequenceOf("a", "b", "c").last())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "SequenceLastRuntime",
            expected:
                """
                3
                c
                """ + "\n"
        )
    }
}
#endif
