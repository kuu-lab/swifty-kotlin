import Foundation
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct SerializationNullableDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_nullable_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func nullableContractsMatchPublishedJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("nullable.kt").path
        let output = directory.appendingPathComponent("nullable").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NullableDescriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func libraryPreservesNullableDescriptorDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let source = try fixture("kt")
        let main = try #require(source.range(of: "fun main() {"))
        let declarations = String(source[..<main.lowerBound]).replacingOccurrences(
            of: "\n\nimport kotlinx.serialization.descriptors.*", with: "\n\npackage downstream\n\nimport kotlinx.serialization.descriptors.*"
        )
        let libraryInput = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("NullableAPI").path
        try declarations.write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NullableAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nimport downstream.*\n" + source[main.lowerBound...])
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NullableConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func internalNameCachePreservesIdentityAndSnapshots() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        // Relocate the three internal implementation bodies into a test-only
        // package so their visibility stays internal without colliding with
        // the production declarations already present in the stdlib artifact.
        let paths = [
            "Sources/CompilerCore/Stdlib/kotlinx/serialization/internal/SerialDescriptorForNullable.kt",
            "Sources/CompilerCore/Stdlib/kotlinx/serialization/internal/CachedNames.kt",
            "Sources/CompilerCore/Stdlib/kotlinx/serialization/internal/CachedSerialNames.kt",
            "Tests/CompilerBackendTests/Fixtures/Serialization/serialization_nullable_descriptor_cache.kt",
        ]
        let inputs = try paths.map { relative in
            let original = try String(contentsOf: repository.appendingPathComponent(relative), encoding: .utf8)
            let source = original.replacingOccurrences(
                of: "package kotlinx.serialization.internal", with: "package nullable.contract"
            )
            let input = directory.appendingPathComponent(URL(fileURLWithPath: relative).lastPathComponent).path
            try source.write(toFile: input, atomically: true, encoding: .utf8)
            return input
        }
        let output = directory.appendingPathComponent("cache-contract").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NullableCacheUnit", inputs: inputs, outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath()
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "fast-path:same-set:no-name-reads\nfallback:deduplicated:stable-snapshot\n")
    }

    @Test
    func implicitReceiverAndMultilineDelegationRegression() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/implicit_receiver_smartcast_delegation.kt").path
        let output = directory.appendingPathComponent("regression").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ImplicitReceiverRegression", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath()
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "namesoriginal\nnames\nplain\noriginal\n7\ninner\nnames\nplain\n")
    }

    @Test
    func libraryDelegationPreservesOverriddenDefaultGetters() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let library = directory.appendingPathComponent("DelegatedGetters").path
        let api = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_default_getter_api.kt").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedGetters", inputs: [api], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_default_getter_consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedGetterConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "true\ntrue\ntrue\nfalse\nfalse\nfalse\ntrue\n")
    }

    @Test
    func libraryDelegationPreservesFutureMethodsAndExceptions() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let contract = directory.appendingPathComponent("DelegatedContract").path
        let contractInput = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_library_methods_contract.kt").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedContract", inputs: [contractInput], outputPath: contract, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let library = directory.appendingPathComponent("DelegatedMethods").path
        let api = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_library_methods_api.kt").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedMethods", inputs: [api], outputPath: library, emit: .library,
            searchPaths: [contract + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_library_methods_consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedMethodConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [contract + ".kklib", library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "consumer\nconsumer\nconsumer\n42\n43\n44\nchanged\nchanged\nknown\nconsumer failure\n")
    }

    @Test
    func delegatedSourceMethodPreservesParameterNames() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/class_delegation_parameter_names.kt").path
        let output = directory.appendingPathComponent("named-delegation").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "NamedDelegation", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath()
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "3\n")
    }

    @Test
    func internalWrapperConstructorIsRejected() throws {
        let input = "/tmp/nullable-wrapper-visibility-\(UUID().uuidString).kt"
        let source = """
        @file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        import kotlinx.serialization.descriptors.*
        import kotlinx.serialization.internal.SerialDescriptorForNullable
        fun main() { SerialDescriptorForNullable(PrimitiveSerialDescriptor("custom", PrimitiveKind.STRING)) }
        """
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "NullableWrapperVisibility", inputs: [input], outputPath: "/tmp/nullable-wrapper-visibility", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains("SerialDescriptorForNullable")
        }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: ["marker", "helper", "parameter", "return", "generic", "alias"])
    func internalNullableAPIsAreRejected(_ mode: String) throws {
        let extraImport = mode == "helper" ? "import kotlinx.serialization.internal.cachedSerialNames\n" : ""
        let declarations = switch mode {
        case "marker": "fun main() { val names: kotlinx.serialization.internal.CachedNames? = null }"
        case "helper": "fun main() { PrimitiveSerialDescriptor(\"custom\", PrimitiveKind.STRING).cachedSerialNames() }"
        case "parameter": "fun inspect(value: kotlinx.serialization.internal.CachedNames?) {}"
        case "return": "fun inspect(): kotlinx.serialization.internal.CachedNames? = null"
        case "generic": "fun inspect(value: List<kotlinx.serialization.internal.CachedNames?>) {}"
        default: "typealias Names = kotlinx.serialization.internal.CachedNames"
        }
        let input = "/tmp/nullable-visibility-\(UUID().uuidString).kt"
        let source = "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\n" + extraImport + declarations
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "NullableVisibility", inputs: [input], outputPath: "/tmp/nullable-visibility", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        let hiddenName = mode == "helper" ? "cachedSerialNames" : "CachedNames"
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains(hiddenName)
        }, "\(context.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func nonNullOriginalRetainsExperimentalMarker(optedIn: Bool) throws {
        let input = "/tmp/nullable-marker-\(UUID().uuidString).kt"
        let annotation = optedIn ? "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\n" : ""
        let source = annotation + "import kotlinx.serialization.descriptors.*\nfun unwrap(value: SerialDescriptor): SerialDescriptor = value.nonNullOriginal\nfun wrap(value: SerialDescriptor): SerialDescriptor = value.nullable"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "NullableMarker", inputs: [input], outputPath: "/tmp/nullable-marker", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        let diagnostics = context.diagnostics.diagnostics.filter { $0.message.contains("ExperimentalSerializationApi") }
        #expect(diagnostics.count == (optedIn ? 0 : 1), "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .warning }, "\(diagnostics)")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }
}

@Suite(.serialized)
struct SerializationWrappedDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_wrapped_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func renamedContractsMatchPublishedJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("renamed.kt").path
        let output = directory.appendingPathComponent("renamed").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RenamedDescriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func libraryPreservesRenamedDescriptorDispatch() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let source = try fixture("kt")
        let main = try #require(source.range(of: "fun main() {"))
        let declarations = String(source[..<main.lowerBound]).replacingOccurrences(
            of: "\n\nimport kotlinx.serialization.descriptors.*", with: "\n\npackage downstream\n\nimport kotlinx.serialization.descriptors.*"
        )
        let libraryInput = directory.appendingPathComponent("api.kt").path
        let library = directory.appendingPathComponent("RenamedAPI").path
        try (declarations + "\nfun exportRenamedDescriptor(original: SerialDescriptor): SerialDescriptor = SerialDescriptor(\"Alias.Library\", original)\n")
            .write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RenamedAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let consumer = String(source[main.lowerBound...]).replacingOccurrences(of: "fun main() {", with: """
        fun main() {
            val exportedOriginal = WrappedInput("Library")
            val exported = exportRenamedDescriptor(exportedOriginal)
            check(exported.serialName == "Alias.Library")
            check(exported.getElementDescriptor(0) === exportedOriginal.child)
            check(exported.getElementName(0) == "shared")
            exportedOriginal.elementsCount = 3
            check(exported.elementsCount == 3 && exported.getElementName(2) == "third")
            check(exported.toString() == "Alias.Library(shared: custom.Child, shared: custom.Child, third: custom.Child)")
        """)
        try ("@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nimport downstream.*\n" + consumer)
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "RenamedConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func stableFactoryNeedsNoCallerOptIn() throws {
        let input = "/tmp/renamed-marker-\(UUID().uuidString).kt"
        let source = "import kotlinx.serialization.descriptors.*\nfun rename(original: SerialDescriptor): SerialDescriptor = SerialDescriptor(original = original, serialName = \"renamed\")"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "RenamedMarker", inputs: [input], outputPath: "/tmp/renamed-marker", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.message.contains("ExperimentalSerializationApi") }, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func hiddenClassMembersDoNotPolluteLibraryReceivers() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let library = directory.appendingPathComponent("HiddenAPI").path
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "HiddenAPI", inputs: [repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/hidden_class_metadata_api.kt").path],
            outputPath: library, emit: .library, target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let output = directory.appendingPathComponent("consumer").path
        let compilation = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "HiddenConsumer", inputs: [repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/hidden_class_metadata_consumer.kt").path],
            outputPath: output, emit: .executable, searchPaths: [library + ".kklib"], target: defaultTargetTriple(),
            optLevel: level, stdlibLibraryPath: stdlib
        ))
        try assertCompilationSucceeded(compilation)
        #expect(!compilation.diagnostics.contains { $0.code == "KSWIFTK-LIB-0004" }, "\(compilation.diagnostics)")
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "17\n23\n")
    }

    @Test
    func internalWrapperAndDisplayHelperAreRejected() throws {
        let input = "/tmp/renamed-visibility-\(UUID().uuidString).kt"
        let source = """
        @file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        import kotlinx.serialization.descriptors.*
        import kotlinx.serialization.descriptors.WrappedSerialDescriptor
        import kotlinx.serialization.internal.toStringImpl
        fun main() {
            val original = PrimitiveSerialDescriptor("custom", PrimitiveKind.STRING)
            WrappedSerialDescriptor("hidden", original)
            original.toStringImpl()
        }
        """
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "RenamedVisibility", inputs: [input], outputPath: "/tmp/renamed-visibility", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        for hiddenName in ["WrappedSerialDescriptor", "toStringImpl"] {
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains(hiddenName)
            }, "\(context.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: ["nullName", "nullOriginal"])
    func nonNullFactoryArgumentsAreRequired(_ mode: String) throws {
        let input = "/tmp/renamed-arguments-\(UUID().uuidString).kt"
        let arguments = mode == "nullName" ? "null, PrimitiveSerialDescriptor(\"custom\", PrimitiveKind.STRING)" : "\"renamed\", null"
        let source = "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nfun main() { SerialDescriptor(\(arguments)) }"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "RenamedArguments", inputs: [input], outputPath: "/tmp/renamed-arguments", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        let callRange = try #require(source.range(of: "SerialDescriptor(\(arguments))"))
        let callOffset = source.utf8.distance(from: source.utf8.startIndex, to: callRange.lowerBound)
        #expect(context.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0002" && $0.primaryRange?.start.offset == callOffset
        }, "\(context.diagnostics.diagnostics)")
    }
}
