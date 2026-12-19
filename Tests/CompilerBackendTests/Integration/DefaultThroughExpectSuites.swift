#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct DefaultArgumentsMoreThan64ExecutionTests {
    @Test func evaluatesDefaultArgumentsAcrossMaskWords() throws {
        let parameters64 = (1 ... 64).map { "p\($0): Int = \($0)" }.joined(separator: ", ")
        let parameters70 = (1 ... 70).map { "p\($0): Int = \($0)" }.joined(separator: ", ")

        try compileAndRunKotlin(
            """
            fun Char.beforeMaskBoundary(\(parameters64)): Int = p64
            fun Char.afterMaskBoundary(\(parameters70)): Int = p65 * 100 + p70

            fun main() {
                println('x'.beforeMaskBoundary())
                println('x'.afterMaskBoundary())
            }
            """,
            expectedOutput: "64\n6570\n",
            moduleName: "KUU2863DefaultArgumentsMoreThan64"
        )
    }
}

@Suite(.serialized)
struct DynamicITableDefaultFallbackLinkTests {
    @Test func prelinkedStdlibLinksAndExecutesListSearchAndCoroutineContextDefaults() throws {
        let source = """
        import kotlin.coroutines.ContinuationInterceptor
        import kotlin.coroutines.EmptyCoroutineContext

        fun <T : List<String>> dynamicIndexOf(list: T, target: String): Int = list.indexOf(target)
        fun <T : List<String>> dynamicLastIndexOf(list: T, target: String): Int = list.lastIndexOf(target)

        fun main() {
            val items = listOf("a", "b", "a")
            println(dynamicIndexOf(items, "a"))
            println(dynamicLastIndexOf(items, "a"))
            val ctx = EmptyCoroutineContext
            println(ctx[ContinuationInterceptor] == null)
            println(ctx.minusKey(ContinuationInterceptor) === EmptyCoroutineContext)
        }
        """
        try assertKotlinOutput(
            source,
            moduleName: "DynamicITableDefaultFallbackLink",
            expected: "0\n2\ntrue\ntrue\n"
        )
    }
}

@Suite(.serialized)
struct ExpectActualDefaultArgumentExecutionTests {
    @Test
    func defaultArgumentStubForExpectCallsTheActualImplementation() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        try withTemporaryFiles(contents: [
            """
            package kuu2350
            expect fun render(value: Int, suffix: String = "!"): String
            """,
            """
            package kuu2350
            actual fun render(value: Int, suffix: String): String = "$value$suffix"

            fun main() {
                println(render(7))
                println(render(8, "?"))
            }
            """,
        ]) { inputs in
            let output = directory.appendingPathComponent("expect-actual-defaults").path
            let options = CompilerOptions(
                moduleName: "KUU2350ExpectActualDefaults",
                inputs: inputs,
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                stdlibLibraryPath: try testStdlibArtifactPath()
            )
            try assertCompilationSucceeded(
                makeTestDriver().runForTesting(options: options),
                context: "expect/actual default argument dispatch"
            )

            let result = try CommandRunner.run(executable: output, arguments: [])
            #expect(result.exitCode == 0, "Execution failed: \(result.stderr)")
            #expect(result.stdout == "7!\n8?\n")
            #expect(result.stderr.isEmpty)
        }
    }
}
#endif
