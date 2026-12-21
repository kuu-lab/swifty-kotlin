#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendInlineFunctionTryCatchValueReturnTests {

    @Test
    func testInlineFunctionTryCatchWithMultipleCatchBodyCallsReturnsCorrectValue() throws {
        // ClassCastException message spelling is platform-specific. Verify the
        // typed catch, meaningful cast details and the return values instead.
        let source = """
        inline fun <reified T> reifiedCastOrNull(value: Any?): T? {
            return try {
                value as T
            } catch (e: ClassCastException) {
                val message = e.message ?: ""
                val describesFailedCast = message.contains("cannot be cast") &&
                    message.contains("Int") && message.contains("String")
                println("logged: $describesFailedCast")
                null
            }
        }

        fun main() {
            println(reifiedCastOrNull<String>(42))
            println(reifiedCastOrNull<String>("ok"))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "InlineTryCatchReifiedCastOrNull",
            expected: "logged: true\nnull\nok\n"
        )
    }

    @Test
    func testInlineFunctionTryCatchWithSequentialCatchBodyCallsRunsAllStatements() throws {
        let source = """
        inline fun <reified T> castOrNullLogged(value: Any?): T? {
            return try {
                value as T
            } catch (e: Exception) {
                println("a")
                println("b")
                null
            }
        }

        fun main() {
            println(castOrNullLogged<String>(42))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "InlineTryCatchSequentialCatchBodyCalls",
            expected: "a\nb\nnull\n"
        )
    }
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
