import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct ClassAnnotationRetentionTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func sourceFixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Scripts/diff_cases/class_annotation_retention.kt"), encoding: .utf8)
    }

    private func expectedFixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/ClassAnnotationRetention/class_annotation_retention.expected"), encoding: .utf8)
    }

    @Test
    func libraryMetadataPreservesRetentionWithoutProducerImports() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let source = try sourceFixture()
        let boundary = try #require(source.range(of: "fun main() {"))
        let libraryInput = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("RetentionAPI").path
        try String(source[..<boundary.lowerBound]).write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RetentionAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import retentioncases.*\nimport kotlin.reflect.KClass\nimport kotlin.reflect.typeOf\nimport kotlin.reflect.full.findAnnotation\n" + String(source[boundary.lowerBound...]))
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RetentionConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try expectedFixture()))
    }
}
