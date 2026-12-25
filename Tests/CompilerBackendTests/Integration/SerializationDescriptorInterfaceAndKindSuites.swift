@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite(.serialized)
struct SerializationDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func interfaceDefaultsOverridesAndIterablesMatchTheJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("descriptor.kt").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("descriptor").path
        let options = CompilerOptions(
            moduleName: "Descriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func aSeparateLibraryPreservesInterfaceAndIteratorDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        func compile(_ source: String, module: String, emit: EmitMode, libraries: [String] = []) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt").path
            let output = directory.appendingPathComponent(module).path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(moduleName: module, inputs: [input], outputPath: output,
                                          emit: emit, searchPaths: libraries, target: defaultTargetTriple(),
                                          optLevel: level, stdlibLibraryPath: stdlib)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }
        let source = try fixture("kt")
        let mainRange = try #require(source.range(of: "fun main() {"))
        let declarations = String(source[..<mainRange.lowerBound])
            .replacingOccurrences(of: "\n\nimport kotlinx.serialization.descriptors.*", with: "\n\npackage downstream\n\nimport kotlinx.serialization.descriptors.*")
        let library = try compile(declarations + "\nfun provideDescriptor(): Descriptor = EnvelopeDescriptor()\n",
                                  module: "DescriptorLibrary", emit: .library)
        let classRange = try #require(source.range(of: "annotation class DescriptorTag"))
        let header = String(source[..<classRange.lowerBound]).replacingOccurrences(
            of: "@file:OptIn(kotlinx.serialization.SealedSerializationApi::class)", with: ""
        )
        let main = String(source[mainRange.lowerBound...])
            .replacingOccurrences(of: "EnvelopeDescriptor()", with: "downstream.provideDescriptor()")
            .replacingOccurrences(of: "as DescriptorTag", with: "as downstream.DescriptorTag")
        let output = try compile(header + main, module: "DescriptorConsumer", emit: .executable, libraries: [library])
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test(arguments: [false, true])
    func subclassOptInIsPreservedThroughSourceAndPrebuilt(optedIn: Bool) throws {
        let input = "/tmp/descriptor-markers-\(UUID().uuidString).kt"
        let source = try fixture("kt").replacingOccurrences(
            of: "@file:OptIn(kotlinx.serialization.SealedSerializationApi::class)",
            with: optedIn ? "@file:OptIn(kotlinx.serialization.SealedSerializationApi::class)" : ""
        )
        let options = CompilerOptions(moduleName: "DescriptorSema", inputs: [input], outputPath: "/tmp/descriptor-sema",
                                      emit: .executable, target: defaultTargetTriple(),
                                      stdlibLibraryPath: try testStdlibArtifactPath(),
                                      allowDefaultStdlibLibrary: true)
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: [input: Data(source.utf8)]).context
        let diagnostics = context.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" }
        #expect(diagnostics.count == (optedIn ? 0 : 2), "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .error && $0.message.contains("SealedSerializationApi") })
        #expect(context.diagnostics.hasError == !optedIn, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func capturedInterfacePropertiesUseTheSelectedReceiver() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let output = directory.appendingPathComponent("captured-property").path
        let input = repository.appendingPathComponent("Tests/SharedFixtures/Kotlin/captured_interface_property_receiver.kt").path
        let options = CompilerOptions(
            moduleName: "CapturedProperty", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath()
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "2:2:2:7:100\n4\n5\n9:9:9:7:100\n11\n12\n")
    }
}

@Suite(.serialized)
struct SerializationKindsTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_kinds.\(suffix)"), encoding: .utf8)
    }

    @Test
    func allKindsMatchTheJVMReference() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("kinds.kt").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("kinds").path
        let options = CompilerOptions(
            moduleName: "Kinds", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func aSeparateLibraryPreservesKindIdentityDispatchAndType() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let stdlib = try testStdlibArtifactPath()
        let level = try #require(OptimizationLevel(rawValue: 0))
        func compile(_ source: String, module: String, emit: EmitMode, libraries: [String] = []) throws -> String {
            let input = directory.appendingPathComponent(module + ".kt").path
            let output = directory.appendingPathComponent(module).path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            let options = CompilerOptions(moduleName: module, inputs: [input], outputPath: output,
                                          emit: emit, searchPaths: libraries, target: defaultTargetTriple(),
                                          optLevel: level, stdlibLibraryPath: stdlib)
            try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options), context: module)
            return emit == .library ? output + ".kklib" : output
        }
        let library = try compile("""
        package downstream
        import kotlinx.serialization.descriptors.*
        fun provideKind(): SerialKind = PrimitiveKind.INT
        fun describeKind(kind: SerialKind): String = kind.toString()
        fun hashKind(kind: SerialKind): Int = kind.hashCode()
        fun isPrimitive(kind: SerialKind): Boolean = kind is PrimitiveKind
        """, module: "KindsLibrary", emit: .library)
        let consumer = try fixture("kt").replacingOccurrences(of: "fun main() {", with: """
        fun main() {
            val imported = downstream.provideKind()
            check(imported === Primitive.INT)
            check(downstream.describeKind(imported) == "INT")
            check(downstream.hashKind(imported) == "INT".hashCode())
            check(downstream.isPrimitive(imported))
            check(!downstream.isPrimitive(StructureKind.CLASS))
        """)
        let output = try compile(consumer, module: "KindsConsumer", emit: .executable, libraries: [library])
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0)
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test(arguments: ["external", "kotlinx.serialization.descriptors"], [false, true])
    func prebuiltSealedKindRejectsAnExternalSubclass(packageName: String, nested: Bool) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let input = directory.appendingPathComponent("bad.kt").path
        let options = CompilerOptions(moduleName: "BadKinds", inputs: [input], outputPath: directory.path,
                                      emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath())
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: [input: Data("""
        package \(packageName)
        import kotlinx.serialization.descriptors.SerialKind
        \(nested ? "class Holder { class Bad: SerialKind() }" : "class Bad: SerialKind()")
        """.utf8)]).context
        #expect(context.diagnostics.diagnostics.contains { $0.message.contains("sealed subclasses must be in the same module") })
    }

    @Test
    func prebuiltApiMarkersPreserveTargetsSeverityAndConcatenatedMessage() throws {
        let input = "/tmp/serialization-markers-\(UUID().uuidString).kt"
        let options = CompilerOptions(moduleName: "Markers", inputs: [input], outputPath: "/tmp/markers",
                                      emit: .executable, target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath())
        let context = CompilerDriver().runFrontend(options: options, inMemorySources: [input: Data("""
        import kotlinx.serialization.*
        @ExperimentalSerializationApi fun experimentalApi() {}
        @InternalSerializationApi fun internalApi() {}
        fun caller() { experimentalApi(); internalApi() }
        @SubclassOptInRequired(SealedSerializationApi::class) open class Contract
        class Child: Contract()
        @SealedSerializationApi class InvalidTarget
        """.utf8)]).context
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning && $0.message.contains("ExperimentalSerializationApi") })
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error && $0.message.contains("InternalSerializationApi") })
        let message = "This class or interface should not be inherited/implemented outside of kotlinx.serialization library. " +
            "Note it is still permitted to use it directly. Read its documentation about inheritance for details."
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-SUBCLASS-OPT-IN" && $0.severity == .error && $0.message.hasSuffix(message) })
        #expect(diagnostics.contains { $0.message.contains("not applicable") })
    }
}
