#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CodegenBackendCollectionHOFRewriteLeanTests {
    @Test
    func genericArraysListsTransformsAndExceptionsRunNatively() throws {
        let source = """
        fun explode(): Int { throw IllegalStateException("boom") }

        fun main() {
            val values = listOf(1, 2, 3)
            val zipped = values.zip(listOf("a", "b"))
            println(zipped)
            println(zipped.unzip().second)
            println(values.zip(arrayOf("x", "y")))
            println(values.zip(arrayOf(6, 7)) { left, right -> left + right })
            val mappedWithoutCapture = values.zip(listOf(4, 5)) { left, right -> left to right }
            println(mappedWithoutCapture)
            val offset = 1
            val mapped = values.zip(listOf(4, 5)) { left, right -> (left + offset) to right }
            println(mapped.unzip().second)
            val adjacent = values.zipWithNext()
            println(adjacent)
            println(adjacent.unzip().first)
            val sums = values.zipWithNext { left, right -> left + right + offset }
            println(sums.zip(listOf("p", "q")))
            try {
                values.zip(listOf(1, 2)) { _, _ -> explode() }
            } catch (_: IllegalStateException) {
                println("caught zip")
            }
            try {
                values.zipWithNext { _, _ -> explode() }
            } catch (_: IllegalStateException) {
                println("caught zipWithNext")
            }
        }
        """

        let expected = """
            [(1, a), (2, b)]
            [a, b]
            [(1, x), (2, y)]
            [7, 9]
            [(1, 4), (2, 5)]
            [4, 5]
            [(1, 2), (2, 3)]
            [1, 2]
            [(4, p), (6, q)]
            caught zip
            caught zipWithNext
            """ + "\n"
        let stdlibLibraryPath = ProcessInfo.processInfo.environment["KSWIFTK_TEST_STDLIB_KLIB"]
        try withTemporaryFile(contents: source) { inputPath in
            let outputBase = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            let ctx = try runCodegenPipeline(
                inputPath: inputPath,
                moduleName: "CollectionHOFRewriteLean",
                outputPath: outputBase,
                stdlibLibraryPath: stdlibLibraryPath,
                prepareTestStdlibCache: stdlibLibraryPath == nil
            )
            try LinkPhase().run(ctx)
            let result = try CommandRunner.run(executable: outputBase, arguments: [])
            #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expected)
        }
    }
}
#endif
