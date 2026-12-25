#if canImport(Testing)
import Foundation
import Testing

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
