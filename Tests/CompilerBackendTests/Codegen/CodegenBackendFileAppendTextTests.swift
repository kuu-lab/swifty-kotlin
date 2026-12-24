#if canImport(Testing)
import Foundation
import Testing

@Suite
struct CodegenBackendFileAppendTextTests {
    @Test func appendsEncodedTextAndShortCircuitsNullableReceivers() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-append-text-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        let absent = directory.appendingPathComponent("missing/child.txt")
        let source = """
        import java.io.File

        fun main() {
            val file = File("\(file.path)")
            file.appendText("A")
            file.appendText(text = "é", charset = Charsets.ISO_8859_1)
            val missing: File? = null
            println(missing?.appendText(error("safe call evaluated")))
            println(file.readText(Charsets.ISO_8859_1))
            try {
                File("\(absent.path)").appendText("x")
                println("unexpected success")
            } catch (_: Exception) { println("caught") }
        }
        """
        try assertKotlinOutput(source, moduleName: "FileAppendText", expected: "null\nAé\ncaught\n")
        #expect(try Data(contentsOf: file) == Data([0x41, 0xe9]))
        #expect(!FileManager.default.fileExists(atPath: absent.path))
    }
}
#endif
