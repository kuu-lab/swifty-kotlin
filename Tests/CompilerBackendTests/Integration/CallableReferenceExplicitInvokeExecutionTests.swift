import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct CallableReferenceExplicitInvokeExecutionTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent(
            "Tests/SharedFixtures/Kotlin/callable_reference_explicit_invoke.kt"), encoding: .utf8)
    }

    // Verified against kotlinc 2.4.20 for both the standalone source and
    // separate producer/consumer compilation of the same declarations.
    private let expectedOutput = """
    7
    7
    add
    7
    5
    12
    13
    7
    8
    10
    12
    generic
    14
    15
    127
    7
    null
    7
    null
    9
    21
    9
    add
    9
    16
    applyOne
    22
    13
    31
    12
    true
    """ + "\n"

    @Test
    func explicitReferenceInvocationMatchesJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("reference.kt").path
        let output = directory.appendingPathComponent("reference").path
        try fixture().write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CallableReferenceInvoke", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }

    @Test
    func chainedExtensionPropertyReferenceInvokesCapturedFunction() throws {
        let source = """
        val (Int.() -> String).foo: String get() = this(1)
        fun Int.test1(): String = "O"

        fun main() {
            val direct: Int.() -> String = Int::test1
            val chained = Int::test1::foo
            if (direct(1) != "O" || chained() != "O") {
                val failure: Any = null!!
            }
        }
        """
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("reference.kt").path
        let output = directory.appendingPathComponent("reference").path
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ChainedExtensionPropertyReference",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: TargetTriple.hostDefault(),
            optLevel: .O0,
            includeStdlib: false,
            allowDefaultStdlibLibrary: false
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "O\(0): \(result.stderr)")
        #expect(result.stderr.isEmpty, "O\(0)")
    }

    @Test
    func libraryExportsInferredReferenceSignature() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try fixture()
        let boundary = try #require(source.range(of: "fun main() {"))
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let producer = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("CallableReferenceProducer").path
        try ("package producer\n" + String(source[..<boundary.lowerBound]))
            .write(toFile: producer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CallableReferenceProducer", inputs: [producer], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let consumer = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import producer.*\n" + String(source[boundary.lowerBound...]))
            .write(toFile: consumer, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CallableReferenceConsumer", inputs: [consumer], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }
}
