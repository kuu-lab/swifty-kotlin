@testable import CompilerCore
import JVMFrontend
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct CompilerSubPhaseTimingTests {
    @Test(arguments: [false, true])
    func testSemaAndLoweringTimingPreservesKIRAndPassOrder(includeStdlib: Bool) throws {
        try withTemporaryFile(contents: "fun twice(x: Int): Int = x * 2\nfun main(): Int = twice(21)") { path in
            let plain = makeCompilationContext(inputs: [path], includeStdlib: includeStdlib)
            let timed = makeCompilationContext(inputs: [path], includeStdlib: includeStdlib)
            let timer = PhaseTimer()
            timed.installPhaseTimer(timer)
            for ctx in [plain, timed] {
                try runFrontend(ctx)
                ctx.phaseTimer?.beginPhase(SemaPhase.name)
                try SemaPhase().run(ctx)
                ctx.phaseTimer?.endPhase()
                try BuildKIRPhase().run(ctx)
                ctx.phaseTimer?.beginPhase(LoweringPhase.name)
                try LoweringPhase().run(ctx)
                ctx.phaseTimer?.endPhase()
                #expect(!ctx.diagnostics.hasError)
            }
            let sema = try #require(timer.phaseRecords.first { $0.name == SemaPhase.name })
            #expect(sema.subRecords.map(\.name) == ["DataFlowSema", "TypeCheckSema"])
            let dataFlow = sema.subRecords[0]
            for name in ["loadImports", "mergeImportedStdlibSymbolsIntoBundledIndex", "registerSyntheticDelegateStubs",
                         "collectAllHeaders", "runValidationPasses", "runBodyAnalysis"] {
                #expect(dataFlow.subRecords.contains { $0.name == name })
            }
            let validations = try #require(dataFlow.subRecords.first { $0.name == "runValidationPasses" })
            #expect(validations.subRecords.contains { $0.name == "validateTypeAliasCycles" })
            #expect(validations.subRecords.contains { $0.name == "synthesizeNominalLayouts" })
            let lowered = try #require(timed.kir)
            let lowerings = try #require(timer.phaseRecords.first { $0.name == LoweringPhase.name })
            #expect(lowerings.subRecords.map(\.name) == LoweringPhase.makeDefaultPasses().map { type(of: $0).name })
            #expect(lowerings.subRecords.map(\.name) == lowered.executedLowerings)
            #expect(lowered.dump(interner: timed.interner, symbols: timed.sema?.symbols) == plain.kir?.dump(interner: plain.interner, symbols: plain.sema?.symbols))
        }
    }

    @Test
    func testIndexedImportTimingKeepsMaterializationLazyAndAttributesItToActivePhase() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"TimedImport","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let records = ["first", "second"].map { name in
            MetadataRecord(kind: .function, mangledName: "_KK_" + name, fqName: "timed." + name,
                           arity: 0, typeSignature: "F0<I>")
        }
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"), options: .atomic)
        let ctx = makeCompilationContext(inputs: [], searchPaths: [directory.path], includeStdlib: false)
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        let timer = PhaseTimer()
        timer.beginPhase("Sema")
        _ = withSubPhaseTiming("loadImports", timer: timer) {
            DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types, diagnostics: ctx.diagnostics,
                interner: ctx.interner, importedInlineFunctions: ImportedInlineFunctionStore(), phaseTimer: timer
            )
        }
        timer.endPhase()
        #expect(!ctx.diagnostics.hasError)
        let imports = timer.phaseRecords[0].subRecords[0]
        for name in ["libraryDirectoryDiscovery", "libraryManifest", "indexDecode", "validateCompactIndex",
                     "importLibraryLoop", "importTail"]
        {
            #expect(imports.subRecords.contains { $0.name == name })
        }
        #expect(!imports.subRecords.contains { $0.name == "registerShells" })
        #expect(!timer.phaseRecords[0].subRecords.contains { $0.name == "imports.lazyMaterialize" })
        #expect(symbols.allSymbols().allSatisfy { !$0.flags.contains(.importedLibrary) })
        timer.beginPhase("BuildKIR")
        for name in ["first", "second"] {
            let symbol = try #require(symbols.lookup(fqName: ["timed", name].map(ctx.interner.intern)))
            #expect(symbols.functionSignature(for: symbol)?.returnType == types.intType)
        }
        timer.endPhase()
        #expect(timer.phaseRecords[1].subRecords.map(\.name) == ["imports.lazyMaterialize"])
    }

    @Test
    func testCompactImportCreatesInitializerShellOnlyAfterOwnerLookup() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kklib")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        try #"{"formatVersion":2,"sourceVarargStorageABI":"array-v1","moduleName":"LazyInitializer","metadata":"metadata.bin"}"#
            .write(to: directory.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        let initializerLinkName = "_KK_timed_Unused_init"
        let records = [MetadataRecord(
            kind: .object,
            mangledName: "_KK_timed_Unused",
            fqName: "timed.Unused",
            objectInitializerLinkName: initializerLinkName
        )]
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: directory.appendingPathComponent("metadata.bin"))

        let ctx = makeCompilationContext(inputs: [], searchPaths: [directory.path], includeStdlib: false)
        let symbols = SymbolTable()
        let types = TypeSystem()
        types.symbolTable = symbols
        _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
            options: ctx.options,
            symbols: symbols,
            types: types,
            diagnostics: ctx.diagnostics,
            interner: ctx.interner,
            importedInlineFunctions: ImportedInlineFunctionStore()
        )

        let objectFQName = ["timed", "Unused"].map(ctx.interner.intern)
        #expect(!symbols.allSymbols().contains { $0.fqName == objectFQName })
        let object = try #require(symbols.lookup(fqName: objectFQName))
        let initializer = try #require(symbols.objectInitializerSymbolIfKnown(for: object))
        #expect(symbols.externalLinkName(for: initializer) == initializerLinkName)
        #expect(!ctx.diagnostics.hasError)
    }

    @Test
    func testKIRDumpIsTimedAsItsOwnPhase() throws {
        try withTemporaryFile(contents: "fun main(): Int = 42") { path in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output + ".kir") }
            let ctx = makeCompilationContext(inputs: [path], outputPath: output, includeStdlib: false)
            let timer = PhaseTimer()
            ctx.installPhaseTimer(timer)
            try runFrontend(ctx)
            try SemaPhase().run(ctx)
            try BuildKIRPhase().run(ctx)
            try LoweringPhase().run(ctx)
            CompilerDriver().emitKIRDump(ctx: ctx)
            #expect(!ctx.diagnostics.hasError)
            let dump = try #require(timer.phaseRecords.first { $0.name == "KIRDump" })
            #expect(dump.subRecords.map(\.name) == ["render", "write"])
            #expect(FileManager.default.fileExists(atPath: output + ".kir"))
        }
    }

    @Test
    func testKIRDumpReplacesExistingFileWithoutLeavingTempFiles() throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("out.kir").path
        try "stale".write(toFile: path, atomically: false, encoding: .utf8)
        try CompilerDriver.writeReplacingAtomically(path: path) { handle in
            try handle.write(contentsOf: Data("fresh".utf8))
        }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "fresh")
        struct Failure: Error {}
        #expect(throws: Failure.self) {
            try CompilerDriver.writeReplacingAtomically(path: path) { _ in throw Failure() }
        }
        #expect(try String(contentsOfFile: path, encoding: .utf8) == "fresh")
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["out.kir"])
    }
}

#if canImport(Testing)
@Suite
struct FrontendPhasesTests {
    // MARK: - LoadSourcesPhase

    @Test
    func testLoadSourcesWithNoInputsEmitsDiagnosticAndThrows() {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: false)
        #expect(throws: (any Error).self, "LoadSourcesPhase should throw when no inputs") { try LoadSourcesPhase().run(ctx) }
        assertHasDiagnostic("KSWIFTK-SOURCE-0001", in: ctx)
    }

    @Test
    func testLoadSourcesWithMissingFileEmitsDiagnosticAndThrows() {
        let missingPath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("kt")
            .path
        let ctx = makeCompilationContext(inputs: [missingPath], includeStdlib: false)
        #expect(throws: (any Error).self, "LoadSourcesPhase should throw for missing file") { try LoadSourcesPhase().run(ctx) }
        assertHasDiagnostic("KSWIFTK-SOURCE-0002", in: ctx)
    }

    @Test
    func testLoadSourcesWithValidFileSucceeds() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
            #expect(throws: Never.self) { try LoadSourcesPhase().run(ctx) }
            #expect(!(ctx.diagnostics.hasError), "No errors expected for valid input file")
            #expect(ctx.sourceManager.fileID(forPath: path) != nil, "Source manager should have loaded the requested file")
        }
    }

    @Test
    func testLoadSourcesRespectsIncludeStdlibOption() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let withoutStdlib = makeCompilationContext(inputs: [path], includeStdlib: false)
            #expect(throws: Never.self) { try LoadSourcesPhase().run(withoutStdlib) }
            #expect(
                withoutStdlib.sourceManager.fileIDs().allSatisfy {
                    !withoutStdlib.sourceManager.path(of: $0).hasPrefix("__bundled_")
                },
                "--no-stdlib should not inject bundled sources"
            )

            let withStdlib = makeCompilationContext(inputs: [path], includeStdlib: true)
            #expect(throws: Never.self) { try LoadSourcesPhase().run(withStdlib) }
            #expect(
                withStdlib.sourceManager.fileIDs().contains {
                    withStdlib.sourceManager.path(of: $0).hasPrefix("__bundled_")
                },
                "stdlib-enabled compilation should inject bundled sources"
            )
        }
    }

    @Test
    func testLoadSourcesSkipsDuplicatePaths() throws {
        try withTemporaryFile(contents: "fun main() {}") { path in
            let ctx = makeCompilationContext(inputs: [path, path], includeStdlib: false)
            #expect(throws: Never.self) { try LoadSourcesPhase().run(ctx) }
            // File should be loaded only once — verify by loading a single file and comparing
            let singleCtx = makeCompilationContext(inputs: [path], includeStdlib: false)
            #expect(throws: Never.self) { try LoadSourcesPhase().run(singleCtx) }
            #expect(ctx.sourceManager.fileIDs().count == singleCtx.sourceManager.fileIDs().count, "Duplicate paths should be loaded only once")
            #expect(ctx.sourceManager.fileIDs().count == 1)
            #expect(ctx.sourceManager.fileID(forPath: path) != nil)
        }
    }

    @Test
    func testBundledStdlibMissingResourcePathEmits0101AndThrows() {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
        #expect(throws: (any Error).self) {
            try LoadSourcesPhase().injectBundledStdlib(into: ctx, resourcePath: nil)
        }
        assertHasDiagnostic("KSWIFTK-SOURCE-0101", in: ctx)
    }

    @Test
    func testBundledStdlibMissingStdlibDirEmits0101AndThrows() {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
        let resourcePath = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .path
        defer { try? FileManager.default.removeItem(atPath: resourcePath) }
        #expect(throws: (any Error).self) {
            try LoadSourcesPhase().injectBundledStdlib(into: ctx, resourcePath: resourcePath)
        }
        assertHasDiagnostic("KSWIFTK-SOURCE-0101", in: ctx)
    }

    @Test
    func testBundledStdlibUnreadableSourceEmits0102AndThrows() throws {
        let ctx = makeCompilationContext(inputs: [], includeStdlib: true)
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let stdlibDir = tempDir.appendingPathComponent("Stdlib")
        try FileManager.default.createDirectory(at: stdlibDir, withIntermediateDirectories: true)
        // Use a directory named `.kt` instead of a real file; `FileManager.contents(atPath:)`
        // returns nil for directories even when running as root, so this failure path is
        // independent of the current user/permission bits.
        let unreadablePath = stdlibDir.appendingPathComponent("test.kt")
        try FileManager.default.createDirectory(at: unreadablePath, withIntermediateDirectories: true)
        defer {
            try? FileManager.default.removeItem(at: tempDir)
        }
        #expect(throws: (any Error).self) {
            try LoadSourcesPhase().injectBundledStdlib(into: ctx, resourcePath: tempDir.path)
        }
        assertHasDiagnostic("KSWIFTK-SOURCE-0102", in: ctx)
    }

    // MARK: - LexPhase

    @Test
    func testLexPhasePopulatesTokens() throws {
        let source = "fun main() { println(42) }"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        #expect(throws: Never.self) { try LexPhase().run(ctx) }
        #expect(!(ctx.tokens.isEmpty), "LexPhase should populate ctx.tokens")
    }

    @Test
    func testLexPhasePopulatesTokensByFile() throws {
        let source = "fun main() {}"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        #expect(throws: Never.self) { try LexPhase().run(ctx) }
        let (_, fileTokens) = try #require(ctx.tokensByFile.first)
        #expect(!(fileTokens.isEmpty), "LexPhase should populate per-file tokens")
    }

    @Test
    func testLexPhaseProducesEOFTokenLast() throws {
        let source = "val x = 1"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        #expect(throws: Never.self) { try LexPhase().run(ctx) }
        #expect(!(ctx.tokens.isEmpty))
        let fileTokens = ctx.tokensByFile.first?.1
        #expect(fileTokens?.last?.kind == .eof, "Last token in file should be EOF")
    }

    @Test
    func testLexPhaseDerivesFlatTokensInFileOrderWithoutEOF() throws {
        try withTemporaryFiles(contents: ["val x = 1", "", "val y = 2"]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)

            let files = ctx.tokensByFile
            try #require(files.count == 3)
            #expect(files.allSatisfy { $0.1.last?.kind == .eof })
            let flat = Array(files[0].1.dropLast()) + files[2].1.dropLast()
            #expect(ctx.tokens == flat)
            ctx.storeLexResults(allTokens: [], tokensByFile: files)
            #expect(ctx.tokens.isEmpty)
            ctx.storeLexResults(tokensByFile: files)
            #expect(ctx.tokens == flat)
        }
    }

    @Test
    func testLexPhaseAssignsInternedStringIDsInFileOrder() throws {
        let delayedFirstFile = String(repeating: " ", count: 500_000)
            + "fun firstFileIdentifier() = \"first-segment\""
        let immediateSecondFile = "fun secondFileIdentifier() = \"second-segment\""

        try withTemporaryFiles(contents: [delayedFirstFile, immediateSecondFile]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try LoadSourcesPhase().run(ctx)
            try LexPhase().run(ctx)

            let values = ctx.interner.snapshotValues()
            let firstIdentifierIndex = try #require(values.firstIndex(of: "firstFileIdentifier"))
            let secondIdentifierIndex = try #require(values.firstIndex(of: "secondFileIdentifier"))
            let firstSegmentIndex = try #require(values.firstIndex(of: "first-segment"))
            let secondSegmentIndex = try #require(values.firstIndex(of: "second-segment"))

            #expect(firstIdentifierIndex < secondIdentifierIndex)
            #expect(firstSegmentIndex < secondSegmentIndex)
        }
    }

    @Test
    func testIncrementalFrontendLexesParsesAndBuildsOnlyRecompiledFiles() throws {
        try withTemporaryFiles(contents: [
            "fun kept(): String = \"kept\"",
            "fun oldChanged(): String = kept()",
        ]) { paths in
            let initialCtx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runFrontend(initialCtx)
            let cachedState = try #require(IncrementalFrontendState(context: initialCtx, buildConfigurationHash: "test"))

            try "fun newChanged(): String = kept()".write(toFile: paths[1], atomically: true, encoding: .utf8)

            let incrementalCtx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try LoadSourcesPhase().run(incrementalCtx)
            incrementalCtx.interner.preload(cachedState.internerValues)
            incrementalCtx.setIncrementalRecompileSet([paths[1]])
            incrementalCtx.installIncrementalFrontendState(cachedState)

            try LexPhase().run(incrementalCtx)
            // FileIDs 0-7 = bundled stdlib (6 auto-loaded + 2 residual), FileID 8 = kept, FileID 9 = changed
            let changedFileID = FileID(rawValue: Int32(incrementalCtx.sourceManager.fileIDs().count - 1))
            #expect(incrementalCtx.tokensByFile.map(\.0) == [changedFileID])

            try ParsePhase().run(incrementalCtx)
            #expect(incrementalCtx.syntaxTrees.map(\.0) == [changedFileID])

            try BuildASTPhase().run(incrementalCtx)
            let ast = try #require(incrementalCtx.ast)
            let allFileIDs = (0 ..< incrementalCtx.sourceManager.fileIDs().count).map { FileID(rawValue: Int32($0)) }
            #expect(ast.files.map(\.fileID) == allFileIDs)
            #expect(Set(ast.activeDeclsByFileRawID.keys) == Set(allFileIDs.map(\.rawValue)))

            let topLevelNames = ast.files.flatMap(\.topLevelDecls).compactMap { declID -> String? in
                guard let decl = ast.arena.decl(declID), case let .funDecl(funDecl) = decl else {
                    return nil
                }
                return incrementalCtx.interner.resolve(funDecl.name)
            }
            #expect(topLevelNames.contains("kept"))
            #expect(topLevelNames.contains("newChanged"))
            #expect(!(topLevelNames.contains("oldChanged")))

            try SemaPhase().run(incrementalCtx)
            #expect(
                !(incrementalCtx.diagnostics.hasError),
                Comment(rawValue: "Unexpected diagnostics: \(incrementalCtx.diagnostics.diagnostics)")
            )
        }
    }

    // MARK: - ParsePhase

    @Test
    func testParsePhasePopulatesSyntaxTrees() throws {
        let source = "fun main() {}"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        #expect(throws: Never.self) { try ParsePhase().run(ctx) }
        #expect(!(ctx.syntaxTrees.isEmpty), "ParsePhase should populate syntaxTrees")
    }

    @Test
    func testParsePhasePopulatesSyntaxArenaPerFile() throws {
        let source = "fun main() {}"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        #expect(throws: Never.self) { try ParsePhase().run(ctx) }
        let (_, arena, root) = try #require(ctx.syntaxTrees.first)
        #expect(arena.node(root).kind == .kotlinFile, "ParsePhase should store each file's SyntaxArena and root")
    }

    @Test
    func testParsePhaseHandlesValidDeclarations() throws {
        let source = """
        class Foo {
            fun bar(): Int = 42
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        #expect(throws: Never.self) { try ParsePhase().run(ctx) }
        #expect(!(ctx.diagnostics.hasError), "Valid Kotlin source should parse without errors")
    }

    // MARK: - BuildASTPhase

    @Test
    func testBuildASTProducesASTModule() throws {
        let source = "fun main() {}"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        #expect(throws: Never.self) { try BuildASTPhase().run(ctx) }
        #expect(ctx.ast != nil, "BuildASTPhase should produce an ASTModule in ctx.ast")
    }

    @Test
    func testBuildASTPopulatesTopLevelDecls() throws {
        let source = """
        fun foo() {}
        fun bar() {}
        """
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        try BuildASTPhase().run(ctx)
        let ast = try #require(ctx.ast)
        let totalDecls = ast.sortedFiles.reduce(0) { $0 + $1.topLevelDecls.count }
        #expect(totalDecls >= 2, "Should have at least 2 top-level declarations")
    }

    @Test
    func testBuildASTHandlesScriptMode() throws {
        let source = "val x = 42"
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try LexPhase().run(ctx)
        try ParsePhase().run(ctx)
        // Script mode may produce diagnostics but should not crash
        #expect(throws: Never.self) { try BuildASTPhase().run(ctx) }
        #expect(ctx.ast != nil, "BuildASTPhase should produce an ASTModule even for script-mode source")
    }

    // MARK: - Full frontend pipeline

    @Test
    func testFullFrontendPipelineSucceeds() throws {
        let source = """
        fun add(a: Int, b: Int): Int = a + b
        fun main() {
            val result = add(1, 2)
        }
        """
        let ctx = makeContextFromSource(source, includeStdlib: false)
        #expect(throws: Never.self) { try runFrontend(ctx) }
        #expect(ctx.ast != nil, "Full frontend pipeline should produce an ASTModule")
        #expect(!(ctx.diagnostics.hasError), "Valid Kotlin source should not produce errors")
    }
}
#endif
