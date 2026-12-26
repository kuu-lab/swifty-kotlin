import Foundation
@testable import CompilerBackend
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct SerializationClassDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_class_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func builderContractsMatchPublishedJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("builder.kt").path
        let output = directory.appendingPathComponent("builder").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ClassDescriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func libraryPreservesProducerCreatedDescriptorsAndErrors() throws {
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
        let library = directory.appendingPathComponent("ClassDescriptorAPI").path
        try (declarations + """
        \nfun exportRecord(original: SerialDescriptor): SerialDescriptor = buildClassSerialDescriptor("Library", original) {
            element("fromProducer", original, isOptional = true)
            annotations = listOf(BuilderTag("library"))
        }
        fun exportDuplicate(original: SerialDescriptor): SerialDescriptor = buildClassSerialDescriptor("Library") {
            element("x", original); element("x", original)
        }
        """).write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ClassDescriptorAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let consumer = String(source[main.lowerBound...]).replacingOccurrences(of: "fun main() {", with: """
        fun main() {
            val original = PrimitiveSerialDescriptor("LibraryChild", PrimitiveKind.STRING)
            val exported = exportRecord(original)
            check(exported.serialName == "Library" && exported.kind === StructureKind.CLASS)
            check(exported.elementsCount == 1 && exported.getElementName(0) == "fromProducer")
            check(exported.getElementIndex("fromProducer") == 0 && exported.getElementIndex("missing") == -3)
            check(exported.getElementDescriptor(0) === original && exported.isElementOptional(0))
            check(exported.annotations.single() == BuilderTag("library"))
            check(exported.toString() == "Library(fromProducer: LibraryChild)")
            val local = buildClassSerialDescriptor("Library", original) { element("localName", original) }
            check(exported == local && exported.hashCode() == local.hashCode())
            checkBounds(exported)
            invalidBuilder({ exportDuplicate(original) }, "Element with name 'x' is already registered in Library")
        """)
        try ("@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class, kotlinx.serialization.InternalSerializationApi::class, kotlinx.serialization.SealedSerializationApi::class)\n@file:Suppress(\"DEPRECATION_ERROR\")\nimport kotlinx.serialization.descriptors.*\nimport downstream.*\n" + consumer)
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "ClassDescriptorConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func sourceVisibilityAndMarkersArePreserved() throws {
        let source = """
        import kotlinx.serialization.descriptors.*
        fun stable(value: SerialDescriptor): SerialDescriptor = buildClassSerialDescriptor("Stable") { element("value", value) }
        fun inspect(builder: ClassSerialDescriptorBuilder) {
            buildSerialDescriptor("Custom", StructureKind.LIST)
            builder.annotations = emptyList()
            val annotations = builder.annotations
            builder.isNullable = true
            val nullable = builder.isNullable
        }
        fun implicit() = buildClassSerialDescriptor("Implicit") { isNullable = true }
        fun hidden(value: SerialDescriptorImpl) {}
        fun invalidConstructor() = ClassSerialDescriptorBuilder("Hidden")
        """
        let context = try frontend(source, fromSource: false)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error && $0.message.contains("InternalSerializationApi") }, "\(diagnostics)")
        #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning && $0.message.contains("ExperimentalSerializationApi") }, "\(diagnostics)")
        #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-DEPRECATED" && $0.severity == .error && $0.message.contains("isNullable") }.count == 3, "\(diagnostics)")
        for name in ["SerialDescriptorImpl", "ClassSerialDescriptorBuilder"] {
            #expect(diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" && $0.severity == .error && $0.message.contains(name) }, "\(diagnostics)")
        }
        let sema = try #require(context.sema)
        let builder = ["kotlinx", "serialization", "descriptors", "ClassSerialDescriptorBuilder"]
        let builderSymbol = try #require(sema.symbols.lookup(fqName: builder.map(context.interner.intern)))
        #expect(sema.symbols.symbol(builderSymbol)?.visibility == .public)
        let constructors = sema.symbols.lookupAll(fqName: (builder + ["<init>"]).map(context.interner.intern))
        #expect(!constructors.isEmpty)
        #expect(constructors.allSatisfy { sema.symbols.symbol($0)?.visibility == .internal })
        let stable = sema.symbols.lookupAll(fqName: ["kotlinx", "serialization", "descriptors", "buildClassSerialDescriptor"].map(context.interner.intern))
        #expect(!stable.isEmpty)
        #expect(stable.allSatisfy { !sema.symbols.annotations(for: $0).contains { $0.annotationFQName.hasSuffix("SerializationApi") } })
    }

    @Test
    func optedInAndSuppressedCompatibilityPropertyRemainsUsable() throws {
        let source = """
        @file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class, kotlinx.serialization.InternalSerializationApi::class)
        @file:Suppress("DEPRECATION_ERROR")
        import kotlinx.serialization.descriptors.*
        fun build(value: SerialDescriptor): SerialDescriptor = buildClassSerialDescriptor("Stable") {
            annotations = emptyList(); isNullable = true
            check(isNullable); element("value", value)
        }
        fun custom() = buildSerialDescriptor("Custom", StructureKind.OBJECT)
        """
        let context = try frontend(source, fromSource: false)
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
        #expect(!context.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-OPT-IN" || $0.code == "KSWIFTK-SEMA-DEPRECATED" }, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func factoriesAndElementRequireNonNullArguments() throws {
        let calls = ["buildClassSerialDescriptor(null)", "buildClassSerialDescriptor(\"Typed\", null)",
                     "buildSerialDescriptor(\"Custom\", null)", "builder.element(\"child\", null)",
                     "builder.element(\"child\", value, annotations = null)"]
        let source = "@file:OptIn(kotlinx.serialization.InternalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nfun invalid(builder: ClassSerialDescriptorBuilder, value: SerialDescriptor) { " + calls.joined(separator: "; ") + " }"
        let context = try frontend(source, fromSource: false)
        for call in calls {
            let range = try #require(source.range(of: call))
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            #expect(context.diagnostics.diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-SEMA-0002" && $0.primaryRange?.start.offset == offset }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func frontend(_ source: String, fromSource: Bool) throws -> CompilationContext {
        let input = "/tmp/class-descriptor-contract-\(UUID().uuidString).kt"
        return CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "ClassDescriptorContract", inputs: [input], outputPath: "/tmp/class-descriptor-contract", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: fromSource ? nil : try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: [input: Data(source.utf8)]).context
    }
}

@Suite(.serialized)
struct SerializationCollectionDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_collection_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func collectionContractsMatchPublishedJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("collections.kt").path
        let output = directory.appendingPathComponent("collections").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CollectionDescriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func libraryPreservesProducerCreatedCollections() throws {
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
        let library = directory.appendingPathComponent("CollectionAPI").path
        try (declarations + "\nfun exportCollections(original: SerialDescriptor): List<SerialDescriptor> = listOf(listSerialDescriptor(original), setSerialDescriptor(original), mapSerialDescriptor(original, original.nullable))\n")
            .write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CollectionAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        let consumer = String(source[main.lowerBound...]).replacingOccurrences(of: "fun main() {", with: """
        fun main() {
            val exportedOriginal = MutableChild(PrimitiveSerialDescriptor("Library", PrimitiveKind.STRING))
            val exported = exportCollections(exportedOriginal)
            check(exported.size == 3)
            check(exported[0].serialName == "kotlin.collections.ArrayList")
            check(exported[1].serialName == "kotlin.collections.HashSet")
            check(exported[2].serialName == "kotlin.collections.HashMap")
            check(exported[0].getElementDescriptor(7) === exportedOriginal)
            check(exported[1].getElementDescriptor(7) === exportedOriginal)
            check(exported[2].getElementDescriptor(4) === exportedOriginal)
            check(exported[2].getElementDescriptor(5).nonNullOriginal === exportedOriginal)
            val oldHash = exported[0].hashCode()
            exportedOriginal.hash = Int.MAX_VALUE
            check(exported[0].hashCode() != oldHash)
        """)
        try ("@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nimport downstream.*\n" + consumer)
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "CollectionConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test(arguments: [false, true])
    func factoriesRetainExperimentalMarker(optedIn: Bool) throws {
        let input = "/tmp/collection-marker-\(UUID().uuidString).kt"
        let annotation = optedIn ? "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\n" : ""
        let source = annotation + """
        import kotlinx.serialization.descriptors.*
        fun list(value: SerialDescriptor): SerialDescriptor = listSerialDescriptor(value)
        fun set(value: SerialDescriptor): SerialDescriptor = setSerialDescriptor(value)
        fun map(value: SerialDescriptor): SerialDescriptor = mapSerialDescriptor(value, value)
        """
        let context = try frontend(source, input: input, fromSource: false)
        let diagnostics = context.diagnostics.diagnostics.filter { $0.message.contains("ExperimentalSerializationApi") }
        #expect(diagnostics.count == (optedIn ? 0 : 3), "\(context.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy { $0.severity == .warning }, "\(diagnostics)")
        #expect(!context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func internalConstructorsAreRejected() throws {
        let input = "/tmp/collection-visibility-\(UUID().uuidString).kt"
        let source = """
        @file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)
        import kotlinx.serialization.descriptors.*
        import kotlinx.serialization.internal.ArrayListClassDesc
        import kotlinx.serialization.internal.HashSetClassDesc
        import kotlinx.serialization.internal.HashMapClassDesc
        fun main() {
            val original = PrimitiveSerialDescriptor("custom", PrimitiveKind.STRING)
            ArrayListClassDesc(original)
            HashSetClassDesc(original)
            HashMapClassDesc(original, original)
        }
        """
        let context = try frontend(source, input: input, fromSource: false)
        for name in ["ArrayListClassDesc", "HashSetClassDesc", "HashMapClassDesc"] {
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains(name)
            }, "\(context.diagnostics.diagnostics)")
        }
    }

    @Test
    func internalBaseTypesAreRejected() throws {
        let input = "/tmp/collection-types-\(UUID().uuidString).kt"
        let source = """
        import kotlinx.serialization.internal.ListLikeDescriptor
        import kotlinx.serialization.internal.MapLikeDescriptor
        fun inspectList(value: ListLikeDescriptor) {}
        fun inspectMap(value: MapLikeDescriptor) {}
        """
        let context = try frontend(source, input: input, fromSource: false)
        for name in ["ListLikeDescriptor", "MapLikeDescriptor"] {
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains(name)
            }, "\(context.diagnostics.diagnostics)")
        }
    }

    @Test
    func factoriesRequireNonNullDescriptors() throws {
        let input = "/tmp/collection-arguments-\(UUID().uuidString).kt"
        let calls = ["listSerialDescriptor(null)", "setSerialDescriptor(null)",
                     "mapSerialDescriptor(null, original)", "mapSerialDescriptor(original, null)"]
        let source = "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nfun main() { val original = PrimitiveSerialDescriptor(\"custom\", PrimitiveKind.STRING); " + calls.joined(separator: "; ") + " }"
        let context = try frontend(source, input: input, fromSource: false)
        for call in calls {
            let range = try #require(source.range(of: call))
            let offset = source.utf8.distance(from: source.utf8.startIndex, to: range.lowerBound)
            #expect(context.diagnostics.diagnostics.contains {
                $0.severity == .error && $0.code == "KSWIFTK-SEMA-0002" && $0.primaryRange?.start.offset == offset
            }, "\(context.diagnostics.diagnostics)")
        }
    }

    private func frontend(_ source: String, input: String, fromSource: Bool) throws -> CompilationContext {
        CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "CollectionContract", inputs: [input], outputPath: "/tmp/collection-contract", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: fromSource ? nil : try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: !fromSource
        ), inMemorySources: [input: Data(source.utf8)]).context
    }
}

@Suite(.serialized)
struct SerializationPrimitiveDescriptorTests {
    private var repository: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
    }

    private func fixture(_ suffix: String) throws -> String {
        try String(contentsOf: repository.appendingPathComponent("Tests/CompilerBackendTests/Fixtures/Serialization/serialization_primitive_descriptor.\(suffix)"), encoding: .utf8)
    }

    @Test
    func primitiveContractsMatchPublishedJVM() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("primitive.kt").path
        let output = directory.appendingPathComponent("primitive").path
        try fixture("kt").write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PrimitiveDescriptor", inputs: [input], outputPath: output, emit: .executable,
            target: defaultTargetTriple(), optLevel: .O0,
            stdlibLibraryPath: try testStdlibArtifactPath(), allowDefaultStdlibLibrary: true
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test
    func libraryPreservesFactoryAndDescriptorDispatch() throws {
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
        let library = directory.appendingPathComponent("PrimitiveAPI").path
        try declarations.write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PrimitiveAPI", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nimport downstream.*\n" + source[main.lowerBound...])
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "PrimitiveConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == (try fixture("expected")))
    }

    @Test(arguments: ["nullName", "nullKind", "structureKind", "internalDescriptor", "internalNameCheck"])
    func invalidArgumentsAndInternalAPIsAreRejected(_ mode: String) throws {
        let arguments = switch mode {
        case "nullName": "null, PrimitiveKind.STRING"
        case "nullKind": "\"custom\", null"
        default: "\"custom\", StructureKind.CLASS"
        }
        let call = switch mode {
        case "internalDescriptor": "kotlinx.serialization.internal.PrimitiveSerialDescriptor(\"custom\", PrimitiveKind.STRING)"
        case "internalNameCheck": "kotlinx.serialization.descriptors.checkNameIsNotAPrimitive(\"custom\")"
        default: "PrimitiveSerialDescriptor(\(arguments))"
        }
        let input = "/tmp/primitive-sema-\(UUID().uuidString).kt"
        let source = "@file:OptIn(kotlinx.serialization.ExperimentalSerializationApi::class)\nimport kotlinx.serialization.descriptors.*\nfun main() { \(call) }"
        let context = CompilerDriver().runFrontend(options: CompilerOptions(
            moduleName: "InvalidPrimitive", inputs: [input], outputPath: "/tmp/invalid-primitive", emit: .executable,
            target: defaultTargetTriple(), stdlibLibraryPath: try testStdlibArtifactPath(),
            allowDefaultStdlibLibrary: true
        ), inMemorySources: [input: Data(source.utf8)]).context
        #expect(context.diagnostics.hasError, "\(context.diagnostics.diagnostics)")
    }

    @Test
    func importedCatchPreservesThrowableMessageABI() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let source = try String(contentsOf: repository.appendingPathComponent(
            "Tests/CompilerBackendTests/Fixtures/Serialization/imported_throwable_message.kt"
        ), encoding: .utf8)
        let main = try #require(source.range(of: "fun main() {"))
        let level = try #require(OptimizationLevel(rawValue: 0))
        let stdlib = try testStdlibArtifactPath()
        let libraryInput = directory.appendingPathComponent("messages.kt").path
        let library = directory.appendingPathComponent("Messages").path
        try ("package messages\n" + source[..<main.lowerBound])
            .write(toFile: libraryInput, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "Messages", inputs: [libraryInput], outputPath: library, emit: .library,
            target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let input = directory.appendingPathComponent("consumer.kt").path
        let output = directory.appendingPathComponent("consumer").path
        try ("import messages.*\n" + source[main.lowerBound...])
            .write(toFile: input, atomically: true, encoding: .utf8)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "MessageConsumer", inputs: [input], outputPath: output, emit: .executable,
            searchPaths: [library + ".kklib"], target: defaultTargetTriple(), optLevel: level, stdlibLibraryPath: stdlib
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == "ordinary\noverride\nnull\nunrelated override\n")
    }
}
