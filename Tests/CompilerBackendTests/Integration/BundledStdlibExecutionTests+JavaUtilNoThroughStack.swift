@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func testJavaUtilNoSuchElementExceptionImportConstructsAndCatches(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            """
            import java.util.NoSuchElementException
            import java.util.NoSuchElementException as JavaNoSuchElementException

            fun main() {
                val noArgument = NoSuchElementException()
                check(noArgument.message == null)

                val created = JavaNoSuchElementException("empty")
                val kotlinType: kotlin.NoSuchElementException = created
                check(kotlinType === created)
                check(kotlinType.message == "empty")
                check(kotlinType.toString() == "java.util.NoSuchElementException: empty")

                try {
                    throw created
                } catch (caught: NoSuchElementException) {
                    check(caught === created)
                    println(caught.message)
                }
            }
            """,
            expectedOutput: "empty\n",
            moduleName: "KUU2296JavaUtilNoSuchElementException",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testPropertiesGetPropertyElvisDefaultMatchesJvm() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu4451_properties_getproperty.kt", file: #filePath),
            expectedOutput: """
            d
            null
            v
            d
            inherited
            d
            empty
            fb

            """,
            allowDefaultStdlibLibrary: false
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func javaUtilStackMatchesItsJvmContract(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("stack.kt").path
        let output = directory.appendingPathComponent("stack").path
        try diffCaseSource("kuu_1898_java_util_stack.kt", file: #filePath).write(
            toFile: input, atomically: true, encoding: .utf8
        )

        let options = CompilerOptions(
            moduleName: "KUU1898JavaUtilStack",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: fromSource ? nil : try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: !fromSource
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "b\na\n1\nfalse\na\ntrue\npop:empty\npeek:empty\n2\n1\n0\n")
    }
}
