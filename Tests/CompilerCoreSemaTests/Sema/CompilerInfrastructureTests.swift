@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

/// Self-tests for the compile-expectation DSL in
/// `Sources/CompilerTestSupport/CompileExpectations.swift`. These exercise
/// the helpers end-to-end through the real pipeline; the negative paths
/// (a mismatch failing the test) are covered by the helpers' use in the
/// migrated suites rather than here.
@Suite
struct CompileExpectationTests {
    @Test func stdlibIsOptInForSharedContexts() {
        let source = "fun answer(): Int = 42"
        let defaultOptions = makeContextFromSource(source).options
        #expect(!defaultOptions.includeStdlib)
        #expect(defaultOptions.stdlibLibraryPath == nil)

        let permittedOptions = makeContextFromSource(source, allowDefaultStdlibLibrary: true).options
        #expect(!permittedOptions.includeStdlib)
        #expect(permittedOptions.stdlibLibraryPath == nil)

        let sourceOptions = makeContextFromSource(source, includeStdlib: true).options
        #expect(sourceOptions.includeStdlib)
        #expect(sourceOptions.stdlibLibraryPath == nil)

        let automaticOptions = makeContextFromSource(
            source,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        ).options
        #expect(automaticOptions.includeStdlib || automaticOptions.stdlibLibraryPath != nil)
    }

    @Test func explicitArtifactPathLoadsWithoutBundledStdlibSources() throws {
        let artifact = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: artifact) }
        try FileManager.default.createDirectory(
            at: artifact.appendingPathComponent("inline-kir"), withIntermediateDirectories: true
        )
        // Sema needs a valid artifact manifest, but does not link object bytes.
        try Data().write(to: artifact.appendingPathComponent("stdlib.o"))
        let target = defaultTargetTriple()
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "FixtureStdlib",
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "compilerVersion": CompilerBuildInfo.version,
            "metadata": "metadata.bin",
            "bundledMemberIndex": "bundled-members.bin",
            "inlineKIRDir": "inline-kir",
            "objects": ["stdlib.o"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: artifact.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "_fixture_answer", fqName: "fixture.importedAnswer",
            arity: 0, typeSignature: "F0<I>"
        )
        try MetadataEncoder().serializeCompactIndexed([record]).write(to: artifact.appendingPathComponent("metadata.bin"))
        try BundledDeclarationIndex.precomputedMemberIndexData(records: [record], interner: StringInterner())
            .write(to: artifact.appendingPathComponent("bundled-members.bin"))

        let context = try semaContext(
            from: "import fixture.importedAnswer\nfun answer(): Int = importedAnswer()",
            stdlibLibraryPath: artifact.path,
            allowDefaultStdlibLibrary: true
        )
        #expect(context.options.stdlibLibraryPath == artifact.path)
        #expect(!context.options.includeStdlib)
        #expect(context.stdlibSemaSnapshot == nil)
        #expect(context.sourceManager.fileCount == 1)
        #expect(context.symbol("fixture.importedAnswer") != nil)
        #expect(context.errorDiagnostics.isEmpty)
    }

    @Test func snapshotReuseDoesNotOptInToStdlib() {
        let context = makeCompilationContext(
            inputs: ["/virtual/input.kt"],
            allowDefaultStdlibLibrary: true,
            reuseBundledStdlib: true
        )
        #expect(!context.options.includeStdlib)
        #expect(context.options.stdlibLibraryPath == nil)
        #expect(context.stdlibSemaSnapshot == nil)
        #expect(context.sourceManager.fileCount == 0)
    }

    @Test func defaultArtifactPermissionDoesNotOptInThroughCompileExpectations() throws {
        let source = "fun answer(): Int = 42"
        let contexts = try [
            semaContext(from: source, allowDefaultStdlibLibrary: true),
            semaContext(from: [source], allowDefaultStdlibLibrary: true),
            kirContext(from: source, allowDefaultStdlibLibrary: true),
            kirContext(from: [source], allowDefaultStdlibLibrary: true),
            loweringContext(from: source, allowDefaultStdlibLibrary: true),
            loweringContext(from: [source], allowDefaultStdlibLibrary: true),
        ]
        for context in contexts {
            #expect(!context.options.includeStdlib)
            #expect(context.options.stdlibLibraryPath == nil)
            #expect(context.stdlibSemaSnapshot == nil)
        }
    }

    @Test func multiSourceContextsRequireExplicitStdlibOptIn() {
        let sources = ["fun answer(): Int = 42", "fun useAnswer(): Int = answer()"]

        let defaults = makeContextFromSources(sources).options
        #expect(!defaults.includeStdlib)
        #expect(defaults.stdlibLibraryPath == nil)

        let source = makeContextFromSources(sources, includeStdlib: true).options
        #expect(source.includeStdlib)
        #expect(source.stdlibLibraryPath == nil)

        let automatic = makeContextFromSources(
            sources,
            includeStdlib: true,
            allowDefaultStdlibLibrary: true
        ).options
        #expect(automatic.includeStdlib || automatic.stdlibLibraryPath != nil)

        let disabled = makeContextFromSources(
            sources,
            includeStdlib: false,
            allowDefaultStdlibLibrary: true
        ).options
        #expect(!disabled.includeStdlib)
        #expect(disabled.stdlibLibraryPath == nil)
    }

    @Test func semaContextReturnsCompiledContextForCleanSource() throws {
        let ctx = try semaContext(
            from: "fun answer(): Int = 42",
            includeStdlib: false
        )
        #expect(ctx.sema != nil)
        #expect(ctx.ast != nil)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func semaContextAcceptsExpectedErrorDiagnostic() throws {
        let ctx = try semaContext(
            from: "fun broken() = missingName",
            expecting: [.error("KSWIFTK-SEMA-0022", containing: "Unresolved reference 'missingName'")],
            includeStdlib: false
        )
        #expect(ctx.sema != nil)
        #expect(ctx.errorDiagnostics.count == 1)
    }

    @Test func semaContextCompilesMultipleSourcesAsOneModule() throws {
        let ctx = try semaContext(
            from: [
                "fun meaning(): Int = 42",
                "fun useMeaning(): Int = meaning()",
            ],
            includeStdlib: false
        )
        #expect(ctx.sema != nil)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func kirContextRunsThroughKIRBuild() throws {
        let ctx = try kirContext(
            from: "fun compose(a: Int, b: Int): Int = a + b",
            includeStdlib: false
        )
        #expect(ctx.kir != nil)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func loweringContextRunsThroughLowering() throws {
        let ctx = try loweringContext(
            from: "fun answer(): Int = 42",
            includeStdlib: false
        )
        #expect(ctx.kir != nil)
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test func compilationContextSymbolLooksUpInternedFQName() throws {
        let ctx = try semaContext(
            from: """
            package com.example

            class Fixture
            """,
            includeStdlib: false
        )
        #expect(ctx.symbol("com.example.Fixture") != nil)
        #expect(ctx.symbol("com.example.Missing") == nil)
    }

    @Test func diagnosticQueriesFilterBySeverityAndCode() throws {
        let ctx = try semaContext(
            from: "fun broken() = missingName",
            expecting: [.error("KSWIFTK-SEMA-0022")],
            includeStdlib: false
        )
        #expect(ctx.errorDiagnostics.count == 1)
        #expect(ctx.warningDiagnostics.isEmpty)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0022").count == 1)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0022", severity: .error).count == 1)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0022", severity: .warning).isEmpty)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-0001").isEmpty)
    }

    @Test func assertExpectedDiagnosticsMatchesFabricatedDiagnostics() {
        let diagnostics = [
            Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-0022",
                message: "Unresolved reference 'foo'.",
                primaryRange: nil,
                secondaryRanges: []
            ),
            Diagnostic(
                severity: .warning,
                code: "KSWIFTK-SEMA-0102",
                message: "Deprecated.",
                primaryRange: nil,
                secondaryRanges: []
            ),
        ]
        assertExpectedDiagnostics(
            [
                .error("KSWIFTK-SEMA-0022", containing: "Unresolved reference"),
                .warning("KSWIFTK-SEMA-0102"),
            ],
            in: diagnostics
        )
    }

    @Test func atLeastExpectationAllowsAdditionalCascadingErrors() {
        let diagnostics = [
            Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-0022",
                message: "Unresolved reference 'foo'.",
                primaryRange: nil,
                secondaryRanges: []
            ),
            Diagnostic(
                severity: .error,
                code: "KSWIFTK-SEMA-9999",
                message: "Cascading error.",
                primaryRange: nil,
                secondaryRanges: []
            ),
        ]
        assertExpectedDiagnostics(
            [.error("KSWIFTK-SEMA-0022", atLeast: true)],
            in: diagnostics
        )
    }
}

@Suite("Sema.KklibSemaSession", .serialized)
struct KklibSemaSessionTests {
    @Test
    func cachedImportSnapshotBranchesWithoutLeakingRequestSymbols() throws {
        let library = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-sema-session-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: library) }
        try "{\"formatVersion\":2,\"metadata\":\"metadata.bin\"}"
            .write(to: library.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try Data([0]).write(to: library.appendingPathComponent("metadata.bin"))

        let options = CompilerOptions(
            moduleName: "SessionTest",
            inputs: [],
            outputPath: library.appendingPathComponent("out").path,
            emit: .executable,
            target: .hostDefault(),
            includeStdlib: false,
            stdlibLibraryPath: library.path
        )
        let interner = StringInterner()
        let symbols = SymbolTable()
        let importedName = interner.intern("stdlibEntry")
        let importedSymbol = symbols.define(
            kind: .function,
            name: importedName,
            fqName: [interner.intern("kotlin"), importedName],
            declSite: nil,
            visibility: .public,
            flags: [.importedLibrary]
        )
        let types = TypeSystem()
        types.symbolTable = symbols
        let importWork = DataFlowSemaPhase.LibraryImportDeferredWork(
            pendingSupertypeEdges: [],
            importedBindings: [],
            lazyLoaderState: DataFlowSemaPhase.ImportedLibraryLazyLoaderState(),
            stdlibModuleName: interner.intern("stdlib"),
            klibModules: [],
            stdlibMemberKeys: []
        )

        KklibSemaSession.isEnabled = true
        defer { KklibSemaSession.isEnabled = false }
        #expect(KklibSemaSession.shouldCache(options: options))
        KklibSemaSession.store(
            options: options,
            symbols: symbols,
            types: types,
            interner: interner,
            work: importWork,
            importDiagnostics: []
        )

        let snapshot = try #require(KklibSemaSession.cachedSnapshot(options: options))
        let firstSymbols = snapshot.makeSymbols()
        let firstTypes = snapshot.makeTypes(symbols: firstSymbols)
        let firstInterner = snapshot.interner.makeSemaWorkerInterner()
        let (inlineFunctions, restoredWork) = snapshot.makeDeferredWork(
            phase: DataFlowSemaPhase(),
            symbols: firstSymbols,
            types: firstTypes,
            diagnostics: DiagnosticEngine(),
            interner: firstInterner
        )
        #expect(firstSymbols.lookupAll(fqName: [firstInterner.intern("kotlin"), importedName]) == [importedSymbol])
        #expect(restoredWork.importedBindings.isEmpty)
        #expect(inlineFunctions.isEmpty)

        let requestOnlyName = firstInterner.intern("requestOnlyDeclaration")
        _ = firstSymbols.define(
            kind: .function,
            name: requestOnlyName,
            fqName: [requestOnlyName],
            declSite: nil,
            visibility: .public
        )

        let secondSymbols = snapshot.makeSymbols()
        let secondInterner = snapshot.interner.makeSemaWorkerInterner()
        #expect(secondSymbols.lookupAll(fqName: [secondInterner.intern("requestOnlyDeclaration")]).isEmpty)
        #expect(secondSymbols.lookupAll(fqName: [secondInterner.intern("kotlin"), importedName]) == [importedSymbol])
    }
}
