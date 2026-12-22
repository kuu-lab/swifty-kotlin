#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendInlineFunctionTryCatchValueReturnTests {

}

@Suite
struct CodegenBackendIterableAsSequenceTests {
    @Test
    func iterableAsSequenceDoesNotOpenAnIteratorUntilTraversal() throws {
        let artifact = ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
        try assertKotlinOutput(
            """
            class Tracker : Iterable<Int> {
                var opens = 0
                var value = 1

                override fun iterator(): Iterator<Int> {
                    opens += 1
                    return listOf(value).iterator()
                }
            }

            fun wrap(values: Iterable<Int>): Sequence<Int> = values.asSequence()

            fun main() {
                val tracker = Tracker()
                val sequence = wrap(tracker)
                println(tracker.opens)
                tracker.value = 2
                println(sequence.first())
                tracker.value = 3
                println(sequence.first())
                println(tracker.opens)
            }
            """,
            moduleName: "IterableAsSequenceLaziness",
            expected: "0\n2\n3\n2\n",
            includeStdlib: artifact == nil,
            prepareTestStdlibCache: artifact == nil,
            stdlibLibraryPath: artifact
        )
    }
}
#endif
