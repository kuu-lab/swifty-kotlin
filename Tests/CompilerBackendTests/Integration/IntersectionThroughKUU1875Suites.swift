@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct IntersectionSmartCastMemberDispatchTests {
    @Test
    func prefersMemberWithMoreSpecificReturnType() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_2104_intersection_smartcast_member_dispatch.kt", file: #filePath),
            expectedOutput: "OK\n"
        )
    }
}

@Suite(.serialized)
struct JavaLangClassLoaderTests {
    @Test
    func classLoaderGetterWorksWithFreshStdlibArtifact() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let library = try testStdlibArtifactPath()
        let source = """
        import java.lang.Class
        import java.lang.ClassLoader

        object ResourceOwner
        fun loader() = ResourceOwner.javaClass.classLoader
        fun nullableLoader(): ClassLoader? = loader()
        fun classToken(): Class<ResourceOwner> = ResourceOwner.javaClass
        fun assertionsEnabled(): Boolean = ResourceOwner.javaClass.desiredAssertionStatus()

        fun main() {
            println(classToken() != null)
            println(nullableLoader() != null)
            println(assertionsEnabled())
        }
        """
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).path
        defer { try? FileManager.default.removeItem(atPath: output) }

        try withTemporaryFile(contents: source) { input in
            let options = CompilerOptions(
                moduleName: "KUU2285ClassLoader",
                inputs: [input],
                outputPath: output,
                emit: .executable,
                target: defaultTargetTriple(),
                optLevel: try #require(OptimizationLevel(rawValue: optimization)),
                includeStdlib: false,
                stdlibLibraryPath: library,
                allowDefaultStdlibLibrary: false
            )
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        }

        let result = try CommandRunner.run(
            executable: "/usr/bin/env",
            arguments: [
                "-u", "KK_ASSERTIONS_ENABLED", "-u", "KOTLIN_ASSERTIONS_ENABLED",
                "KK_ASSERTIONS_ENABLED=1", output,
            ]
        )
        #expect(result.exitCode == 0, "Unexpected exit code: \(result.stderr)")
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == "true\ntrue\ntrue\n")
    }
}

@Suite
struct KUU1875NestedWorkflowMapArgumentsTests {
    @Test(arguments: [false, true])
    func methodArgumentsPreserveNestedMapTypes(allowDefaultStdlibLibrary: Bool) throws {
        let source = try diffCaseSource("kuu1875_nested_workflow_method_maps.kt", file: #filePath)
        let stdlibArtifactPath = allowDefaultStdlibLibrary ? try testStdlibArtifactPath() : nil
        do {
            let optLevel = TestOptimization.defaultLevel
            try withTemporaryFile(contents: source) { inputPath in
                let outputPath = FileManager.default.temporaryDirectory
                    .appendingPathComponent(UUID().uuidString).path
                defer { try? FileManager.default.removeItem(atPath: outputPath) }

                let context = try runCodegenPipeline(
                    inputPath: inputPath,
                    moduleName: "KUU1875NestedWorkflowMapArguments",
                    emit: .executable,
                    outputPath: outputPath,
                    optLevel: optLevel,
                    allowDefaultStdlibLibrary: allowDefaultStdlibLibrary,
                    stdlibLibraryPath: stdlibArtifactPath
                )
                let errors = context.diagnostics.diagnostics.filter { $0.severity == .error }
                #expect(errors.isEmpty, "compiler errors: \(errors.map(\.message).joined(separator: "; "))")
                try LinkPhase().run(context)
                let result = try CommandRunner.run(executable: outputPath, arguments: [])
                #expect(result.exitCode == 0, "stderr: \(result.stderr)")
                #expect(result.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "A\n")
            }
        }
    }
}
