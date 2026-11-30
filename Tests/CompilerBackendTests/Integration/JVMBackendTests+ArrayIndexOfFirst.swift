#if canImport(Testing)
@testable import CompilerCore
import Foundation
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
    func arrayIndexOfFirstRunsFromBundledJvmStdlibJar() throws {
        try withWorkspace { root in
            let library = try ownStdlibLibrary()
            try """
            import kotlin.jvm.functions.Function1;
            import kotlin.collections.CollectionsKt;

            public class ArrayIndexOfFirstConsumer {
                public static void main(String[] args) {
                    char[][] maze = new char[][] {{'S', '.'}};
                    Function1<char[], Boolean> startsAtS = row -> row[0] == 'S';
                    System.out.println(CollectionsKt.indexOfFirst(maze, startsAtS));

                    int[] calls = {0};
                    Function1<Integer, Boolean> matchesSecond = value -> {
                        calls[0]++;
                        return value == 2;
                    };
                    System.out.println(CollectionsKt.indexOfFirst(new Integer[] {1, 2, 3}, matchesSecond));
                    System.out.println(calls[0]);
                }
            }
            """.write(to: root.appendingPathComponent("ArrayIndexOfFirstConsumer.java"), atomically: true, encoding: .utf8)
            let javac = try jvmTool("javac", ["-cp", library.path, "ArrayIndexOfFirstConsumer.java"], root: root)
            try #require(javac.exitCode == 0, "\(javac.stderr)")
            let result = try java(["-Xverify:all", "-cp", root.path + ":" + library.path, "ArrayIndexOfFirstConsumer"])
            #expect(result.exitCode == 0, "\(result.stderr)")
            #expect(result.stdout == "0\n1\n2\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
