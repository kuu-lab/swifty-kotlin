#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendFileUseLinesForEachLineTests {

    @Test
    func testCodegenFileUseLines() throws {
        let tmpPath = "/tmp/kswiftk_file_uselines_codegen.txt"
        try "alpha\nbeta\ngamma".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")

            val count = file.useLines { lines ->
                lines.count()
            }
            println(count)

            file.useLines { lines ->
                lines.forEach { line -> println(line) }
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "FileUseLines", expected: "3\nalpha\nbeta\ngamma\n")
    }

    @Test
    func testCodegenFileUseLinesListResultMemberAccess() throws {
        let tmpPath = "/tmp/kswiftk_file_uselines_list_result_codegen.txt"
        try "alpha\nbeta\ngamma".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")
            val collected = file.useLines { it.toList() }
            println(collected.size)
            println(collected.first())
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "FileUseLinesListResultMemberAccess",
            expected: "3\nalpha\n"
        )
    }

    @Test
    func testCodegenFileForEachLine() throws {
        let tmpPath = "/tmp/kswiftk_file_foreachline_codegen.txt"
        try "one\ntwo\nthree".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")

            file.forEachLine { line ->
                println(line)
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "FileForEachLine", expected: "one\ntwo\nthree\n")
    }

    @Test
    func testCodegenFileUseLinesEmptyFile() throws {
        let tmpPath = "/tmp/kswiftk_file_uselines_empty_codegen.txt"
        try "".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")

            val count = file.useLines { lines ->
                lines.count()
            }
            println(count)
        }
        """

        try assertKotlinOutput(source, moduleName: "FileUseLinesEmpty", expected: "0\n")
    }
}

@Suite
struct CodegenBackendFileUseLinesSequenceTests {
    @Test func constrainsIterationAndClosesOnBothExitPaths() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-use-lines-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned-lines.txt")
        try Data("one\r\n二\n".utf8).write(to: file)
        let source = """
        import java.io.File

        fun unavailable(sequence: Sequence<String>): Boolean =
            try { !sequence.iterator().hasNext() } catch (_: Exception) { true }

        fun main() {
            val file = File("\(file.path)")
            val escaped = file.useLines { it }
            println(unavailable(escaped))
            var afterError: Sequence<String>? = null
            try {
                file.useLines<Unit> {
                    afterError = it
                    throw IllegalArgumentException("callback")
                }
            } catch (problem: IllegalArgumentException) { println(problem.message) }
            println(unavailable(afterError!!))
            val message = file.useLines(charset = Charsets.UTF_8) { lines ->
                val first = lines.first()
                val again = try { lines.first(); "reusable" } catch (_: IllegalStateException) { "once" }
                "$first/$again"
            }
            println(message)
        }
        """
        try assertKotlinOutput(source, moduleName: "FileUseLinesSequence", expected: "true\ncallback\ntrue\none/once\n")
    }
}
#endif
