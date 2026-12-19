#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct GenericValueClassTypeParameterCastTests {
    @Test
    func genericValueClassTypeParameterCastReturnsNormally() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = """
        annotation class JvmInline

        @JvmInline
        value class R<T>(val a: Any?) {
            fun typed(): T = a as T
        }

        // Preserve the original println call shape without compiling the full stdlib in this test.
        fun println(value: Boolean) {
            if (!value) {
                val invalid: Any? = null
                invalid!!
            }
        }

        fun main() {
            val r = R<Int>(19)
            println(r.typed() == 19)
        }
        """

        try withTemporaryFile(contents: source) { input in
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let options = CompilerOptions(
                moduleName: "KUU3620GenericValueClassTypeParameterCast",
                inputs: [input],
                outputPath: output,
                emit: .executable,
                target: TargetTriple.hostDefault(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                includeStdlib: false,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

            let execution = try CommandRunner.run(executable: output, arguments: [], timeout: 10)
            #expect(execution.exitCode == 0, "\(execution.stderr)")
            #expect(execution.stdout.isEmpty)
            #expect(execution.stderr.isEmpty)
        }
    }
}

@Suite
struct IOPathExtensionsTests {
    @Test
    func pathOperationsCompileWithBundledArtifact() throws {
        try assertKotlinCompilesToObject(
            """
            import kotlinx.io.files.*

            fun main() {
                val path = Path("/a/b/c.txt")
                println(Path("/").isRoot)
                println(Path("relative").isRelative)
                println(path / "d.txt")
                println(path.resolve("d.txt"))
                println(Path("/a/x/../b").normalize())
                println(path.relativeTo(Path("/a")))
                println(path.startsWith(Path("/a/b")))
                println(path.endsWith("c.txt"))
                println(Path("archive.tar.gz").nameWithoutExtension)
                println(Path("a/../../b").normalize())
                println(Path("/../../a").normalize())
                println(Path("/a").resolve(Path("/x")))
            }
            """,
            moduleName: "IOPathExtensionsTest"
        )
    }
}

@Suite(.serialized)
struct InlineLambdaProducerCaptureTests {
    @Test
    func inlineCapturedLambdaUsesItsProducerCapture() throws {
        TestStdlibCache.shared.prepare()
        try compileAndRunKotlin(
            """
            inline fun <T> apply(block: () -> T): T = block()

            fun main() {
                val prefix = "capture:"
                println(apply { prefix + "kept" })
            }
            """,
            expectedOutput: "capture:kept\n",
            moduleName: "InlineLambdaProducerCapture"
        )
    }
}
#endif
