@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct OptInGetterAnnotationTests {
    @Test(arguments: ["WARNING", "ERROR"], [false, true])
    func rejectsOptInMarkerOnGetter(level: String, blockBody: Bool) throws {
        let body = blockBody ? "{ return length }" : "= length"
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.\(level))
        @Target(AnnotationTarget.PROPERTY_GETTER)
        annotation class ExperimentalGetter
        val String.experimentalLength: Int
            @ExperimentalGetter
            get() \(body)
        fun main() { println("x".experimentalLength) }
        """
        let ctx = runSemaCollectingDiagnostics(source)
        let errors = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN-GETTER", in: ctx)
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.allSatisfy(isError))
        #expect(errors.first?.message == "Opt-in requirement marker annotation cannot be used on getter.")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" })
    }

    @Test(arguments: [
        "@get:ExperimentalGetter val length: Int = 1",
        "class Host(@get:ExperimentalGetter val length: Int)",
        "val length: Int\n    @ExperimentalGetter\n    get() = 1",
        "val length: Int @ExperimentalGetter get() = 1",
        "val length: Int @ExperimentalGetter get() { return 1 }",
    ])
    func rejectsOptInGetterMarkerWithoutExplicitTarget(property: String) throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class ExperimentalGetter
        \(property)
        """)
        let errors = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN-GETTER", in: ctx)
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.allSatisfy(isError))
    }

    @Test
    func acceptsOrdinaryGetterAnnotationAndKeepsFollowingDeclaration() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @Target(AnnotationTarget.PROPERTY_GETTER)
        annotation class GetterAnnotation
        val length: Int
            @GetterAnnotation
            get() = 1
        @GetterAnnotation
        fun invalidTarget() = 1
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN-GETTER", in: ctx).isEmpty)
        let targetErrors = diagnostics(withCode: "KSWIFTK-SEMA-ANNOTATION-TARGET", in: ctx)
        #expect(targetErrors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(targetErrors.first?.message.contains("function") == true)
        let ast = try #require(ctx.ast)
        let property = try #require(ast.files.first?.topLevelDecls.compactMap { id -> PropertyDecl? in
            guard case let .propertyDecl(property) = ast.arena.decl(id) else { return nil }
            return property
        }.first)
        #expect(property.annotations.isEmpty)
        #expect(property.getter?.annotations.map(\.name) == ["GetterAnnotation"])
    }

    @Test
    func getterOptInDoesNotLeakToSiblingProperty() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ExperimentalApi
        @ExperimentalApi
        fun unstable() = 1
        val accepted: Int
            @OptIn(ExperimentalApi::class)
            get() = unstable()
        val rejected: Int
            get() = unstable()
        """)
        let errors = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.allSatisfy(isError))
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN-GETTER", in: ctx).isEmpty)
    }

    @Test
    func acceptsPropertyMarkerAndGetterOptIn() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        @Target(AnnotationTarget.PROPERTY)
        annotation class ExperimentalProperty
        @ExperimentalProperty
        val length: Int
            @OptIn(ExperimentalProperty::class)
            get() = experimentalValue
        @ExperimentalProperty
        val experimentalValue: Int = 1
        fun use() = length
        """)
        #expect(!ctx.diagnostics.diagnostics.contains(where: isError), "\(ctx.diagnostics.diagnostics)")
        let warnings = diagnostics(withCode: "KSWIFTK-SEMA-OPT-IN", in: ctx)
        #expect(warnings.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(warnings.allSatisfy(isWarning))
    }

    private func runSemaCollectingDiagnostics(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
            // Each test asserts the expected diagnostics.
        }
        return ctx
    }

    private func diagnostics(withCode code: String, in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnostics.diagnostics.filter { $0.code == code }
    }

    private func isError(_ diagnostic: Diagnostic) -> Bool {
        diagnostic.severity == .error
    }

    private func isWarning(_ diagnostic: Diagnostic) -> Bool {
        diagnostic.severity == .warning
    }

}

@Suite
struct OptInDiagnosticPrecedenceTests {

    @Test
    func repeatedAnnotationMarkersKeepFirstOrderAfterPartialConsent() {
        let (sema, symbols, _, interner) = makeSemaModule()
        let packageName = interner.intern("example")
        let file = ASTFile(fileID: FileID(rawValue: 0), packageFQName: [packageName],
                           imports: [], topLevelDecls: [], scriptBody: [])
        let range = makeRange(file: file.fileID, start: 1, end: 2)

        func annotation(_ name: String, metadata: [MetadataAnnotationRecord]) {
            let interned = interner.intern(name)
            let symbol = symbols.define(kind: .annotationClass, name: interned,
                                        fqName: [packageName, interned], declSite: nil, visibility: .public)
            symbols.setAnnotations(metadata, for: symbol)
        }
        for marker in ["First", "Second", "Third"] {
            annotation(marker, metadata: [
                MetadataAnnotationRecord(annotationFQName: "kotlin.RequiresOptIn"),
            ])
        }
        annotation("Gated", metadata: ["Second", "First", "Second", "Third", "First", "Third"].map {
            MetadataAnnotationRecord(annotationFQName: $0)
        })

        func diagnostics(optedIn: [String]) -> [Diagnostic] {
            let engine = DiagnosticEngine()
            DataFlowSemaPhase().validateExperimentalAnnotationOptIn(
                for: AnnotationNode(name: "Gated"), in: file, scopeSymbol: nil, range: range,
                symbols: symbols, bindings: sema.bindings, diagnostics: engine, interner: interner,
                globalOptInMarkerNames: optedIn
            )
            return engine.diagnostics
        }

        let remaining = diagnostics(optedIn: ["Second", "Second"])
        #expect(remaining.count == 2)
        #expect(remaining.first?.message.contains("example.First") == true)
        #expect(remaining.last?.message.contains("example.Third") == true)
        #expect(remaining.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.primaryRange == range })
        #expect(diagnostics(optedIn: ["First", "Second", "Third"]).isEmpty)
    }
    @Test
    func duplicateMarkerPathsReportOnlyFirstDiagnostic() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ExperimentalApi

        @ExperimentalApi
        class Api {
            @ExperimentalApi
            fun unstable(): Int = 1
        }

        fun caller() {
            val api = Api()
            api.unstable()
        }
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let memberOffset = source.utf8.distance(
            from: source.startIndex,
            to: try #require(source.range(of: "api.unstable()")).lowerBound
        )
        let memberDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && ($0.primaryRange?.start.offset ?? -1) >= memberOffset
        }
        #expect(memberDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(memberDiagnostics.first?.severity == .error)
    }

    @Test
    func warningAndErrorRequirementsKeepInputOrderAndConsentFiltersMarker() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING, message = "warning path")
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "error path")
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        fun restricted(): Int = 1

        fun unconsented() { restricted() }

        @OptIn(WarningMarker::class)
        fun warningConsented() { restricted() }

        @WarningMarker
        @OptIn(ErrorMarker::class)
        fun directlyConsented() { restricted() }

        @OptIn(WarningMarker::class, WarningMarker::class, ErrorMarker::class)
        fun repeatedConsented() { restricted() }
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        #expect(diagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error], "\(diagnostics)")
        #expect(diagnostics[0].message.contains("WarningMarker"))
        #expect(diagnostics[0].message.contains("warning path"))
        #expect(diagnostics[1].message.contains("ErrorMarker"))
        #expect(diagnostics[1].message.contains("error path"))
        #expect(!diagnostics[2].message.contains("WarningMarker"))
    }

    @Test
    func getterLimitedOptInSuppressesOnlyCoveredDiagnostic() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ExperimentalApi

        @ExperimentalApi
        fun unstable(): Int = 1

        val accepted: Int
            @OptIn(ExperimentalApi::class)
            get() = unstable()
        val rejected: Int
            get() = unstable()
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.severity == .error)
    }

    @Test
    func annotationOptInKeepsRequiredMarkerOrderAndEnclosingScopeConsent() {
        let (_, symbols, _, interner) = makeSemaModule()
        let bindings = BindingTable()
        let packageName = interner.intern("example")
        let file = ASTFile(fileID: FileID(rawValue: 0), packageFQName: [packageName],
                           imports: [], topLevelDecls: [], scriptBody: [])
        let range = makeRange(file: file.fileID, start: 1, end: 2)

        func annotation(_ name: String, _ metadata: [MetadataAnnotationRecord]) -> SymbolID {
            let interned = interner.intern(name)
            let symbol = symbols.define(kind: .annotationClass, name: interned,
                                        fqName: [packageName, interned], declSite: nil, visibility: .public)
            symbols.setAnnotations(metadata, for: symbol)
            return symbol
        }

        _ = annotation("WarningMarker", [
            MetadataAnnotationRecord(annotationFQName: "kotlin.RequiresOptIn", arguments: ["WARNING"]),
        ])
        _ = annotation("ErrorMarker", [
            MetadataAnnotationRecord(annotationFQName: "kotlin.RequiresOptIn"),
        ])
        _ = annotation("Plain", [])
        _ = annotation("Gated", [
            MetadataAnnotationRecord(annotationFQName: "WarningMarker"),
            MetadataAnnotationRecord(annotationFQName: "Missing"),
            MetadataAnnotationRecord(annotationFQName: "Plain"),
            MetadataAnnotationRecord(annotationFQName: "ErrorMarker"),
            MetadataAnnotationRecord(annotationFQName: "WarningMarker"),
        ])
        _ = annotation("Wrapper", [MetadataAnnotationRecord(annotationFQName: "ErrorMarker")])
        let outerName = interner.intern("Outer")
        let outer = symbols.define(kind: .class, name: outerName, fqName: [packageName, outerName],
                                   declSite: nil, visibility: .public)
        symbols.setAnnotations([
            MetadataAnnotationRecord(annotationFQName: "WarningMarker"),
            MetadataAnnotationRecord(annotationFQName: "Wrapper"),
        ], for: outer)
        let innerName = interner.intern("inner")
        let inner = symbols.define(kind: .function, name: innerName, fqName: [packageName, outerName, innerName],
                                   declSite: nil, visibility: .public)
        symbols.setParentSymbol(outer, for: inner)

        let phase = DataFlowSemaPhase()
        func diagnostics(_ name: String, scope: SymbolID?) -> [Diagnostic] {
            let engine = DiagnosticEngine()
            phase.validateExperimentalAnnotationOptIn(
                for: AnnotationNode(name: name), in: file, scopeSymbol: scope, range: range,
                symbols: symbols, bindings: bindings, diagnostics: engine, interner: interner,
                globalOptInMarkerNames: []
            )
            return engine.diagnostics
        }

        // An annotation's own scope is not inherited consent; its parent is.
        let rejected = diagnostics("Gated", scope: outer)
        #expect(rejected.map(\.severity) == [.warning, .error])
        #expect(rejected.first?.message.contains("example.WarningMarker") == true)
        #expect(rejected.last?.message.contains("example.ErrorMarker") == true)
        #expect(rejected.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.primaryRange == range })
        #expect(diagnostics("Gated", scope: inner).isEmpty)
        #expect(diagnostics("WarningMarker", scope: nil).isEmpty)
        #expect(diagnostics("Plain", scope: nil).isEmpty)
    }

    private func makeNoStdlibContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

@Suite(.serialized)
struct ExperimentalPropertyTypeUsageTests {
    @Test
    func originalReproducerRequiresOptIn() throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Tests/CompilerCoreSemaTests/Fixtures/OptIn/experimental_property_type_optin_invalid.kt")
        let source = try String(contentsOf: fixture, encoding: .utf8)
        let context = try check(source, usingKklib: true)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 1, "\(diagnostics)")
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
        let start = try #require(source.range(of: "holder.value")).lowerBound
        #expect(try diagnosticOffsets(diagnostics) == [source[..<start].utf8.count])
    }

    @Test(arguments: ["WARNING", "ERROR"])
    func propertyReadsRequireTypeMarkers(level: String) throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.\(level))
        annotation class Gate
        @Gate class Experimental
        @OptIn(Gate::class)
        open class Holder(val value: Experimental) {
            fun implicit() { value }
        }
        @OptIn(Gate::class) class Derived(value: Experimental) : Holder(value)
        fun inferred(holder: Holder) = holder.value
        fun explicit(holder: Holder): Experimental = holder.value
        fun unit(holder: Holder) { holder.value }
        fun safe(holder: Holder?) = holder?.value
        fun inherited(holder: Derived) { holder.value }
        @OptIn(Gate::class) fun accepted(holder: Holder) = holder.value
        @Gate fun propagated(holder: Holder) = holder.value
        """
        let context = try check(source, usingKklib: true)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 6, "\(diagnostics)")
        #expect(diagnostics.allSatisfy {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.message.contains("'Gate'")
                && $0.severity == (level == "ERROR" ? .error : .warning)
        })
        let sites = try diagnosticOffsets(diagnostics)
        let expected = try [
            ("fun explicit", "fun explicit"), ("fun inferred", "holder.value"),
            ("fun explicit", "holder.value"), ("fun unit", "holder.value"),
            ("fun safe", "holder?.value"), ("fun inherited", "holder.value"),
        ].map { declaration, token in
            let start = try #require(source.range(of: declaration)).lowerBound
            let line = source[start...].prefix { $0 != "\n" }
            let tokenStart = try #require(line.range(of: token)).lowerBound
            return source[..<tokenStart].utf8.count
        }
        #expect(sites.sorted() == expected.sorted(), "\(diagnostics)")
    }

    @Test
    func directAndNestedTypeMarkersAreDeduplicatedPerUsage() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Gate
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING) annotation class OtherGate
        @Gate @OtherGate class Experimental
        class Box<T>
        @OptIn(Gate::class, OtherGate::class)
        class Holder(@property:Gate val value: Box<Experimental>, var mutable: Experimental?)
        fun read(holder: Holder) { holder.value; holder.value; holder.mutable = null }
        @OptIn(Gate::class) fun partial(holder: Holder) { holder.value }
        @OptIn(Gate::class, OtherGate::class) fun accepted(holder: Holder) { holder.value }
        """
        let context = try check(source, usingKklib: true)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 7, "\(diagnostics)")
        #expect(diagnostics.filter { $0.severity == .error }.count == 3)
        #expect(diagnostics.filter { $0.severity == .warning }.count == 4)
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" })
    }

    @Test
    func inferredProducerRequirementIsVisibleToForwardCallers() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Gate
        @Gate class Experimental
        @OptIn(Gate::class) class Holder(val value: Experimental)
        fun caller(holder: Holder) { producer(holder) }
        @OptIn(Gate::class) fun producer(holder: Holder) = holder.value
        @OptIn(Gate::class) val top = producerValue()
        @OptIn(Gate::class) fun producerValue() = Experimental()
        fun read() { top }
        @OptIn(Gate::class) fun accepted(holder: Holder) { producer(holder); top }
        """
        let context = try check(source, usingKklib: true)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.count == 2, "\(diagnostics)")
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
    }

    @Test
    func producerMetadataRetainsRequirementsWithoutConsent() throws {
        let producer = try check("""
        package library
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Gate
        @Gate class Experimental
        @OptIn(Gate::class) class Holder(val value: Experimental)
        @OptIn(Gate::class) fun producer(holder: Holder) = holder.value
        """, usingKklib: false)
        #expect(producer.diagnostics.diagnostics.isEmpty, "\(producer.diagnostics.diagnostics)")
        let sema = try #require(producer.sema)
        let encoder = MetadataEncoder()
        let records = encoder.buildRecords(
            symbols: sema.symbols, types: sema.types, moduleName: "Producer",
            interner: producer.interner, functionLinkNames: [:]
        ).filter { $0.fqName == "library" || $0.fqName.hasPrefix("library.") }
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = defaultTargetTriple()
        let manifest = """
        {"formatVersion":2, "sourceVarargStorageABI": "array-v1","moduleName":"Producer","kotlinLanguageVersion":"2.3.10",
         "target":"\(target.arch)-\(target.vendor)-\(target.os)","metadata":"metadata.bin"}
        """
        try manifest
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try encoder.serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let source = """
        import library.*
        fun read(holder: Holder) { holder.value; producer(holder) }
        @OptIn(Gate::class) fun accepted(holder: Holder) { holder.value; producer(holder) }
        """
        let path = directory.appendingPathComponent("consumer.kt").path
        let consumer = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
        _ = consumer.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(consumer)
        let diagnostics = consumer.diagnostics.diagnostics
        #expect(diagnostics.count == 2, "\(diagnostics)")
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
    }

    @Test
    func compoundAssignAndDiscardedPostfixRequireTypeMarkers() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR) annotation class Gate
        @Gate class Experimental {
            operator fun plus(other: Experimental) = this
            operator fun dec() = this
        }
        @OptIn(Gate::class) class Holder(var value: Experimental, var count: Int) {
            fun implicit() { value-- }
            @OptIn(Gate::class) fun accepted() { value-- }
        }
        fun compound(holder: Holder) { holder.value += holder.value }
        fun postfix(holder: Holder) { holder.value-- }
        fun plain(holder: Holder) { holder.count += 1; holder.count-- }
        @OptIn(Gate::class) fun accepted(holder: Holder) { holder.value += holder.value; holder.value-- }
        """
        let context = try check(source, usingKklib: true)
        let diagnostics = context.diagnostics.diagnostics
        #expect(diagnostics.allSatisfy { $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .error })
        let lines = try diagnostics.map { diagnostic -> Int in
            let offset = try #require(diagnostic.primaryRange).start.offset
            return source.utf8.prefix(offset).filter { $0 == UInt8(ascii: "\n") }.count + 1
        }
        // opted-in class body (7) is accepted; compound (10: write + read), postfix (11)
        #expect(lines.sorted() == [10, 10, 11], "\(diagnostics)")
    }

    private func diagnosticOffsets(_ diagnostics: [Diagnostic]) throws -> [Int] {
        try diagnostics.map { try #require($0.primaryRange).start.offset }
    }

    private func check(_ source: String, usingKklib: Bool) throws -> CompilationContext {
        if usingKklib {
            TestStdlibCache.shared.prepare()
            let artifact = try #require(CompilerOptions.defaultStdlibLibraryPath)
            try #require(FileManager.default.fileExists(atPath: artifact + "/manifest.json"))
        }
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let context = makeCompilationContext(
            inputs: [path], includeStdlib: usingKklib, allowDefaultStdlibLibrary: usingKklib
        )
        _ = context.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(context)
        return context
    }
}

/// Regression coverage for KUU-3965: kotlinc rejects '@SubclassOptInRequired'
/// on 'annotation class' declarations, and every 'markerClass' vararg entry is
/// validated — entries 2..n were previously skipped.
@Suite
struct SubclassOptInRequiredApplicabilityTests {
    @Test
    func rejectsSubclassOptInRequiredOnAnnotationClass() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn
        annotation class M

        @SubclassOptInRequired(M::class)
        annotation class WrongTarget
        """)
        let errors = diagnostics(withCode: "KSWIFTK-SEMA-ANNOTATION-TARGET", in: ctx)
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(errors.allSatisfy(isError))
        #expect(errors.first?.message == "'@SubclassOptInRequired' is not applicable to 'annotation class'.")
    }

    @Test
    func acceptsSubclassOptInRequiredOnRegularClass() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn
        annotation class M

        @SubclassOptInRequired(M::class)
        open class Base
        """)
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-ANNOTATION-TARGET", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics(withCode: "KSWIFTK-SEMA-SUBCLASS-OPT-IN", in: ctx).isEmpty,
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func requiresOptInForEveryMarkerClassEntry() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn
        annotation class M

        @RequiresOptIn
        annotation class N

        @SubclassOptInRequired(M::class, N::class)
        open class Base

        class Child : Base()
        """)
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-SUBCLASS-OPT-IN", in: ctx)
        #expect(diagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy(isError))
        #expect(diagnostics.contains { $0.message.contains("requires opt-in to 'M'") },
                "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.contains { $0.message.contains("requires opt-in to 'N'") },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func satisfiedFirstEntryStillRequiresSecondMarker() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn
        annotation class M

        @RequiresOptIn
        annotation class N

        @SubclassOptInRequired(M::class, N::class)
        open class Base

        @OptIn(M::class)
        class Child : Base()
        """)
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-SUBCLASS-OPT-IN", in: ctx)
        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy(isError))
        #expect(diagnostics.first?.message.contains("requires opt-in to 'N'") == true,
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func checksMarkerValidityOfEveryEntry() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn
        annotation class M

        annotation class NotMarker

        @SubclassOptInRequired(M::class, NotMarker::class)
        open class Base

        @OptIn(M::class)
        class Child : Base()
        """)
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-SUBCLASS-OPT-IN", in: ctx)
        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.allSatisfy(isError))
        #expect(diagnostics.first?.message.contains("markerClass") == true,
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func keepsPerMarkerSeverity() throws {
        let ctx = runSemaCollectingDiagnostics("""
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class M

        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class N

        @SubclassOptInRequired(M::class, N::class)
        open class Base

        class Child : Base()
        """)
        let diagnostics = diagnostics(withCode: "KSWIFTK-SEMA-SUBCLASS-OPT-IN", in: ctx)
        #expect(diagnostics.count == 2, "\(ctx.diagnostics.diagnostics)")
        let mDiagnostic = diagnostics.first { $0.message.contains("requires opt-in to 'M'") }
        let nDiagnostic = diagnostics.first { $0.message.contains("requires opt-in to 'N'") }
        #expect(mDiagnostic?.severity == .warning, "\(ctx.diagnostics.diagnostics)")
        #expect(nDiagnostic?.severity == .error, "\(ctx.diagnostics.diagnostics)")
    }

    private func runSemaCollectingDiagnostics(_ source: String) -> CompilationContext {
        TestStdlibCache.shared.prepare()
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, allowDefaultStdlibLibrary: true)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
            // Each test asserts the expected diagnostics.
        }
        return ctx
    }

    private func diagnostics(withCode code: String, in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnostics.diagnostics.filter { $0.code == code }
    }

    private func isError(_ diagnostic: Diagnostic) -> Bool {
        diagnostic.severity == .error
    }
}
