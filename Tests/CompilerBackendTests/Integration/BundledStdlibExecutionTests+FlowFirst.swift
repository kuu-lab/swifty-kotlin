import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func flowFirstAndFirstOrNullStopAtTheMatchingElement(artifact: Bool) throws {
        try compileAndRunKotlin(
            """
            import kotlinx.coroutines.CancellationException
            import kotlinx.coroutines.flow.*
            import kotlinx.coroutines.runBlocking

            fun main() = runBlocking<Unit> {
                val nullable = flow<String?> {
                    emit(null)
                    error("collected past null")
                }
                println(nullable.first() == null)
                println(nullable.firstOrNull() == null)
                println(emptyFlow<String?>().firstOrNull() == null)
                val numbers = flow {
                    emit(1)
                    try {
                        emit(2)
                        error("collected past the match")
                    } finally {
                        println("finished")
                    }
                }
                println(numbers.first { it == 2 })
                println(numbers.firstOrNull { it == 2 })
                println(flowOf(1, 2).firstOrNull { it == 3 } == null)
                try {
                    emptyFlow<Int>().first()
                } catch (caught: NoSuchElementException) {
                    println(caught.message)
                }
                try {
                    flowOf(1, 2).first { it == 3 }
                } catch (caught: NoSuchElementException) {
                    println(caught.message)
                }
                val cancellation = CancellationException("predicate cancelled")
                try {
                    flowOf(1).first { throw cancellation }
                } catch (caught: CancellationException) {
                    println(caught === cancellation)
                }
                try {
                    flowOf(1).firstOrNull { throw cancellation }
                } catch (caught: CancellationException) {
                    println(caught === cancellation)
                }
            }
            """,
            expectedOutput: """
                true
                true
                true
                finished
                2
                finished
                2
                true
                Expected at least one element
                Expected at least one element matching the predicate
                true
                true
                """ + "\n",
            moduleName: "FlowFirstTerminalControls",
            allowDefaultStdlibLibrary: artifact
        )
    }
}
