import Foundation
@testable import CompilerBackend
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

@Suite(.serialized)
struct TypedAnnotationReflectionTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func sourceFixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Scripts/diff_cases/typed_annotation_reflection.kt"), encoding: .utf8)
    }

    private func expectedFixture() throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/TypedAnnotationReflection/typed_annotation_reflection.expected"), encoding: .utf8)
    }

    @Test
    func libraryFactoryPreservesProducerConstruction() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let source = try sourceFixture()
        let boundary = try #require(source.range(of: "fun main() {"))
        let libraryInput = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("AnnotationFactoryAPI").path
        try String(source[..<boundary.lowerBound]).write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "AnnotationFactoryAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let records = MetadataDecoder().decode(try Data(contentsOf: URL(fileURLWithPath: library + ".kklib/metadata.bin")))
        for owner in ["typedannotations.Named", "typedannotations.Carrier.Tag"] {
            for name in ["equals", "hashCode", "toString"] {
                #expect(records.contains { $0.fqName == owner + "." + name && $0.externalLinkName != nil })
                #expect(records.first { $0.fqName == owner }?.vtableSlots?.contains(name) == true)
            }
        }
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import typedannotations.*\nimport kotlin.reflect.KClass\nimport kotlin.reflect.KAnnotatedElement\nimport kotlin.reflect.typeOf\nimport kotlin.reflect.full.findAnnotation\n" + String(source[boundary.lowerBound...]))
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "AnnotationFactoryConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try expectedFixture()))
    }

    @Test
    func privateAnnotationFactoriesKeepProducerAliasesAndMetaCycles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        let declarationInput = directory.appendingPathComponent("declarations.kt").path
        let libraryInput = directory.appendingPathComponent("producer.kt").path
        let library = directory.appendingPathComponent("PrivateAnnotationFactories").path
        try """
        package definitions
        annotation class Named(val value: String)
        """.write(toFile: declarationInput, atomically: true, encoding: .utf8)
        try """
        package producer
        import definitions.Named as ProducerName
        import kotlin.reflect.full.findAnnotation
        private annotation class PrivateTag(val value: String = "private default")
        @B annotation class A
        @A annotation class B
        @ProducerName("escaped\\n" + "text") @PrivateTag class Secret
        fun privateValue(): String = Secret::class.annotations.filterIsInstance<PrivateTag>().single().value
        fun cyclic(): Boolean = A::class.findAnnotation<B>() != null && B::class.findAnnotation<A>() != null
        """.write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PrivateAnnotationFactories", inputs: [declarationInput, libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try """
        import producer.*
        import definitions.Named
        import kotlin.reflect.full.findAnnotation
        fun main() {
            repeat(2) {
                check(Secret::class.annotations.size == 2)
                check(Secret::class.findAnnotation<Named>()!!.value == "escaped\\ntext")
                check(privateValue() == "private default")
                Secret()
                check(cyclic())
            }
            println("private:alias:escaped:repeated:meta-cycles")
        }
        """.write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PrivateFactoryConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "private:alias:escaped:repeated:meta-cycles\n")
    }
}
