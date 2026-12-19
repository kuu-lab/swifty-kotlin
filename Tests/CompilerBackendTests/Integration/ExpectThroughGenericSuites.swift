#if canImport(Testing)
@testable import CompilerBackend
@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExpectActualEnumCompanionExecutionTests {
    @Test
    func actualCompanionMemberCallLinks() throws {
        try compileAndRunKotlin(
            """
            package x
            expect enum class E { A; companion object { fun h(): Int } }
            actual enum class E { A; actual companion object { actual fun h(): Int = 3 } }
            fun main() { println(E.h()) }
            """,
            expectedOutput: "3\n",
            moduleName: "KUU2348ExpectActualEnumCompanion"
        )
    }
}

@Suite(.serialized)
struct ExtensionPropertyCallbackInvocationTests {
    @Test func interfaceExtensionPropertyCallbackCompilesAtO2() throws {
        let source = """
        interface Provider {
            val Int.callback: () -> Int
            fun use(): Int = 2.callback()
        }
        class Concrete : Provider {
            override val Int.callback: () -> Int get() = { this + 20 }
        }
        fun main() {
            val provider: Provider = Concrete()
            provider.use()
        }
        """
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("extension-property-callback.kt").path
        let output = directory.appendingPathComponent("extension-property-callback.ll").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ExtensionPropertyCallbackInvocation",
            inputs: [input],
            outputPath: output,
            emit: .llvmIR,
            target: TargetTriple.hostDefault(),
            optLevel: .O2,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        ))
        try assertCompilationSucceeded(result, context: "interface member extension property callback at O2")
        #expect(FileManager.default.fileExists(atPath: output))
    }
}

@Suite(.serialized)
struct FunInterfaceExtensionReceiverExecutionTests {
    @Test
    func receiverArgumentsReachSamImplementations() throws {
        try compileAndRunKotlin(
            try diffCaseSource("kuu_3190_fun_interface_receiver_dispatch.kt", file: #filePath),
            expectedOutput: "OK\nOK\nOK\nOK\n",
            moduleName: "KUU3190FunInterfaceExtensionReceiver",
            allowDefaultStdlibLibrary: true,
            expectedStderr: ""
        )
    }
}

@Suite(.serialized)
struct GenericValueClassAnyBackingIsCheckTests {
    @Test
    func genericAnyBackingPreservesRuntimeTypeChecks() throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = "annotation class JvmInline\n\n"
            + (try diffCaseSource("kuu_3411_generic_value_class_any_check.kt", file: #filePath))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        let input = directory.appendingPathComponent("generic-value-class-any-check.kt")
        let output = directory.appendingPathComponent("generic-value-class-any-check")
        try source.write(to: input, atomically: true, encoding: .utf8)

        let options = CompilerOptions(
            moduleName: "KUU3411GenericValueClassAnyCheck",
            inputs: [input.path],
            outputPath: output.path,
            emit: .executable,
            target: TargetTriple.hostDefault(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))

        let execution = try CommandRunner.run(executable: output.path, arguments: [], timeout: 10)
        #expect(execution.exitCode == 0, "\(execution.stderr)")
        #expect(execution.stdout.isEmpty)
        #expect(execution.stderr.isEmpty)
    }
}
#endif
