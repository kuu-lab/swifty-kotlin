#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LibraryInlineImportLabelTests {
    @Test
    func testParameterCallUsesTheSameLocalIdentityAsItsReference() throws {
        let types = TypeSystem()
        let callback = types.make(.functionType(FunctionType(params: [], returnType: types.booleanType)))
        let name = "kotlin.helper.predicate"
        let encodedName = Data(name.utf8).base64EncodedString()
        var imported: KIRFunction?
        try withTemporaryFile(contents: """
        params=1
        paramSymbols=10
        body:
        const result=20 value=symbol:10
        call symbol=10 calleeB64=a2tfZnVuY3Rpb25faW52b2tlXzA= args=[20] result=21 symbolFQNameB64=\(encodedName)
        returnValue value=21
        """, fileExtension: "kir") { path in
            imported = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100),
                signature: FunctionSignature(parameterTypes: [callback], returnType: types.booleanType),
                types: types, interner: StringInterner(), diagnostics: DiagnosticEngine(),
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [name: SymbolID(rawValue: 900)])
            )
        }
        let function = try #require(imported)
        guard case let .constValue(_, .symbolRef(reference)) = function.body[0],
              case let .call(callee, _, _, _, _, _, _, _) = function.body[1]
        else {
            Issue.record("Expected a parameter reference followed by its invocation")
            return
        }
        #expect(reference == function.params[0].symbol)
        #expect(callee == reference)
        #expect(callee != SymbolID(rawValue: 900))
    }

    @Test
    func testImportedReifiedHigherOrderFunctionKeepsRawTokenParameter() throws {
        let types = TypeSystem()
        let callback = types.make(.functionType(FunctionType(params: [], returnType: types.stringType)))
        let signature = FunctionSignature(
            parameterTypes: [types.nullableAnyType, callback], returnType: types.anyType,
            typeParameterSymbols: [SymbolID(rawValue: 77)], reifiedTypeParameterIndices: [0]
        )
        var imported: KIRFunction?
        try withTemporaryFile(contents: """
        params=3
        paramSymbols=10,11,12
        body:
        returnUnit
        """, fileExtension: "kir") { path in
            imported = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path, importedSymbol: SymbolID(rawValue: 100), signature: signature,
                types: types, interner: StringInterner(), diagnostics: DiagnosticEngine(),
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [:])
            )
        }
        let function = try #require(imported)
        #expect(function.params.map(\.type) == [types.nullableAnyType, callback, types.intType])
    }

    private func parseInlineArtifact(
        content: String,
        diagnostics: DiagnosticEngine = DiagnosticEngine()
    ) throws -> (function: KIRFunction?, diagnostics: DiagnosticEngine) {
        let types = TypeSystem()
        let interner = StringInterner()
        var resultFunction: KIRFunction?

        try withTemporaryFile(contents: content, fileExtension: "kir") { path in
            resultFunction = DataFlowSemaPhase.parseImportedInlineFunction(
                path: path,
                importedSymbol: SymbolID(rawValue: 100),
                signature: nil,
                types: types,
                interner: interner,
                diagnostics: diagnostics,
                resolver: ImportedSymbolResolver(externalLinkNameToSymbol: [:], importedSymbolByFQName: [:])
            )
        }
        return (resultFunction, diagnostics)
    }

    @Test(arguments: ["", "version=1\n", "version=2\n"])
    func testLegacyInlineArtifactVersionsRetainBody(header: String) throws {
        let (function, diagnostics) = try parseInlineArtifact(
            content: header + "params=0\nbody:\nreturnUnit\n"
        )
        #expect(diagnostics.diagnostics.isEmpty)
        #expect(function?.body == [.returnUnit])
    }

    @Test
    func testFutureInlineArtifactVersionRaisesCompilationError() throws {
        // A future format can reuse old op spellings with different physical
        // conventions. Even an otherwise readable body must not be imported.
        let (function, diagnostics) = try parseInlineArtifact(
            content: "version=3\nparams=0\nbody:\nreturnUnit\n"
        )
        #expect(function == nil)
        #expect(diagnostics.hasError)
        #expect(diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-LIB-0037" && $0.message.contains("version '3'")
        })
    }

    @Test
    func testCleanupContinuationsSurviveParsingAndMaterialization() throws {
        let artifact = """
        params=0
        body:
        beginNonLocalReturnScope value=500 target=10
        beginFinallyCleanup skipping=1
        endFinallyCleanup
        endNonLocalReturnScope
        label id=10
        resumeNonLocalReturn value=500
        returnUnit
        """
        let (parsed, diags) = try parseInlineArtifact(content: artifact)
        #expect(!diags.hasError)
        let function = try #require(parsed)
        var imported = [function.symbol: function]
        let arena = KIRArena()
        ImportedInlineKIRMaterializer.materialize(
            importedFunctions: &imported, arena: arena, types: TypeSystem(), interner: StringInterner()
        )
        let body = try #require(imported[function.symbol]?.body)
        guard case let .beginNonLocalReturnScope(slot, target, _) = body[0] else {
            Issue.record("Expected cleanup scope")
            return
        }
        #expect(slot.rawValue != 500)
        #expect(arena.expr(slot) != nil)
        #expect(target == 10)
        #expect(body[1] == .beginFinallyCleanup(skipping: 1))
        #expect(body[5] == .resumeNonLocalReturn(slot))
    }

    @Test
    func testPrivateReturnTargetKeepsLinkIdentity() throws {
        let link = "private_inline_value"
        let encoded = Data(link.utf8).base64EncodedString()
        let artifact = """
        params=0
        body:
        beginNonLocalReturnScope value=500 target=10 functionB64=\(encoded)
        nonLocalReturn value=501 targetB64=\(encoded)
        endNonLocalReturnScope
        label id=10
        returnUnit
        """
        let (parsed, diags) = try parseInlineArtifact(content: artifact)
        #expect(!diags.hasError)
        let function = try #require(parsed)
        guard case let .beginNonLocalReturnScope(_, _, target) = function.body[0],
              case let .nonLocalReturn(_, returnTarget) = function.body[1] else {
            Issue.record("Expected named return scope and return")
            return
        }
        #expect(target != nil)
        #expect(target == returnTarget)
        guard case .importedFunction = target else {
            Issue.record("Expected private inline target link")
            return
        }
    }

    @Test
    func testMalformedReturnTargetRejectsInlineBody() throws {
        let (function, diags) = try parseInlineArtifact(content: """
        params=0
        body:
        nonLocalReturnUnit targetB64=%%%
        """)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testDefinedLabelAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        params=0
        body:
        label id=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testJumpTargetAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        params=0
        body:
        jump target=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testJumpIfEqualTargetAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        params=0
        body:
        jumpIfEqual lhs=1 rhs=2 target=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testJumpIfNotNullTargetAtInt32MaxIsRejectedWithDiagnostic() throws {
        let artifact = """
        params=0
        body:
        jumpIfNotNull value=1 target=\(Int32.max)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testNegativeLabelIsRejectedWithDiagnostic() throws {
        let artifact = """
        params=0
        body:
        label id=-1
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function == nil)
        #expect(diags.diagnostics.contains { $0.code == "KSWIFTK-LIB-0023" })
    }

    @Test
    func testMaxSupportedLabelIsAccepted() throws {
        let maxLabel = InlineLabelAllocator.maxSupportedLabel
        let artifact = """
        params=0
        body:
        label id=\(maxLabel)
        jump target=\(maxLabel)
        returnUnit
        """
        let (function, diags) = try parseInlineArtifact(content: artifact)
        #expect(function != nil)
        #expect(!diags.hasError)
        #expect(diags.diagnostics.filter { $0.code == "KSWIFTK-LIB-0023" }.isEmpty)
        #expect(function?.body.contains(where: {
            if case let .label(id) = $0 { return id == maxLabel }
            return false
        }) == true)
        #expect(function?.body.contains(where: {
            if case let .jump(target) = $0 { return target == maxLabel }
            return false
        }) == true)
    }
}

@Suite
struct LibraryMetadataCacheBehaviorTests {
    // MARK: - P5-62: Library metadata cache tests

    @Test func testLibraryMetadataCacheReusesManifestAndMetadataOnSecondLoad() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "CacheTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=2
        function _ fq=cachetest.add schema=v1 arity=2 suspend=0 sig=F2<I,I,I>
        property _ fq=cachetest.version schema=v1 sig=I
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        // Use a shared interner across loads — mirrors real usage where the cache
        // lives within a single compilation session that shares one interner.
        let sharedInterner = StringInterner()

        // First load — cold cache
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "CacheApp1",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )

            let symbols1 = SymbolTable()
            let types1 = TypeSystem()
            let diagnostics1 = DiagnosticEngine()
            let inlineFns1 = ImportedInlineFunctionStore()
            let phase = DataFlowSemaPhase()
            _ = phase.loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols1,
                types: types1,
                diagnostics: diagnostics1,
                interner: sharedInterner,
                importedInlineFunctions: inlineFns1,
                cache: cache
            )

            #expect(cache.manifestCacheCount == 1, "Manifest should be cached after first load")
            #expect(cache.metadataCacheCount == 1, "Metadata should be cached after first load")
            #expect(cache.signatureCacheCount > 0, "Signatures should be cached after first load")

            let addSymbol = symbols1.lookupAll(fqName: ["cachetest", "add"].map(sharedInterner.intern))
                .compactMap { symbols1.symbol($0) }
                .first { symbol in symbol.kind == .function }
            #expect(addSymbol != nil, "Function 'add' should be imported")
        }

        let manifestCountAfterFirst = cache.manifestCacheCount
        let metadataCountAfterFirst = cache.metadataCacheCount
        let signatureCountAfterFirst = cache.signatureCacheCount

        // Second load — warm cache, same files, same interner
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "CacheApp2",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )

            let symbols2 = SymbolTable()
            let types2 = TypeSystem()
            let diagnostics2 = DiagnosticEngine()
            let inlineFns2 = ImportedInlineFunctionStore()
            let phase = DataFlowSemaPhase()
            _ = phase.loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols2,
                types: types2,
                diagnostics: diagnostics2,
                interner: sharedInterner,
                importedInlineFunctions: inlineFns2,
                cache: cache
            )

            // Manifest and metadata cache counts should remain the same (reused on second load).
            // The signature cache is cleared when using a different TypeSystem/SymbolTable, but its
            // entry count should return to the same value after being repopulated.
            #expect(cache.manifestCacheCount == manifestCountAfterFirst, "Manifest cache should be reused on second load")
            #expect(cache.metadataCacheCount == metadataCountAfterFirst, "Metadata cache should be reused on second load")
            #expect(cache.signatureCacheCount == signatureCountAfterFirst, "Signature cache should have the same number of entries after second load")

            let addSymbol = symbols2.lookupAll(fqName: ["cachetest", "add"].map(sharedInterner.intern))
                .compactMap { symbols2.symbol($0) }
                .first { symbol in symbol.kind == .function }
            #expect(addSymbol != nil, "Function 'add' should be imported from cache")
        }
    }

    @Test func testSignatureMemoizationDeduplicatesIdenticalTypeSignatures() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

        // Multiple functions share the same signature F1<I,I>
        let manifest = """
        {
          "formatVersion": 1,
          "moduleName": "SigMemo",
          "metadata": "metadata.bin"
        }
        """
        let metadata = """
        symbols=5
        function _ fq=memo.inc schema=v1 arity=1 suspend=0 sig=F1<I,I>
        function _ fq=memo.dec schema=v1 arity=1 suspend=0 sig=F1<I,I>
        function _ fq=memo.neg schema=v1 arity=1 suspend=0 sig=F1<I,I>
        function _ fq=memo.abs schema=v1 arity=1 suspend=0 sig=F1<I,I>
        function _ fq=memo.dbl schema=v1 arity=1 suspend=0 sig=F1<I,I>
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "SigMemoApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )
            try runFrontend(ctx)
            try BuildASTPhase().run(ctx)

            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            let phase = DataFlowSemaPhase()
            _ = phase.loadImportedLibrarySymbols(
                options: ctx.options,
                symbols: symbols,
                types: types,
                diagnostics: diagnostics,
                interner: ctx.interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            // All 5 functions share signature "F1<I,I>", so cache should have exactly 1 entry
            #expect(cache.signatureCacheCount == 1, "Identical signatures should be deduplicated in cache")

            // All 5 symbols should still be imported correctly
            let importedFunctions = symbols.allSymbols().filter { symbol in
                symbol.kind == .function && symbol.flags.contains(.synthetic)
            }
            #expect(importedFunctions.count == 5, "All 5 functions should be imported")

            // Each should have a valid function signature with 1 param
            for fn in importedFunctions {
                let sig = symbols.functionSignature(for: fn.id)
                #expect(sig != nil, "Function \(fn.id) should have a signature")
                #expect(sig?.parameterTypes.count == 1)
            }
        }
    }

    @Test func testMultiKklibCompileBenchmarkMeasuresSemaTime() throws {
        let fm = FileManager.default
        let libraryCount = 5
        let symbolsPerLibrary = 20
        var libDirs: [String] = []

        // Create multiple .kklib directories
        for libIndex in 0 ..< libraryCount {
            let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let libDir = baseDir.appendingPathExtension("kklib")
            try fm.createDirectory(at: libDir, withIntermediateDirectories: true)

            let manifest = """
            {
              "formatVersion": 1,
              "moduleName": "BenchLib\(libIndex)",
              "metadata": "metadata.bin"
            }
            """
            var metadataLines = ["symbols=\(symbolsPerLibrary)"]
            for symIndex in 0 ..< symbolsPerLibrary {
                metadataLines.append("function _ fq=bench\(libIndex).fn\(symIndex) schema=v1 arity=1 suspend=0 sig=F1<I,I>")
            }
            let metadata = metadataLines.joined(separator: "\n")

            try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), atomically: true, encoding: .utf8)
            libDirs.append(libDir.path)
        }

        let source = "fun main() = 0"

        // Measure without cache
        let timeWithoutCache: Double = try {
            var total: Double = 0
            let iterations = 3
            for _ in 0 ..< iterations {
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path],
                        moduleName: "BenchNoCache",
                        emit: .kirDump,
                        searchPaths: libDirs,
                        includeStdlib: true
                    )
                    try runFrontend(ctx)
                    try BuildASTPhase().run(ctx)

                    let symbols = SymbolTable()
                    let types = TypeSystem()
                    let diagnostics = DiagnosticEngine()
                    let inlineFns = ImportedInlineFunctionStore()
                    let phase = DataFlowSemaPhase()

                    let start = Date().timeIntervalSinceReferenceDate
                    _ = phase.loadImportedLibrarySymbols(
                        options: ctx.options,
                        symbols: symbols,
                        types: types,
                        diagnostics: diagnostics,
                        interner: ctx.interner,
                        importedInlineFunctions: inlineFns
                    )
                    let elapsed = Date().timeIntervalSinceReferenceDate - start
                    total += elapsed

                    // Verify correctness
                    let importedCount = symbols.allSymbols().filter { $0.flags.contains(.synthetic) && $0.kind == .function }.count
                    #expect(importedCount == libraryCount * symbolsPerLibrary,
                            "All \(libraryCount * symbolsPerLibrary) functions should be imported without cache")
                }
            }
            return total / Double(iterations)
        }()

        // Measure with cache (cold start + warm iterations)
        let cache = LibraryMetadataCache()
        let timeWithCache: Double = try {
            var total: Double = 0
            let iterations = 3
            for _ in 0 ..< iterations {
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path],
                        moduleName: "BenchWithCache",
                        emit: .kirDump,
                        searchPaths: libDirs,
                        includeStdlib: true
                    )
                    try runFrontend(ctx)
                    try BuildASTPhase().run(ctx)

                    let symbols = SymbolTable()
                    let types = TypeSystem()
                    let diagnostics = DiagnosticEngine()
                    let inlineFns = ImportedInlineFunctionStore()
                    let phase = DataFlowSemaPhase()

                    let start = Date().timeIntervalSinceReferenceDate
                    _ = phase.loadImportedLibrarySymbols(
                        options: ctx.options,
                        symbols: symbols,
                        types: types,
                        diagnostics: diagnostics,
                        interner: ctx.interner,
                        importedInlineFunctions: inlineFns,
                        cache: cache
                    )
                    let elapsed = Date().timeIntervalSinceReferenceDate - start
                    total += elapsed

                    // Verify correctness
                    let importedCount = symbols.allSymbols().filter { $0.flags.contains(.synthetic) && $0.kind == .function }.count
                    #expect(importedCount == libraryCount * symbolsPerLibrary,
                            "All \(libraryCount * symbolsPerLibrary) functions should be imported with cache")
                }
            }
            return total / Double(iterations)
        }()

        // Verify cache was populated
        #expect(cache.manifestCacheCount == libraryCount, "Should have cached all \(libraryCount) manifests")
        #expect(cache.metadataCacheCount == libraryCount, "Should have cached all \(libraryCount) metadata files")
        #expect(cache.signatureCacheCount > 0, "Should have cached type signatures")

        // Log timing results only when P5_62_BENCH_LOG env var is set,
        // keeping normal CI runs quiet and deterministic.
        if ProcessInfo.processInfo.environment["P5_62_BENCH_LOG"] != nil {
            print("[P5-62 Bench] Libraries=\(libraryCount) Symbols/lib=\(symbolsPerLibrary)")
            print("[P5-62 Bench] Avg Sema (no cache):   \(String(format: "%.4f", timeWithoutCache * 1000)) ms")
            print("[P5-62 Bench] Avg Sema (with cache):  \(String(format: "%.4f", timeWithCache * 1000)) ms")
            if timeWithoutCache > 0 {
                let ratio = timeWithCache / timeWithoutCache
                print("[P5-62 Bench] Ratio (cached/uncached): \(String(format: "%.2f", ratio))x")
            }
        }
    }
}
#endif
