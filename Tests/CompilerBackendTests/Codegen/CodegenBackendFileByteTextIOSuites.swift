#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct CodegenBackendFileIOReadWriteTests {

    @Test func testCodegenFileReadTextSourceAndLibraryPaths() throws {
        let tempDirectory = FileManager.default.temporaryDirectory
        let readTextPath = tempDirectory.appendingPathComponent("kswiftk_read_text_\(UUID().uuidString).txt").path
        let lineEndingsPath = tempDirectory.appendingPathComponent("kswiftk_read_text_lines_\(UUID().uuidString).txt").path
        let emptyPath = tempDirectory.appendingPathComponent("kswiftk_read_text_empty_\(UUID().uuidString).txt").path
        let latin1Path = tempDirectory.appendingPathComponent("kswiftk_read_text_latin1_\(UUID().uuidString).txt").path
        let missingPath = tempDirectory.appendingPathComponent("kswiftk_read_text_missing_\(UUID().uuidString).txt").path

        try "hello\n".write(toFile: readTextPath, atomically: true, encoding: .utf8)
        try "café\r\nend\n".write(toFile: lineEndingsPath, atomically: true, encoding: .utf8)
        try Data().write(to: URL(fileURLWithPath: emptyPath))
        try Data([0x63, 0x61, 0x66, 0xe9]).write(to: URL(fileURLWithPath: latin1Path))

        let source = """
        import java.io.File

        fun main() {
            println(File("\(readTextPath)").readText().trim())
            val text = File("\(lineEndingsPath)").readText()
            println(text.trim())
            println(text.replace("\\r", "<CR>"))
            println(File("\(emptyPath)").readText().length)
            println(File("\(latin1Path)").readText(charset = Charsets.ISO_8859_1))
            try {
                File("\(missingPath)").readText()
                println("missing: not thrown")
            } catch (failure: FileSystemException) {
                println("missing: caught")
            }
        }
        """
        let expected = "hello\ncafé\nend\ncafé<CR>\nend\n\n0\ncafé\nmissing: caught\n"
        try assertKotlinOutput(
            source,
            moduleName: "FileReadTextLibraryO0",
            expected: expected,
            optLevel: .O0,
            allowDefaultStdlibLibrary: true
        )
    }

    @Test func testCodegenFileReadLines() throws {
        let tmpPath = "/tmp/kswiftk_file_read_lines_codegen.txt"
        try "alpha\nbeta\ngamma".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")

            val lines = file.readLines()
            println(lines.size)
            for (line in lines) {
                println(line)
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "FileReadLines", expected: "3\nalpha\nbeta\ngamma\n")
    }

    // assertKotlinOutput normalizes `\r\n` in stdout, so leftover CR would be
    // hidden by `println(line)`; emit length and a visible CR marker instead.
    @Test func testCodegenFileReadLinesMixedLineEndings() throws {
        let mixedPath = "/tmp/kswiftk_file_read_lines_crlf_codegen.txt"
        let crOnlyPath = "/tmp/kswiftk_file_read_lines_cr_only_codegen.txt"
        try "a\r\nb\rc\n".write(toFile: mixedPath, atomically: true, encoding: .utf8)
        try "x\ry".write(toFile: crOnlyPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun dump(file: File) {
            val lines = file.readLines()
            println(lines.size)
            for (line in lines) {
                println(line.length)
                println(line.replace("\\r", "<CR>"))
            }
            file.forEachLine { line ->
                println(line.replace("\\r", "<CR>"))
            }
            file.useLines { sequence ->
                val lines = sequence.toList()
                println(lines.size)
                for (line in lines) {
                    println(line.replace("\\r", "<CR>"))
                }
            }
        }

        fun main() {
            dump(File("\(mixedPath)"))
            dump(File("\(crOnlyPath)"))
        }
        """

        try assertKotlinOutput(
            source,
            moduleName: "FileReadLinesCRLF",
            expected: """
            3
            1
            a
            1
            b
            1
            c
            a
            b
            c
            3
            a
            b
            c
            2
            1
            x
            1
            y
            x
            y
            2
            x
            y
            """
            + "\n"
        )
    }

    @Test func testCodegenFileReadBytesAndCharsetApis() throws {
        let tmpPath = "/tmp/kswiftk_file_read_bytes_codegen_\(UUID().uuidString).txt"
        try "alpha\nbeta\n".write(toFile: tmpPath, atomically: true, encoding: .utf8)

        let source = """
        import java.io.File

        fun main() {
            val file = File("\(tmpPath)")
            val bytes = file.readBytes()
            println(bytes.size)
            println(bytes.toString(Charsets.UTF_8).trim())
            println(file.readLines(Charsets.US_ASCII))
            file.forEachLine(Charsets.US_ASCII) { println("L:$it") }
            println(file.useLines(Charsets.UTF_8) { it.count() })
            println(charset("UTF-8"))
            println(kotlin.text.charset("US-ASCII"))
            try {
                File("\(tmpPath).missing").readBytes()
                println("missing: not thrown")
            } catch (failure: java.io.FileNotFoundException) {
                println("missing: caught")
            }
            try {
                charset("NO-SUCH-CHARSET")
                println("charset: not thrown")
            } catch (failure: java.nio.charset.UnsupportedCharsetException) {
                println("charset: caught")
            }
        }
        """
        let expected = "11\nalpha\nbeta\n[alpha, beta]\nL:alpha\nL:beta\n2\nUTF-8\nUS-ASCII\nmissing: caught\ncharset: caught\n"
        try assertKotlinOutput(
            source,
            moduleName: "FileReadBytesCharsetLibrary",
            expected: expected,
            allowDefaultStdlibLibrary: true
        )
    }
}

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

@Suite
struct CodegenBackendFileForEachBlockTests {
    @Test func reusesByteArrayReportsValidByteCountAndPropagatesFailure() throws {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-file-blocks-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appendingPathComponent("owned.txt")
        var data = Data(repeating: 65, count: 512)
        data.append(Data(repeating: 90, count: 9))
        try data.write(to: file)
        let source = """
        import java.io.File

        fun main() {
            val file = File("\(file.path)")
            var first: ByteArray? = null
            file.forEachBlock(blockSize = 8, action = { bytes, size ->
                if (first == null) first = bytes
                println("${bytes.size}/$size/${bytes[0]}/${first === bytes}")
            })
            file.forEachBlock { bytes, size -> println("default ${bytes.size}/$size") }
            val absent: File? = null
            println(absent?.forEachBlock { _, _ -> println("unexpected") })
            try {
                file.forEachBlock { _, _ -> throw IllegalArgumentException("callback") }
            } catch (problem: IllegalArgumentException) { println(problem.message) }
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "FileForEachBlock",
            expected: "512/512/65/true\n512/9/90/true\ndefault 4096/521\nnull\ncallback\n"
        )
    }
}
#endif
