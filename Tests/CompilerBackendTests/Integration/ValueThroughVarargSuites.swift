#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite(.serialized)
struct ValueClassAnonymousObjectDefaultArgumentExecutionTests {
    @Test
    func nullableUnderlyingValueClassDefaultCanUseAnonymousObject() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = """
        annotation class JvmInline

        open class FooA(val string: String)

        @JvmInline
        value class BarA(val foo: FooA? = object: FooA("A") {})

        fun main() {
            val matches = BarA().foo?.string == "A"
            // The executable has no stdlib, so use division to expose a bad value.
            val divisor = if (matches) 1 else 0
            val probe = 1 / divisor
        }
        """
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("value-class-anonymous-default.kt")
        let output = directory.appendingPathComponent("value-class-anonymous-default")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "ValueClassAnonymousObjectDefaultArgument",
            inputs: [input.path],
            outputPath: output.path,
            emit: .executable,
            target: CompilerTestSupport.defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let execution = try CommandRunner.run(
            executable: output.path,
            arguments: [],
            timeout: 10
        )
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout.isEmpty)
        #expect(execution.stderr.isEmpty)
    }
}

@Suite(.serialized)
struct ValueClassBoundCallableReferenceInlineExecutionTests {
    @Test
    func boundValueClassMethodReferencesExecuteThroughInlineFunction() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let source = try diffCaseSource(
            "kuu_3410_value_class_bound_callable_reference_inline.kt",
            file: #filePath
        )
        let input = directory.appendingPathComponent("bound_reference.kt").path
        let output = directory.appendingPathComponent("bound_reference").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)

        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "KUU3410ValueClassBoundReferenceInline",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: try testStdlibArtifactPath()
        )))

        let result = try CommandRunner.run(executable: output, arguments: [], timeout: 10)
        #expect(result.exitCode == 0, "unexpected stderr: \(result.stderr)")
        #expect(result.stdout == "0\n1\n2\n3\n4\n5\n6\n7\n")
    }
}

@Suite(.serialized)
struct VarargTrailingReceiverLambdaTests {
    @Test(arguments: [false, true])
    func receiverLambdaAfterVarargMatchesJVM(fromSource: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let fixture = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/VarargTrailingReceiverLambda/vararg_trailing_receiver_lambda.kt")
        let input = directory.appendingPathComponent("receiver.kt").path
        try String(contentsOf: fixture, encoding: .utf8).write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("receiver").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "VarargTrailingReceiver", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: fromSource ? nil : try testStdlibArtifactPath(), allowDefaultStdlibLibrary: !fromSource
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        let expected = try String(contentsOf: repository.appendingPathComponent(
            "Tests/CompilerBackendTests/Fixtures/VarargTrailingReceiverLambda/vararg_trailing_receiver_lambda.expected"), encoding: .utf8)
        #expect(result.stdout == expected)
    }
}
#endif
