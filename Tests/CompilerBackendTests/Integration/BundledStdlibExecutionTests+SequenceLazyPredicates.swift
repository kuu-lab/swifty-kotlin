import Testing

extension BundledStdlibExecutionTests {
    @Test
    func sequencePredicatesOnlyPullAsMuchAsTheyNeed() throws {
        try compileAndRunKotlin(
            """
            var pulls = 0
            var visits = 0

            fun measured(): Sequence<Int> = sequence {
                pulls++
                yield(1)
                pulls++
                yield(2)
                pulls++
                yield(3)
            }

            fun report(result: Boolean) {
                println("$result:$pulls:$visits")
                pulls = 0
                visits = 0
            }

            fun main() {
                report(measured().any())
                report(measured().none())
                report(measured().any { visits++; it == 2 })
                report(measured().all { visits++; it == 1 })
                report(measured().none { visits++; it == 2 })
                report(measured().none { visits++; it == 5 })
                report(emptySequence<Int>().any())
                report(emptySequence<Int>().none())
                report(emptySequence<Int>().all { visits++; false })
                report(emptySequence<Int>().any { visits++; true })
                report(emptySequence<Int>().none { visits++; true })
            }
            """,
            expectedOutput: "true:1:0\nfalse:1:0\ntrue:2:2\nfalse:2:2\nfalse:2:2\ntrue:3:3\nfalse:0:0\ntrue:0:0\ntrue:0:0\nfalse:0:0\ntrue:0:0\n",
            moduleName: "SequenceLazyPredicates"
        )
    }
}
