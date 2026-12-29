#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct LibraryMetadataCacheBehaviorTests {
    // MARK: - P5-62: Library metadata cache tests

    @Test func testSignatureMemoizationDeduplicatesIdenticalTypeSignatures() throws {
        try #require(loadBundledLeanRuntime())
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        // Multiple functions share the same signature F1<I,I>
        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "SigMemo",
          "metadata": "metadata.bin"
        }
        """
        let names = ["inc", "dec", "neg", "abs", "dbl"]
        let records = names.map {
            MetadataRecord(kind: .function, mangledName: "_", fqName: "memo.\($0)", arity: 1, typeSignature: "F1<I,I>")
        }
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try MetadataEncoder().serializeCompactIndexed(records)
            .write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(
                inputs: [path],
                moduleName: "SigMemoApp",
                emit: .kirDump,
                searchPaths: [libDir.path],
                includeStdlib: true
            )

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

            // The current compact importer defers shells and signatures until
            // demand; perform the same five signature reads before checking memoization.
            for name in names {
                let symbol = try #require(symbols.lookup(fqName: ["memo", name].map(ctx.interner.intern)))
                try #require(symbols.functionSignature(for: symbol) != nil)
            }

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
        try #require(loadBundledLeanRuntime())
        let fm = FileManager.default
        let libraryCount = 5
        let symbolsPerLibrary = 20
        var libDirs: [String] = []
        defer {
            for path in libDirs { try? fm.removeItem(atPath: path) }
        }

        // Create multiple .kklib directories
        for libIndex in 0 ..< libraryCount {
            let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let libDir = baseDir.appendingPathExtension("kklib")
            try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
            libDirs.append(libDir.path)

            let manifest = """
            {
              "formatVersion": 2,
              "sourceVarargStorageABI": "array-v1",
              "moduleName": "BenchLib\(libIndex)",
              "metadata": "metadata.bin"
            }
            """
            let records = (0..<symbolsPerLibrary).map {
                MetadataRecord(kind: .function, mangledName: "_", fqName: "bench\(libIndex).fn\($0)", arity: 1, typeSignature: "F1<I,I>")
            }

            try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            try MetadataEncoder().serializeCompactIndexed(records)
                .write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        }

        let source = "fun main() = 0"
        // Compare equivalent import and signature materialization on both paths.
        func demandAll(_ symbols: SymbolTable, interner: StringInterner) throws {
            for libIndex in 0..<libraryCount {
                for symIndex in 0..<symbolsPerLibrary {
                    let symbol = try #require(symbols.lookup(fqName: ["bench\(libIndex)", "fn\(symIndex)"].map(interner.intern)))
                    try #require(symbols.functionSignature(for: symbol) != nil)
                }
            }
        }

        let benchmarkEnabled = ProcessInfo.processInfo.environment["P5_62_BENCH_LOG"] != nil

        // Measure without cache
        let timeWithoutCache: Double = try {
            var total: Double = 0
            let iterations = benchmarkEnabled ? 3 : 1
            for _ in 0 ..< iterations {
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path],
                        moduleName: "BenchNoCache",
                        emit: .kirDump,
                        searchPaths: libDirs,
                        includeStdlib: true
                    )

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
                    try demandAll(symbols, interner: ctx.interner)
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
            let iterations = benchmarkEnabled ? 3 : 2
            for _ in 0 ..< iterations {
                try withTemporaryFile(contents: source) { path in
                    let ctx = makeCompilationContext(
                        inputs: [path],
                        moduleName: "BenchWithCache",
                        emit: .kirDump,
                        searchPaths: libDirs,
                        includeStdlib: true
                    )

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
                    try demandAll(symbols, interner: ctx.interner)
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
        for directory in libDirs {
            let path = URL(fileURLWithPath: directory).appendingPathComponent("metadata.bin").path
            #expect(cache.cachedIndexedMetadataFile(metadataPath: path)?.entries.count == symbolsPerLibrary)
        }
        #expect(cache.signatureCacheCount > 0, "Should have cached type signatures")

        // Log timing results only when P5_62_BENCH_LOG env var is set,
        // keeping normal CI runs quiet and deterministic.
        if benchmarkEnabled {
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
