@testable import CompilerCore
import Foundation
import Testing

extension BundledStdlibExecutionTests {
    @Test(arguments: [false, true])
    func genericBoundMemberDispatchCheckcast(fromArtifact: Bool) throws {
        let optimization = TestOptimization.defaultLevel.rawValue
        let source = try diffCaseSource(
            "kuu_3786_generic_superclass_bound_dispatch.kt",
            file: #filePath
        )
        try compileAndRunKotlin(
            source,
            expectedOutput: """
            iface-get OK
            iface-set OK
            class-bound OK
            contra-bound OK
            safe-bound OK
            42
            7
            9

            """,
            moduleName: "GenericBoundMemberDispatchCheckcast",
            allowDefaultStdlibLibrary: fromArtifact,
            optLevel: try #require(OptimizationLevel(rawValue: optimization))
        )
    }

}

extension BundledStdlibExecutionTests {
    @Test(arguments: [true, false])
    func testGenericNullComparisonsRespectNullableTypeArguments(allowDefaultStdlibLibrary: Bool) throws {
        try compileAndRunKotlin(
            """
            class NullChecks<T> {
                fun equal(value: T): Boolean = value == null
                fun unequal(value: T): Boolean = value != null
                fun identical(value: T): Boolean = null === value
                fun distinct(value: T): Boolean = null !== value
            }
            fun main() {
                val checks = NullChecks<Long?>()
                println(checks.equal(null))
                println(checks.unequal(null))
                println(checks.identical(null))
                println(checks.distinct(null))
                println(checks.equal(Long.MIN_VALUE))
                println(checks.unequal(Long.MIN_VALUE))
                println(checks.identical(Long.MIN_VALUE))
                println(checks.distinct(Long.MIN_VALUE))
                println(NullChecks<String?>().equal(null))
                println(NullChecks<String?>().equal("a"))
            }
            """,
            expectedOutput: "true\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\ntrue\ntrue\nfalse\n",
            moduleName: "KUU1897GenericNullComparison",
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
    }
}

extension BundledStdlibExecutionTests {
    @Test
    func testGenericNumericInputLiteralRuntime() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<4 { root.deleteLastPathComponent() }
        let cases = root.appendingPathComponent("Tests/SharedFixtures/Kotlin", isDirectory: true)
        let source = try Data(contentsOf: cases.appendingPathComponent("generic_numeric_input_literals.kt"))
        let expected = try Data(contentsOf: cases.appendingPathComponent("generic_numeric_input_literals.expected"))
        try #require(FileFingerprint.sha256Hex(source)
                     == "0b94772cfa5e11d69aae618be617a199d4935432890dfadd20baeee656676514")
        try #require(FileFingerprint.sha256Hex(expected)
                     == "51aefe1137a973e04d7f9ab09a0ff3cdbadcb471b038cb6c055fba14b6d1743e")

        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("original.kt")
        try source.write(to: input)
        let copiedSource = try Data(contentsOf: input)
        try #require(copiedSource == source)
        let executable = directory.appendingPathComponent("original")
        let options = CompilerOptions(
            moduleName: "KUU1769GenericNumericInputs",
            inputs: [input.path], outputPath: executable.path, emit: .executable,
            target: TargetTriple.hostDefault(), optLevel: .O0,
            allowDefaultStdlibLibrary: false
        )
        try #require(options.stdlibLibraryPath == nil)
        try #require(options.includeStdlib)
        try #require(!options.allowDefaultStdlibLibrary)
        let result = makeTestDriver().runForTesting(options: options)
        try assertCompilationSucceeded(result)
        let compiledSource = try Data(contentsOf: input)
        try #require(compiledSource == source)
        try #require(FileManager.default.isExecutableFile(atPath: executable.path))
        let execution = try CommandRunner.run(executable: executable.path, arguments: [], timeout: 10)
        #expect(execution.exitCode == 0)
        #expect(Data(execution.stdout.utf8) == expected)
        let executedSource = try Data(contentsOf: input)
        #expect(executedSource == source)
    }
}
