#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LibraryMetadataCacheBehaviorTests {
    @Test func testMultipleLibrariesAllCached() throws {
        let fm = FileManager.default
        var libDirs: [String] = []
        defer {
            for path in libDirs { try? fm.removeItem(atPath: path) }
        }

        for i in 0 ..< 3 {
            let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            let libDir = baseDir.appendingPathExtension("kklib")
            try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
            libDirs.append(libDir.path)
            let manifest = """
            { "formatVersion": 2, "sourceVarargStorageABI": "array-v1", "moduleName": "Multi\(i)", "metadata": "metadata.bin" }
            """
            let metadata = MetadataEncoder().serializeCompactIndexed([
                MetadataRecord(kind: .function, mangledName: "_", fqName: "multi\(i).fn\(i)", typeSignature: "F0<I>"),
            ])
            try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
            try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)
        }

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "MultiApp", emit: .kirDump, searchPaths: libDirs, includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            for i in 0 ..< 3 {
                let function = try #require(symbols.lookup(fqName: ["multi\(i)", "fn\(i)"].map(interner.intern)))
                #expect(symbols.functionSignature(for: function) != nil)
            }
            // All 3 functions should be imported
            let syntheticFns = symbols.allSymbols().filter { $0.flags.contains(.synthetic) && $0.kind == .function }
            #expect(syntheticFns.count == 3, "All 3 library functions should be imported")
        }

        #expect(cache.manifestCacheCount == 3, "All 3 manifests should be cached")
        for directory in libDirs {
            let metadataPath = URL(fileURLWithPath: directory).resolvingSymlinksInPath().standardizedFileURL
                .appendingPathComponent("metadata.bin").path
            #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath)?.entries.count == 1)
        }
        // All functions share F0<I>, so only 1 distinct signature
        #expect(cache.signatureCacheCount == 1, "All functions share same signature")
    }

    /// B6: Cached results produce semantically identical TypeIDs as non-cached
    @Test func testCachedTypeIDsMatchNonCachedTypeIDs() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "TypeIDCheck",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "tid.fn1", arity: 1, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "tid.fn2", arity: 1, typeSignature: "F1<I,I>"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        // Load WITHOUT cache
        var noCacheFn1ParamType: TypeKind?
        var noCacheFn1ReturnType: TypeKind?
        var noCacheFn2ParamType: TypeKind?
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "NoCacheTypeID", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns
            )
            let fn1 = symbols.lookupAll(fqName: ["tid", "fn1"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first
            let fn2 = symbols.lookupAll(fqName: ["tid", "fn2"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first
            if let fn1ID = fn1?.id, let sig = symbols.functionSignature(for: fn1ID) {
                noCacheFn1ParamType = types.kind(of: sig.parameterTypes[0])
                noCacheFn1ReturnType = types.kind(of: sig.returnType)
            }
            if let fn2ID = fn2?.id, let sig = symbols.functionSignature(for: fn2ID) {
                noCacheFn2ParamType = types.kind(of: sig.parameterTypes[0])
            }
        }

        // Load WITH cache
        let cache = LibraryMetadataCache()
        var cachedFn1ParamType: TypeKind?
        var cachedFn1ReturnType: TypeKind?
        var cachedFn2ParamType: TypeKind?
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "CachedTypeID", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )
            let fn1 = symbols.lookupAll(fqName: ["tid", "fn1"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first
            let fn2 = symbols.lookupAll(fqName: ["tid", "fn2"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first
            if let fn1ID = fn1?.id, let sig = symbols.functionSignature(for: fn1ID) {
                cachedFn1ParamType = types.kind(of: sig.parameterTypes[0])
                cachedFn1ReturnType = types.kind(of: sig.returnType)
            }
            if let fn2ID = fn2?.id, let sig = symbols.functionSignature(for: fn2ID) {
                cachedFn2ParamType = types.kind(of: sig.parameterTypes[0])
            }
        }

        // Compare TypeKinds (not raw TypeID values, since those are per-TypeSystem)
        #expect(noCacheFn1ParamType == cachedFn1ParamType, "fn1 param type should match")
        #expect(noCacheFn1ReturnType == cachedFn1ReturnType, "fn1 return type should match")
        #expect(noCacheFn2ParamType == cachedFn2ParamType, "fn2 param type should match")
        #expect(noCacheFn1ParamType == .primitive(.int, .nonNull))
    }

    /// B7: Suspend functions work with cache
    @Test func testSuspendFunctionSignatureCachedCorrectly() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "SuspendTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "susp.fetch", arity: 1, isSuspend: true, typeSignature: "SF1<I,I>"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "susp.process", arity: 1, typeSignature: "F1<I,I>"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "SuspendApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            let fetchSym = symbols.lookupAll(fqName: ["susp", "fetch"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .function }
            let processSym = symbols.lookupAll(fqName: ["susp", "process"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .function }
            #expect(fetchSym != nil)
            #expect(processSym != nil)
            let fetchIsSuspend = fetchSym!.flags.contains(.suspendFunction)
            #expect(fetchIsSuspend, "fetch should be marked suspend")
            let processIsSuspend = processSym!.flags.contains(.suspendFunction)
            #expect(!processIsSuspend, "process should NOT be marked suspend")

            // Verify suspend function signature
            if let fetchID = fetchSym?.id {
                let sig = symbols.functionSignature(for: fetchID)
                #expect(sig != nil)
                #expect(sig!.isSuspend)
            }
            if let processID = processSym?.id {
                #expect(symbols.functionSignature(for: processID)?.isSuspend == false)
            }

            // SF1<I,I> and F1<I,I> should be two distinct signatures
            #expect(cache.signatureCacheCount == 2, "Suspend and non-suspend signatures should be distinct")
        }
    }

    /// B8: Nullable type signatures cached correctly
    @Test func testNullableTypeSignatureCachedCorrectly() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "NullableTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .property, mangledName: "_", fqName: "nullable.x", typeSignature: "Q<I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "nullable.y", typeSignature: "I"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "NullableApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let interner = StringInterner()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            let xSym = symbols.lookupAll(fqName: ["nullable", "x"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .property }
            let ySym = symbols.lookupAll(fqName: ["nullable", "y"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .property }
            #expect(xSym != nil)
            #expect(ySym != nil)

            if let xID = xSym?.id, let xType = symbols.propertyType(for: xID) {
                #expect(types.kind(of: xType) == .primitive(.int, .nullable), "Q<I> should be nullable Int")
            }
            if let yID = ySym?.id, let yType = symbols.propertyType(for: yID) {
                #expect(types.kind(of: yType) == .primitive(.int, .nonNull), "I should be non-null Int")
            }

            // Q<I> and I should be two distinct signatures
            #expect(cache.signatureCacheCount == 2, "Q<I> and I should be distinct cache entries")
        }
    }

    @Test func testLibraryMetadataCacheReusesManifestAndMetadataOnSecondLoad() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "sourceVarargStorageABI": "array-v1",
          "moduleName": "CacheTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "cachetest.add", arity: 2, typeSignature: "F2<I,I,I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "cachetest.version", typeSignature: "I"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()
        let metadataPath = libDir.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent("metadata.bin").path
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
            #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath)?.entries.count == 2, "Compact index should be cached after first load")

            let addSymbol = symbols1.lookupAll(fqName: ["cachetest", "add"].map(sharedInterner.intern))
                .compactMap { symbols1.symbol($0) }
                .first { symbol in symbol.kind == .function }
            #expect(addSymbol != nil, "Function 'add' should be imported")
            let add = try #require(addSymbol?.id)
            #expect(symbols1.functionSignature(for: add) != nil)
            let version = try #require(symbols1.lookup(fqName: ["cachetest", "version"].map(sharedInterner.intern)))
            #expect(symbols1.propertyType(for: version) != nil)
            #expect(cache.signatureCacheCount > 0, "Demanded signatures should be cached after first load")
        }

        let manifestCountAfterFirst = cache.manifestCacheCount
        let indexedAfterFirst = try #require(cache.cachedIndexedMetadataFile(metadataPath: metadataPath))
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
            #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath) === indexedAfterFirst, "Compact index should be reused on second load")

            let addSymbol = symbols2.lookupAll(fqName: ["cachetest", "add"].map(sharedInterner.intern))
                .compactMap { symbols2.symbol($0) }
                .first { symbol in symbol.kind == .function }
            #expect(addSymbol != nil, "Function 'add' should be imported from cache")
            let add = try #require(addSymbol?.id)
            #expect(symbols2.functionSignature(for: add) != nil)
            let version = try #require(symbols2.lookup(fqName: ["cachetest", "version"].map(sharedInterner.intern)))
            #expect(symbols2.propertyType(for: version) != nil)
            #expect(cache.signatureCacheCount == signatureCountAfterFirst, "Demanded signature cache should have the same entries after second load")
        }
    }
}

extension LibraryMetadataManifestValidationTests {
    @Test
    func wasmStdlibManifestAllowsEmptyObjectsList() throws {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory
            .appendingPathComponent("wasm-stdlib-manifest-\(UUID().uuidString).kklib", isDirectory: true)
        defer { try? fm.removeItem(at: directory) }
        try fm.createDirectory(at: directory.appendingPathComponent("inline-kir"), withIntermediateDirectories: true)
        for path in ["metadata.bin", "bundled-members.bin"] {
            try Data().write(to: directory.appendingPathComponent(path))
        }
        let target = TargetTriple.wasmWASI
        let manifest: [String: Any] = [
            "formatVersion": 2,
            "sourceVarargStorageABI": "array-v1",
            "moduleName": "KSwiftKStdlib",
            "libraryKind": "stdlib",
            "stdlibManifestHash": BundledStdlib.manifestHash(forWasmTarget: true),
            "kotlinLanguageVersion": "2.4.20",
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "compilerVersion": "0.1.0",
            "metadata": "metadata.bin",
            "inlineKIRDir": "inline-kir",
            "objects": [],
            "bundledMemberIndex": "bundled-members.bin",
            "precomputedSyntheticStubs": true,
            "precomputedReflectionRecords": true,
        ]
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: directory.appendingPathComponent("manifest.json"))

        let diagnostics = DiagnosticEngine()
        let info = DataFlowSemaPhase().resolveLibraryManifestInfo(
            libraryDir: directory.path,
            currentTarget: target,
            diagnostics: diagnostics,
            isStdlibArtifact: true
        )
        #expect(info.isValid)
        #expect(info.hasPrecomputedReflectionRecords)
        #expect(!diagnostics.hasError)
    }
}
#endif
