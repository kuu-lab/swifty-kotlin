#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct CodegenBackendKotlinTextAggregationEdgeCasesTests {

    @Test func testKotlinTextReduceOrNullEdgeCases() throws {
        let source = """
        fun reduceFromSequence(value: CharSequence): Char? {
            return value.reduceOrNull { acc, ch -> if (ch == 'b') ch else acc }
        }

        fun main() {
            println(reduceFromSequence("abc") ?: 'x')
            println("abcd".reduceOrNull { acc, ch -> if (acc == 'a') acc else ch } ?: 'x')
            println("".reduceOrNull { acc, ch -> acc } ?: 'x')
        }
        """

        try withTemporaryFile(contents: source) { path in
            let outputBase = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: path,
                moduleName: "KotlinTextReduceOrNullEdgeCases",
                emit: .executable,
                outputPath: outputBase
            )
            try LinkPhase().run(ctx)

            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            let out = result.stdout.replacingOccurrences(of: "\r\n", with: "\n")
            let expected =
                """
                b
                a
                x
                """
                + "\n"
            #expect(out == expected)
        }
    }
}
#endif
