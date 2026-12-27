#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
import Foundation
import Testing

extension JVMBackendTests {
    @Test
    func precompiledReadOnlyAsReversedUsesALiveView() throws {
        let stdlib = try ownStdlibLibrary()
        try withWorkspace { root in
            let source = """
            fun main() {
                val backing = mutableListOf(1, 2)
                val source: List<Int> = backing
                val reversed = source.asReversed()
                println(reversed.joinToString())
                backing.add(3)
                println(reversed.joinToString())
                println(reversed[1])
                try {
                    println(reversed[3])
                } catch (_: IndexOutOfBoundsException) {
                    println("outside")
                }
                val base = mutableListOf(1, 2, 3)
                val view = base.asReversed()
                println(view.size)
                println(view.joinToString())
                println(view.iterator().next())
                println(view[0])
                println(view.set(0, 8))
                view.add(1, 6)
                println(base)
                val cursor = view.listIterator(1)
                println(cursor.next())
                cursor.set(7)
                cursor.add(9)
                println(cursor.next())
                cursor.remove()
                println(base)
                view.clear()
                println(base)
            }
            """
            try source.write(to: root.appendingPathComponent("Reverse.kt"), atomically: true, encoding: .utf8)
            let app = root.appendingPathComponent("probe.jar")
            let compiled = try jvmTool("kotlinc", ["Reverse.kt", "-d", app.path], root: root)
            try #require(compiled.exitCode == 0, "\(compiled.stderr)")
            let run = try java(["-Xverify:all", "-cp", app.path + ":" + stdlib.path, "ReverseKt"])
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stderr.isEmpty)
            #expect(run.stdout == "2, 1\n3, 2, 1\n2\noutside\n3\n3, 2, 1\n3\n3\n3\n[1, 2, 6, 8]\n6\n2\n[1, 9, 7, 8]\n[]\n")
        }
    }
}
#endif
