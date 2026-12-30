#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private func runWithStdin(_ source: String, moduleName: String, shellInvocation: String) throws -> String {
    var normalizedStdout = ""
    try withTemporaryFile(contents: source) { path in
        let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        defer { removeTestExecutable(atPath: outputBase) }
        let ctx = try runCodegenPipeline(
            inputPath: path,
            moduleName: moduleName,
            emit: .executable,
            outputPath: outputBase
        )
        try LinkPhase().run(ctx)

        let result = try CommandRunner.run(
            executable: "/bin/sh",
            arguments: ["-c", shellInvocation, "sh", outputBase]
        )
        normalizedStdout = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
    }
    return normalizedStdout
}

@Suite
struct CodegenBackendIOHelpersTests {

    @Test
    func testCodegenBuildStringAppendTypedValuesProducesCorrectly() throws {
        let source = """
        fun main() {
            val text = buildString {
                append("value=")
                append('A')
                append(" ")
                append(true)
                append(" ")
                append(42)
                append(" ")
                append(100L)
                append(" ")
                append(3.5f)
                append(" ")
                append(2.25)
                append(" ")
                val nothing: String? = null
                append(nothing)
            }
            println(text)
        }
        """

        try assertKotlinOutput(source, moduleName: "BuildStringAppendTypedValuesRuntime", expected: "value=A true 42 100 3.5 2.25 null\n")
    }

    @Test
    func testCodegenBuildStringBuilderProducesMutableBuilder() throws {
        let source = """
        fun main() {
            val sb = buildStringBuilder {
                append("hello")
                appendLine()
                appendRange("world!", 0, 5)
            }
            sb.append("!")
            println(sb.toString())
            try {
                println(buildStringBuilder(-1) { append("bad") }.toString())
            } catch (e: Throwable) {
                println("caught")
            }
        }
        """

        try assertKotlinOutput(source, moduleName: "BuildStringBuilderRuntime", expected: "hello\nworld!\ncaught\n")
    }

    @Test
    func testCodegenReadLineEOFReturnsNull() throws {
        let source = """
        fun main() {
            val line = readLine()
            println(line)
        }
        """

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadLineEOF", shellInvocation: "\"$1\" </dev/null")
        #expect(normalizedStdout == "null\n")
    }

    @Test
    func testCodegenReadLineEmptyLineReturnsEmptyString() throws {
        let source = """
        fun main() {
            val line = readLine()
            println(line)
        }
        """

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadLineEmptyLine", shellInvocation: "printf '\\n' | \"$1\"")
        #expect(normalizedStdout == "\n")
    }

    @Test
    func testCodegenReadlnReturnsInputLine() throws {
        let source = """
        fun main() {
            val line = readln()
            println(line)
        }
        """

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadlnInput", shellInvocation: "echo hello | \"$1\"")
        #expect(normalizedStdout == "hello\n")
    }

    @Test
    func testCodegenReadLineEchoesInputLine() throws {
        let source = """
        fun main() {
            val line = readLine()
            println("line: $line")
        }
        """

        let normalizedStdout = try runWithStdin(
            source,
            moduleName: "ReadLineEchoInput",
            shellInvocation: "printf 'hello\\n' | \"$1\""
        )
        #expect(normalizedStdout == "line: hello\n")
    }

    @Test
    func testCodegenReadLinePreservesEmbeddedNULAndUTF16Units() throws {
        let source = """
        fun main() {
            repeat(4) {
                val line = readLine()
                if (line == null) {
                    println("EOF")
                } else {
                    println(line.length)
                    for (c in line) println(c.code)
                }
            }
        }
        """
        let normalizedStdout = try runWithStdin(
            source,
            moduleName: "ReadLineUTF8AndNUL",
            shellInvocation: "printf 'A\\000B\\n\\n\\303\\251\\360\\237\\230\\200' | \"$1\""
        )
        #expect(normalizedStdout == "3\n65\n0\n66\n0\n3\n233\n55357\n56832\nEOF\n")
    }

    @Test
    func testCodegenReadlnEOFThrows() throws {
        let source = try diffCaseSource("readln_basic.kt")

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadlnEOF", shellInvocation: "\"$1\" </dev/null")
        #expect(
            normalizedStdout.contains("EOF"),
            "Expected EOF-related message, got: \(normalizedStdout)"
        )
    }

    @Test
    func testCodegenReadlnOrNullReturnsInputLine() throws {
        let source = """
        fun main() {
            val line = readlnOrNull()
            println(line)
        }
        """

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadlnOrNullInput", shellInvocation: "echo hello | \"$1\"")
        #expect(normalizedStdout == "hello\n")
    }

    @Test
    func testCodegenReadlnOrNullEOFReturnsNull() throws {
        let source = """
        fun main() {
            val line = readlnOrNull()
            println(line)
        }
        """

        let normalizedStdout = try runWithStdin(source, moduleName: "ReadlnOrNullEOF", shellInvocation: "\"$1\" </dev/null")
        #expect(normalizedStdout == "null\n")
    }

    @Test
    func testCodegenPrintNoArgIsNoOp() throws {
        let source = """
        fun main() {
            print()
            println("done")
        }
        """

        try assertKotlinOutput(source, moduleName: "PrintNoArgRuntime", expected: "done\n")
    }
}
#endif
