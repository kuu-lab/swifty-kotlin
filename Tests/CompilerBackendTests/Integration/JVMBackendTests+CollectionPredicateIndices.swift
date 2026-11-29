#if canImport(Testing)
@testable import CompilerCore
import Testing

extension JVMBackendTests {
    @Test
    func arrayIndexOfFirstMatchesBoundaries() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                val maze = arrayOf(charArrayOf('S', '.'))
                println(maze.indexOfFirst { 'S' in it })

                val emptyCalls = intArrayOf(0)
                println(emptyArray<Int>().indexOfFirst { emptyCalls[0]++; true })
                println(emptyCalls[0])

                val noMatchCalls = intArrayOf(0)
                println(arrayOf(1, 2, 3).indexOfFirst { noMatchCalls[0]++; it == 4 })
                println(noMatchCalls[0])

                val firstCalls = intArrayOf(0)
                println(arrayOf(4, 5, 6).indexOfFirst { firstCalls[0]++; it == 4 })
                println(firstCalls[0])

                val middleCalls = intArrayOf(0)
                println(arrayOf(4, 5, 6).indexOfFirst { middleCalls[0]++; it == 5 })
                println(middleCalls[0])

                val lastCalls = intArrayOf(0)
                println(arrayOf(4, 5, 6).indexOfFirst { lastCalls[0]++; it == 6 })
                println(lastCalls[0])

                val covariant: Array<out String> = arrayOf("a", "b")
                println(covariant.indexOfFirst { it == "b" })
            }
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path, "MainKt"])
            #expect(run.stdout == "0\n-1\n0\n-1\n3\n0\n1\n1\n2\n2\n3\n1\n")
        }
    }

    @Test
    func collectionPredicateIndicesMatchTraversalAndFailure() throws {
        try withWorkspace { root in
            let source = """
            fun main() {
                val values = listOf(1, 2, 3, 2)
                val iterable: Iterable<Int> = values
                println(values.indexOfFirst { it == 2 })
                println(values.indexOfLast { it == 2 })
                println(values.indexOfFirst { it == 5 })
                println(iterable.indexOfFirst { it > 2 })
                println(iterable.indexOfLast { it == 2 })
                val empty: List<Int> = java.util.ArrayList<Int>()
                println(empty.indexOfLast { true })
            }
            """
            let (app, status, diagnostics) = try m22Build(root: root, sources: [("Main.kt", source)], name: "app.jar")
            try #require(status == 0, "\(diagnostics.map(\.message))")
            let run = try java(["-Xverify:all", "-cp", app.path, "MainKt"])
            #expect(run.stdout == "1\n3\n-1\n2\n3\n-1\n")
        }
    }
}
#endif
