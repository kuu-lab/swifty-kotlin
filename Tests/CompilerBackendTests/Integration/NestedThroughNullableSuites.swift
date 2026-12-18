@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing

@Suite(.serialized)
struct NestedBlockLocalFunctionExecutionTests {
    @Test(arguments: [false, true])
    func upstreamAndNestedBlockCasesExecute(useArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        if useArtifact { TestStdlibCache.shared.prepare() }
        try compileAndRunKotlin(
            diffCaseSource("kuu_2247_nested_block_local_functions.kt", file: #filePath),
            expectedOutput: "OK\nOK\nOK\nwhile\nfor\nlambda\ninnerouter\n",
            moduleName: "KUU2247NestedBlockLocalFunctions",
            allowDefaultStdlibLibrary: useArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: "",
            requireNoCompilerDiagnostics: true
        )
    }
}

@Suite(.serialized)
struct NestedClassInObjectExecutionTests {
    private let expectedOutput = "OK\n1\n"

    @Test(arguments: [false, true])
    func enclosingSingletonCallsRunWithDefaultAndExplicitStdlibs(
        useExplicitStdlibLibrary: Bool
    ) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource("kuu_2321_nested_class_in_object.kt")
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("input.kt").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("program").path

        let stdlib = useExplicitStdlibLibrary ? try testStdlibArtifactPath() : nil
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NestedClassInObjectO\(optimization)",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: true
        ))

        let mode = useExplicitStdlibLibrary ? "explicit fresh .kklib" : "default stdlib artifact"
        try assertCompilationSucceeded(result, context: "\(mode), O\(optimization)")
        let execution = try CommandRunner.run(executable: output, arguments: [])
        #expect(execution.exitCode == 0, "Execution stderr: \(execution.stderr)")
        #expect(execution.stdout.replacingOccurrences(of: "\r\n", with: "\n") == expectedOutput)
    }
}

@Suite(.serialized)
struct NullableReferenceBackedValueClassTests {
    @Test(arguments: [false, true])
    func nullableReferenceFieldReadsPreservePayload(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        try compileAndRunKotlin(
            try diffCaseSource("value_class_nullable_reference_field.kt", file: #filePath),
            expectedOutput: "shared\ntrue\nfalse\nshared\ntrue\ntrue\nshared\ntrue\ntrue\ntrue\nnull\nfalse\ntrue\nshared\ntrue\n",
            moduleName: "NullableReferenceBackedValueClass",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            expectedStderr: ""
        )
    }
}

@Suite
struct NullableULongValueClassTypeChecksTests {
    @Test
    func boxedValueClassDoesNotPassUnderlyingULongTypeCheck() throws {
        try compileAndRunKotlin(
            """
            @JvmInline value class Counter(val raw: ULong)

            fun boxed(counter: Counter): Any = counter

            fun main() {
                val value: Any = boxed(Counter(7uL))
                val primitive: Any = 7uL
                println(value is ULong)
                println(value is Counter)
                println((value as? ULong) == null)
                println((value as? Counter)?.raw)
                println(primitive is ULong)
                println((primitive as? ULong)?.toString())
            }
            """,
            expectedOutput: "false\ntrue\ntrue\n7\ntrue\n7\n",
            moduleName: "NullableULongValueClassTypeChecks"
        )
    }
}
