@testable import CompilerCore
import Foundation
import Testing

@Suite
struct CodegenBackendSequenceDropWhileTimingTests {
    @Test
    func sourceDropWhileDoesNotFetchTailDuringHasNext() throws {
        let artifact = ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
        try assertKotlinOutput(
            """
            class Probe : Sequence<Int> {
                var reads = 0
                override fun iterator(): Iterator<Int> = object : Iterator<Int> {
                    var index = 1
                    override fun hasNext(): Boolean = index <= 3
                    override fun next(): Int {
                        val value = index
                        if (value > 3) throw NoSuchElementException()
                        reads += 1
                        index += 1
                        return value
                    }
                }
            }
            class ThrowingTail : Sequence<Int> {
                override fun iterator(): Iterator<Int> = object : Iterator<Int> {
                    var index = 1
                    override fun hasNext(): Boolean = true
                    override fun next(): Int {
                        if (index == 3) throw IllegalArgumentException("tail")
                        val value = index
                        index += 1
                        return value
                    }
                }
            }
            fun dropSource(source: Sequence<Int>, predicate: (Int) -> Boolean): Sequence<Int> =
                source.dropWhile(predicate)

            fun main() {
                val source = Probe()
                var predicates = 0
                val result = dropSource(source) { item -> predicates += 1; item < 2 }
                println(source.reads)
                val iterator = result.iterator()
                println(iterator.hasNext())
                println(iterator.hasNext())
                println(source.reads)
                println(iterator.next())
                println(iterator.hasNext())
                println(iterator.hasNext())
                println(source.reads)
                println(iterator.next())
                println(source.reads)
                println(predicates)
                println(iterator.hasNext())
                val once = listOf(1, 2).iterator().asSequence()
                println(dropSource(once) { it < 2 }.first())
                try {
                    dropSource(once) { false }.first()
                    println("unexpected")
                } catch (e: IllegalStateException) {
                    println("already consumed")
                }
                val tail = dropSource(ThrowingTail()) { it < 2 }.iterator()
                println(tail.next())
                println(tail.hasNext())
                try {
                    tail.next()
                    println("unexpected")
                } catch (e: IllegalArgumentException) {
                    println("tail failed at next")
                }
            }
            """,
            moduleName: "SequenceDropWhileSourceTiming",
            expected: "0\ntrue\ntrue\n2\n2\ntrue\ntrue\n2\n3\n3\n2\nfalse\n2\nalready consumed\n2\ntrue\ntail failed at next\n",
            includeStdlib: artifact == nil,
            prepareTestStdlibCache: artifact == nil,
            stdlibLibraryPath: artifact
        )
    }
}
