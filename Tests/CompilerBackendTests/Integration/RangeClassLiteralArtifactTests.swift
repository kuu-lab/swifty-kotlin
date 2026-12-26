import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct RangeClassLiteralArtifactTests {
    private func expectedOutput(_ fixture: String) throws -> String {
        try diffCaseSource(fixture.replacingOccurrences(of: ".kt", with: ".expected"))
    }

    private func run(_ output: String, expected: String) throws {
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stderr.isEmpty)
        #expect(result.stdout == expected)
    }

    @Test
    func byteStringIndicesClassIdentity() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let fixture = "kotlinx_io_bytestring_indices_class.kt"
        let source = try diffCaseSource(fixture)
        let expected = try expectedOutput(fixture)
        let input = directory.appendingPathComponent(fixture).path
        let output = input + ".out"
        try source.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RangeClassLiteral", inputs: [input], outputPath: output,
            emit: .executable, target: defaultTargetTriple(),
            optLevel: .O0,
            stdlibLibraryPath: stdlib, allowDefaultStdlibLibrary: true
        )))
        try run(output, expected: expected)
    }

    @Test
    func producerConsumerPreservesRangeClassifier() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let api = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("RangeAPI").path
        try """
        package range.api
        import kotlin.reflect.KClass
        fun name(value: Any): String? = value::class.simpleName
        fun classifier(value: Any): KClass<*> = value::class
        fun erased(): Any = 1..2
        fun literal(): KClass<*> = IntRange::class
        """.write(toFile: api, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RangeAPI", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try """
        import range.api.*
        fun main() {
            println(name(1..2))
            val actual = classifier(erased())
            println(actual.simpleName)
            println(actual.qualifiedName)
            println(actual == IntRange::class)
            println(actual === IntRange::class)
            println(actual === literal())
            println(actual.isInstance(1..2))
            println(actual.isInstance(1L..2L))
            println((1..2)::class === literal())
        }
        """.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RangeConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(),
            optLevel: level, stdlibLibraryPath: stdlib
        )))
        let expected = "IntRange\nIntRange\nkotlin.ranges.IntRange\ntrue\ntrue\ntrue\ntrue\nfalse\ntrue\n"
        try run(output, expected: expected)
        try run(output, expected: expected)
    }
}
