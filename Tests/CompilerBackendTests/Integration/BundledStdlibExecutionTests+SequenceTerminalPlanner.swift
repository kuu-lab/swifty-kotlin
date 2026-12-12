import Testing

extension BundledStdlibExecutionTests {
    @Test
    func sequenceTerminalBridgesPreserveEmptyMultipleAndSourceSequenceSemantics() throws {
        try compileAndRunKotlin(
            """
            fun main() {
                val empty = emptySequence<Int>()
                println(empty.firstOrNull() ?: -1)
                println(empty.lastOrNull() ?: -1)
                println(empty.singleOrNull() ?: -1)
                try { empty.first() } catch (e: NoSuchElementException) { println("empty-first") }
                try { empty.last() } catch (e: NoSuchElementException) { println("empty-last") }
                try { empty.single() } catch (e: NoSuchElementException) { println("empty-single") }

                val one = sequenceOf(4)
                println(one.single())
                println(one.singleOrNull())

                val multiple = sequenceOf(1, 2, 3)
                println(multiple.first())
                println(multiple.firstOrNull())
                println(multiple.last())
                println(multiple.lastOrNull())
                println(multiple.singleOrNull() ?: -1)
                try { multiple.single() } catch (e: IllegalArgumentException) { println("multiple-single") }

                val source = Sequence { listOf(7, 8).iterator() }
                println(source.first())
                println(source.last())
                println(source.singleOrNull() ?: -1)
            }
            """,
            expectedOutput: "-1\n-1\n-1\nempty-first\nempty-last\nempty-single\n4\n4\n1\n1\n3\n3\n-1\nmultiple-single\n7\n8\n-1\n",
            moduleName: "SequenceTerminalPlanner"
        )
    }
}
