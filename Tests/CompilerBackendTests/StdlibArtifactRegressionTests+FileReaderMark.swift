@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Testing

extension StdlibArtifactRegressionTests {
    @Test func testFileReaderRejectsMarkAndReset() throws {
        let artifact = try Self.buildStdlibArtifact()
        try withTemporaryFile(contents: "abc", fileExtension: "txt") { path in
            let source = """
            import java.io.FileReader
            import java.io.IOException
            import java.io.Reader

            fun probe(reader: FileReader, limit: Int) {
                println(reader.markSupported())
                try {
                    reader.mark(limit)
                    println("marked")
                } catch (e: IOException) {
                    println(e.message)
                }
                try {
                    reader.reset()
                    println("reset")
                } catch (e: IOException) {
                    println(e.message)
                }
            }

            fun main() {
                val reader = FileReader("\(path)")
                probe(reader, 1)
                println(reader.read())
                probe(reader, -1)
                println(reader.skip(2L))
                println(reader.read())
                val base: Reader = reader
                base.close()
                probe(reader, 1)
            }
            """
            let unsupported = "false\nmark() not supported\nreset() not supported\n"
            let expected = unsupported + "97\n" + unsupported + "2\n-1\n" + unsupported
            for library in [nil, artifact] as [String?] {
                for level in [OptimizationLevel.O0, .O2] {
                    try assertKotlinExecutableOutput(
                        source,
                        moduleName: "FileReaderMark",
                        expected: expected,
                        expectEmptyStderr: true,
                        optLevel: level,
                        stdlibLibraryPath: library,
                        allowDefaultStdlibLibrary: false,
                        requireNoDiagnosticErrors: true
                    )
                }
            }
        }
    }
}
