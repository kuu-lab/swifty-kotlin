@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceCountTests {
    @Test
    func sourceSequenceCountKeepsIteratorAndOneShotSemantics() throws {
        let artifact = ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
        try assertKotlinOutput(
            """
            class Probe(private val size: Int) : Sequence<Int> {
                var opens = 0
                var reads = 0
                var checks = 0
                override fun iterator(): Iterator<Int> {
                    opens += 1
                    return object : Iterator<Int> {
                        var nextValue = 0
                        override fun hasNext(): Boolean {
                            checks += 1
                            return nextValue < size
                        }
                        override fun next(): Int {
                            reads += 1
                            val value = nextValue
                            nextValue += 1
                            return value
                        }
                    }
                }
            }
            fun countSource(sequence: Sequence<Int>): Int = sequence.count()
            fun countEven(sequence: Sequence<Int>): Int = sequence.count { it % 2 == 0 }

            fun main() {
                val probe = Probe(4)
                println(countSource(probe))
                println(probe.opens)
                println(probe.reads)
                println(probe.checks)
                println(countSource(Probe(0)))
                println(countEven(Probe(4)))
                val once = listOf(10, 20).iterator().asSequence()
                println(countSource(once))
                try {
                    countSource(once)
                    println("unexpected")
                } catch (e: IllegalStateException) {
                    println("already consumed")
                }
            }
            """,
            moduleName: "SequenceSourceCountParity",
            expected: "4\n1\n4\n5\n0\n2\n2\nalready consumed\n",
            includeStdlib: artifact == nil,
            prepareTestStdlibCache: artifact == nil,
            stdlibLibraryPath: artifact
        )
    }
}
