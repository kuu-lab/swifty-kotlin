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
            "moduleName": "FixtureStdlib",
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "compilerVersion": CompilerBuildInfo.version,
            "metadata": "metadata.bin",
            "inlineKIRDir": "inline-kir",
            "objects": ["stdlib.o"],
        ]
        try JSONSerialization.data(withJSONObject: manifest).write(to: artifact.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "_fixture_answer", fqName: "fixture.importedAnswer",
            arity: 0, typeSignature: "F0<I>"
        )
        try MetadataEncoder().serializeCompactIndexed([record]).write(to: artifact.appendingPathComponent("metadata.bin"))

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

@Suite
struct SourceReferenceVarargArtifactABITests {
    @Test(arguments: [false, true], ["legacyReference", "arrayReference", "legacyPrimitive", "runtimeReference", "legacyReified", "arrayReified", "arrayRuntimeReified"])
    func storageCompatibilityAndReifiedArity(indexed: Bool, family: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let current = family.hasPrefix("array")
        let reified = family.hasSuffix("Reified")
        let runtimeBridge = family == "runtimeReference" || family == "arrayRuntimeReified"
        let primitive = family == "legacyPrimitive"
        let link = runtimeBridge ? "__kk_abi_test_reference" : "kk_fn_abi_probe"
        var manifest: [String: Any] = ["formatVersion": 1, "moduleName": "VarargABI", "metadata": "metadata.bin"]
        if current { manifest["sourceVarargStorageABI"] = "array-v1" }
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "_KK_abi_probe", fqName: "abi.probe", arity: 1,
            typeSignature: reified ? "F1<T0,Lkotlin_String;>" : primitive ? "F1<I,I>" : "F1<Lkotlin_String;,I>",
            callableTypeParameterSignatures: reified ? ["T0"] : [],
            valueParameterIsVararg: [!reified], valueParameterHasDefaultValues: [reified],
            valueParameterNames: ["values"], reifiedTypeParameterIndices: reified ? [0] : [],
            defaultStubExternalLinkName: reified ? "kk_fn_abi_probe_default" : nil,
            externalLinkName: link
        )
        let encoder = MetadataEncoder()
        let metadata = indexed ? encoder.serializeIndexed([record]) : encoder.serialize([record])
        try metadata.write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let source = reified ? "import abi.probe\nfun explicit() = probe<String>(\"x\")\nfun omitted() = probe<String>()"
            : primitive ? "import abi.probe\nfun caller() = probe(1)" : "import abi.probe\nfun caller() = probe(\"x\")"
        try withTemporaryFile(contents: source) { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            if family == "legacyReference" {
                try runSema(ctx)
                #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-LIB-0034" })
                return
            }
            try runToKIR(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let symbol = try #require(ctx.symbol("abi.probe"))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            #expect(signature.valueParameterIsVararg == [!reified], "public metadata retains the declaration element and vararg flag")
            if reified {
                #expect(signature.returnType == sema.types.stringType, "Lkotlin_String; decodes String, never Short")
            } else {
                let expectedParamType = primitive ? sema.types.intType : sema.types.stringType
                #expect(signature.parameterTypes == [expectedParamType])
            }
            #expect(sema.symbols.symbol(symbol)?.flags.contains(.legacyReifiedClassTokenABI) == !current)
            if reified {
                let module = try #require(ctx.kir)
                for (name, target) in [("explicit", link), ("omitted", "kk_fn_abi_probe_default")] {
                    let function = try findKIRFunction(named: name, in: module, interner: ctx.interner)
                    let calls = function.body.compactMap { instruction -> [KIRExprID]? in
                        guard case let .call(_, callee, arguments, _, _, _, _, _) = instruction else { return nil }
                        return ctx.interner.resolve(callee) == target || ctx.interner.resolve(callee) == (name == "omitted" ? "probe$default" : "probe") ? arguments : nil
                    }
                    try #require(calls.count == 1)
                    let expectedCount = 2 + (current && !runtimeBridge ? 1 : 0) + (name == "omitted" ? 1 : 0)
                    #expect(calls[0].count == expectedCount, "legacy class-only versus new class/component, mask stays last")
                    if name == "omitted" { #expect(module.arena.expr(try #require(calls[0].last)) == .intLiteral(1)) }
                }
                let stub = SyntheticSymbolScheme.defaultStubSymbol(for: symbol)
                let expectedStubParamCount = 3 + (current && !runtimeBridge ? 1 : 0)
                #expect(sema.symbols.functionSignature(for: stub)?.parameterTypes.count == expectedStubParamCount)
            }
        }
    }

    @Test(arguments: [false, true], [1, 2])
    func inlineArtifactRetainsEveryRawHiddenSlotAndPackedValueType(current: Bool, reifiedCount: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        let inline = directory.appendingPathComponent("inline-kir")
        try FileManager.default.createDirectory(at: inline, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        var manifest: [String: Any] = ["formatVersion": 1, "moduleName": "InlineArrayABI", "metadata": "metadata.bin", "inlineKIRDir": "inline-kir"]
        if current { manifest["sourceVarargStorageABI"] = "array-v1" }
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let record = MetadataRecord(
            kind: .function, mangledName: "InlineTokens", fqName: "abi.inlineTokens", arity: current ? 1 : 0, isInline: true,
            typeSignature: current ? "F1<Lkotlin_String;,U>" : "F0<U>",
            callableTypeParameterSignatures: (0..<reifiedCount).map { "T\($0)" },
            valueParameterIsVararg: current ? [true] : [],
            reifiedTypeParameterIndices: Set(0..<reifiedCount), externalLinkName: "kk_fn_abi_inlineTokens"
        )
        // The isolated artifact must supply its physical storage dependency.
        let arrayRecord = MetadataRecord(kind: .class, mangledName: "Array", fqName: "kotlin.Array",
                                         nominalTypeParameters: "T9000:i")
        try MetadataEncoder().serialize([arrayRecord, record]).write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let hidden = reifiedCount * (current ? 2 : 1)
        let count = hidden + (current ? 1 : 0)
        let parameterSymbols = (0..<count).map { String(100 + $0) }.joined(separator: ",")
        let artifact = "version=2\nparams=\(count)\nparamSymbols=\(parameterSymbols)\nbody:\nreturnUnit\n"
        try artifact.write(to: inline.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: record.mangledName)), atomically: true, encoding: .utf8)
        let arguments = reifiedCount == 1 ? "String" : "String, Int"
        let values = current ? "\"x\"" : ""
        try withTemporaryFile(contents: "import abi.inlineTokens\nfun caller() { inlineTokens<\(arguments)>(\(values)) }") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let sema = try #require(ctx.sema)
            let symbol = try #require(ctx.symbol("abi.inlineTokens"))
            let function = try #require(sema.importedInlineFunctions.function(for: symbol, arena: KIRArena()))
            #expect(function.params.count == count)
            #expect(function.params.suffix(hidden).allSatisfy { $0.type == sema.types.intType }, "every class/component descriptor stays a raw word")
            if current {
                guard case let .classType(array) = sema.types.kind(of: function.params[0].type) else {
                    Issue.record("new source reference-vararg body parameter must be Array storage")
                    return
                }
                #expect(sema.symbols.symbol(array.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", "Array"])
            }
        }
    }


    @Test(arguments: [false, true], ["reference", "twoReified", "legacyPrimitive"])
    func inlineDefaultStubKeepsLeadingPackedValuesAndExplicitHiddenWords(memberExtension: Bool, family: String) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).appendingPathExtension("kklib")
        let inline = directory.appendingPathComponent("inline-kir")
        try FileManager.default.createDirectory(at: inline, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let primitive = family == "legacyPrimitive"
        let reifiedCount = family == "twoReified" ? 2 : 0
        var manifest: [String: Any] = ["formatVersion": 1, "moduleName": "DefaultArrayABI", "metadata": "metadata.bin", "inlineKIRDir": "inline-kir"]
        if !primitive { manifest["sourceVarargStorageABI"] = "array-v1" }
        try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys]).write(to: directory.appendingPathComponent("manifest.json"))
        let name = memberExtension ? "abi.Host.words" : "abi.words"
        let defaultLink = "kk_fn_abi_words_default"
        let record = MetadataRecord(
            kind: .function, mangledName: "DefaultWords", fqName: name, arity: 1, isInline: true,
            isMemberExtension: memberExtension, receiverOwnerFQName: memberExtension ? "kotlin.String" : nil,
            typeSignature: memberExtension
                ? (primitive ? "F1<RLkotlin_String;,I,U>" : "F1<RLkotlin_String;,Lkotlin_String;,U>")
                : (primitive ? "F1<I,U>" : "F1<Lkotlin_String;,U>"),
            callableTypeParameterSignatures: (0..<reifiedCount).map { "T\($0)" },
            valueParameterIsVararg: [true], valueParameterHasDefaultValues: [true],
            reifiedTypeParameterIndices: Set(0..<reifiedCount),
            defaultStubExternalLinkName: defaultLink, externalLinkName: "kk_fn_abi_words"
        )
        // Include the dependency even though this fixture omits the bundled stdlib.
        let arrayRecord = MetadataRecord(kind: .class, mangledName: primitive ? "IntArray" : "Array",
                                         fqName: primitive ? "kotlin.IntArray" : "kotlin.Array",
                                         nominalTypeParameters: primitive ? nil : "T9000:i")
        var records = [arrayRecord, record]
        if memberExtension { records.insert(MetadataRecord(kind: .class, mangledName: "Host", fqName: "abi.Host"), at: 0) }
        try MetadataEncoder().serializeIndexed(records).write(to: directory.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
        let leading = memberExtension ? 2 : 0
        let hiddenAndMask = reifiedCount * 2 + 1
        let count = leading + 1 + hiddenAndMask
        let parameterSymbols = (0..<count).map { String(200 + $0) }.joined(separator: ",")
        let artifact = "version=2\nparams=\(count)\nparamSymbols=\(parameterSymbols)\nbody:\nreturnUnit\n"
        try artifact.write(to: inline.appendingPathComponent(MetadataEncoder.inlineKIRFileName(for: defaultLink)), atomically: true, encoding: .utf8)
        try withTemporaryFile(contents: "fun caller() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], searchPaths: [directory.path], includeStdlib: false)
            try runSema(ctx)
            let sema = try #require(ctx.sema)
            let symbol = try #require(sema.symbols.lookup(fqName: name.split(separator: ".").map { ctx.interner.intern(String($0)) }))
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            if memberExtension { try #require(signature.receiverType != nil, "Fixture must encode its extension receiver") }
            let stub = SyntheticSymbolScheme.defaultStubSymbol(for: symbol)
            let stubSignature = try #require(sema.symbols.functionSignature(for: stub))
            let function = try #require(sema.importedInlineFunctions.function(for: stub, arena: KIRArena()))
            #expect(function.params.count == count)
            #expect(function.params.suffix(hiddenAndMask).allSatisfy { $0.type == sema.types.intType })
            if memberExtension {
                #expect(stubSignature.receiverType == nil)
                #expect(function.params[0].type == stubSignature.parameterTypes[0], "leading dispatch receiver retains its class type")
                #expect(function.params[1].type == signature.receiverType, "leading extension receiver retains its type")
            }
            guard case let .classType(array) = sema.types.kind(of: function.params[leading].type) else {
                Issue.record("default inline body vararg must retain physical array storage")
                return
            }
            let expectedArrayName = primitive ? "IntArray" : "Array"
            #expect(sema.symbols.symbol(array.classSymbol)?.fqName.map(ctx.interner.resolve) == ["kotlin", expectedArrayName])
        }
    }

}
