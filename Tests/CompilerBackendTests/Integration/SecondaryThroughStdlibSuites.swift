#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct SecondaryConstructorReturnUnitExecutionTests {
    @Test
    func returnUnitExitsSecondaryConstructor() throws {
        let source = """
        class A {
            val prop: Int
            constructor(arg: Boolean) {
                if (arg) { prop = 1; return Unit }
                prop = 2
            }
        }
        fun main() {
            println(A(true).prop)
            println(A(false).prop)
        }
        """
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("secondary-constructor-return-unit.kt")
        let output = directory.appendingPathComponent("secondary-constructor-return-unit")
        try source.write(to: input, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "SecondaryConstructorReturnUnit",
            inputs: [input.path],
            outputPath: output.path,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        )

        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let execution = try CommandRunner.run(executable: output.path, arguments: [], timeout: 10)
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout == "1\n2\n")
        #expect(execution.stderr.isEmpty)
    }
}

@Suite(.serialized)
struct SiblingLocalFunctionCaptureTests {
    @Test(arguments: [(true, 0), (false, 0), (false, 2)])
    func siblingCallsForwardCalleeCaptures(lane: (Bool, Int)) throws {
        try compileAndRun(
            diffCaseSource("sibling_local_function_captures.kt", file: #filePath),
            expectedOutput: "13.0\n33.0\n33.0\n3.0\n",
            fromSource: lane.0, optimization: lane.1
        )
    }

    private func compileAndRun(
        _ source: String, expectedOutput: String, fromSource: Bool, optimization: Int
    ) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let target = CompilerTestSupport.defaultTargetTriple()
        let library = fromSource ? nil : try StdlibArtifactBuilder.build(
            outputBase: directory.appendingPathComponent("stdlib").path, target: target
        )
        let options = CompilerOptions(
            moduleName: "KUU2328SiblingCapture", inputs: [input], outputPath: output,
            emit: .executable, target: target,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: fromSource, stdlibLibraryPath: library,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let execution = try CommandRunner.run(executable: output, arguments: [])
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout == expectedOutput)
        #expect(execution.stderr.isEmpty)
    }
}

@Suite(.serialized)
struct StdlibSnapshotDeferredInlineTests {
    @Test
    func deferredStdlibInlineCallsLinkAndRunThroughTheArtifact() throws {
        TestStdlibCache.shared.prepare()

        try compileAndRunKotlin(
            """
            fun main() {
                println(lazy { 5 }.value)
                println(listOf(1, 2, 3).map { it * 2 })
                println(run { 7 })
            }
            """,
            expectedOutput: "5\n[2, 4, 6]\n7\n",
            moduleName: "StdlibSnapshotDeferredInline",
            allowDefaultStdlibLibrary: true
        )
    }
}
#endif
