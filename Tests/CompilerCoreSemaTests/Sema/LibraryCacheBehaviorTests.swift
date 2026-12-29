#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

extension LibraryMetadataCacheBehaviorTests {
    @Test func testLoadImportedSymbolsWithNilCacheMatchesWithoutCache() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "moduleName": "NilCacheTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "nilcache.add", arity: 2, typeSignature: "F2<I,I,I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "nilcache.version", typeSignature: "I"),
            MetadataRecord(kind: .function, mangledName: "_", fqName: "nilcache.noop", typeSignature: "F0<U>"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let sharedInterner = StringInterner()

        // Share the interner so FQName identities can be compared across both loads.
        var symbolFQNames1: [[InternedString]] = []
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "NoCacheApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: sharedInterner,
                importedInlineFunctions: inlineFns
                // cache: nil (default)
            )
            for name in ["add", "version", "noop"] {
                _ = symbols.lookupAll(fqName: ["nilcache", name].map(sharedInterner.intern))
            }
            symbolFQNames1 = symbols.allSymbols()
                .filter { $0.flags.contains(.synthetic) }
                .map(\.fqName)
                .sorted { $0.map(\.rawValue).lexicographicallyPrecedes($1.map(\.rawValue)) }
        }

        // Load with explicit nil cache
        var symbolFQNames2: [[InternedString]] = []
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "NilCacheApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: sharedInterner,
                importedInlineFunctions: inlineFns,
                cache: nil
            )
            for name in ["add", "version", "noop"] {
                _ = symbols.lookupAll(fqName: ["nilcache", name].map(sharedInterner.intern))
            }
            symbolFQNames2 = symbols.allSymbols()
                .filter { $0.flags.contains(.synthetic) }
                .map(\.fqName)
                .sorted { $0.map(\.rawValue).lexicographicallyPrecedes($1.map(\.rawValue)) }
        }

        #expect(symbolFQNames1 == symbolFQNames2, "cache=nil should produce identical symbols as no cache parameter")
        let hasAdd = symbolFQNames1.contains(["nilcache", "add"].map(sharedInterner.intern))
        #expect(hasAdd, "Should contain function 'add'")
        let hasVersion = symbolFQNames1.contains(["nilcache", "version"].map(sharedInterner.intern))
        #expect(hasVersion, "Should contain property 'version'")
        let hasNoop = symbolFQNames1.contains(["nilcache", "noop"].map(sharedInterner.intern))
        #expect(hasNoop, "Should contain function 'noop'")
    }

    /// B2: cache provided → correct symbols on first load + correct cache population
    @Test func testCachePopulatedCorrectlyOnFirstLoad() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "moduleName": "PopulateTest",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "pop.calc", arity: 1, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "pop.val", typeSignature: "I"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()
        #expect(cache.manifestCacheCount == 0, "Cache should start empty")
        #expect(cache.metadataCacheCount == 0)
        let metadataPath = libDir.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent("metadata.bin").path
        #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath) == nil)
        #expect(cache.signatureCacheCount == 0)

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "PopApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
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

            // Verify symbols
            let calcSymbol = symbols.lookupAll(fqName: ["pop", "calc"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .function }
            #expect(calcSymbol != nil, "Function 'calc' should be imported")
            let valSymbol = symbols.lookupAll(fqName: ["pop", "val"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .property }
            #expect(valSymbol != nil, "Property 'val' should be imported")

            // Verify function signature is correct
            if let calcID = calcSymbol?.id {
                let sig = symbols.functionSignature(for: calcID)
                #expect(sig != nil)
                #expect(sig?.parameterTypes.count == 1)
                #expect(types.kind(of: sig!.parameterTypes[0]) == .primitive(.int, .nonNull))
                #expect(types.kind(of: sig!.returnType) == .primitive(.int, .nonNull))
            }

            // Verify property type is correct
            if let valID = valSymbol?.id {
                let propType = symbols.propertyType(for: valID)
                #expect(propType != nil)
                #expect(types.kind(of: propType!) == .primitive(.int, .nonNull))
            }
        }

        // Verify cache was populated
        #expect(cache.manifestCacheCount == 1, "Should have cached 1 manifest")
        #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath)?.metadataVersion == 3, "Should have cached the compact index")
        #expect(cache.signatureCacheCount > 0, "Should have cached signatures")
    }

    /// B3: Properties and typeAliases also cache correctly (not just functions)
    @Test func testCacheWorksForPropertyAndTypeAliasSignatures() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        let manifest = """
        {
          "formatVersion": 2,
          "moduleName": "MixedKinds",
          "metadata": "metadata.bin"
        }
        """
        let metadata = MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "mixed.fn", arity: 1, typeSignature: "F1<I,I>"),
            MetadataRecord(kind: .property, mangledName: "_", fqName: "mixed.prop", typeSignature: "I"),
            MetadataRecord(kind: .typeAlias, mangledName: "_", fqName: "mixed.MyInt", typeSignature: "I"),
        ])
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try metadata.write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()

        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "MixedApp", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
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

            let fnSym = symbols.lookupAll(fqName: ["mixed", "fn"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .function }
            let propSym = symbols.lookupAll(fqName: ["mixed", "prop"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .property }
            let taSym = symbols.lookupAll(fqName: ["mixed", "MyInt"].map(interner.intern))
                .compactMap { symbols.symbol($0) }
                .first { $0.kind == .typeAlias }
            #expect(fnSym != nil, "Function should be imported")
            #expect(propSym != nil, "Property should be imported")
            #expect(taSym != nil, "TypeAlias should be imported")

            // Compact bodies are lazy; demand every signature before checking cache dedup.
            let fnID = try #require(fnSym?.id)
            let propID = try #require(propSym?.id)
            let aliasID = try #require(taSym?.id)
            #expect(symbols.functionSignature(for: fnID) != nil)
            #expect(symbols.propertyType(for: propID) != nil)
            #expect(symbols.typeAliasUnderlyingType(for: aliasID) != nil)

            // The signature "I" is shared by property and typeAlias — verify dedup in cache
            // F1<I,I> is one signature, I is another (shared by prop and typeAlias)
            #expect(cache.signatureCacheCount == 2, "Should have 2 distinct signatures: F1<I,I> and I")
        }
    }

    /// B4: Invalid manifest is still cached (avoids re-reading invalid manifest)
    @Test func testInvalidManifestIsCached() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }

        // Missing formatVersion → invalid manifest
        let manifest = """
        {
          "moduleName": "BadManifest",
          "metadata": "metadata.bin"
        }
        """
        try manifest.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try MetadataEncoder().serializeCompactIndexed([
            MetadataRecord(kind: .function, mangledName: "_", fqName: "bad.fn"),
        ]).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()
        let interner = StringInterner()

        // First load
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "BadApp1", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            // No symbols should be imported from invalid manifest, even if demanded.
            #expect(symbols.lookupAll(fqName: ["bad", "fn"].map(interner.intern)).isEmpty)
            let syntheticFns = symbols.allSymbols().filter { $0.flags.contains(.synthetic) && $0.kind == .function }
            #expect(syntheticFns.count == 0, "Invalid manifest should skip library")
        }

        // The manifest should still be cached (with isValid=false)
        #expect(cache.manifestCacheCount == 1, "Invalid manifest should be cached too")
        // Metadata should NOT be cached (skipped due to invalid manifest)
        #expect(cache.metadataCacheCount == 0, "Metadata should not be cached when manifest is invalid")
        let metadataPath = libDir.resolvingSymlinksInPath().standardizedFileURL.appendingPathComponent("metadata.bin").path
        #expect(cache.cachedIndexedMetadataFile(metadataPath: metadataPath) == nil)

        // Second load should reuse cached invalid manifest (no re-read)
        try withTemporaryFile(contents: "fun main() = 0") { path in
            let ctx = makeCompilationContext(inputs: [path], moduleName: "BadApp2", emit: .kirDump, searchPaths: [libDir.path], includeStdlib: true)
            let symbols = SymbolTable()
            let types = TypeSystem()
            let diagnostics = DiagnosticEngine()
            let inlineFns = ImportedInlineFunctionStore()
            _ = DataFlowSemaPhase().loadImportedLibrarySymbols(
                options: ctx.options, symbols: symbols, types: types,
                diagnostics: diagnostics, interner: interner,
                importedInlineFunctions: inlineFns,
                cache: cache
            )

            // Still no symbols
            #expect(symbols.lookupAll(fqName: ["bad", "fn"].map(interner.intern)).isEmpty)
            let syntheticFns = symbols.allSymbols().filter { $0.flags.contains(.synthetic) && $0.kind == .function }
            #expect(syntheticFns.count == 0)
        }

        // Cache count should not have increased
        #expect(cache.manifestCacheCount == 1, "Manifest cache should have been reused")
    }

    // B5: Multiple libraries → all manifests and metadata cached correctly
}

extension LibraryMetadataCacheBehaviorTests {
    @Test
    func testManifestCacheHitOnSameKey() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let manifestJSON = """
        { "formatVersion": 2, "moduleName": "A1", "metadata": "metadata.bin" }
        """
        try manifestJSON.write(to: libDir.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)
        try MetadataEncoder().serializeCompactIndexed([]).write(to: libDir.appendingPathComponent("metadata.bin"), options: .atomic)

        let cache = LibraryMetadataCache()
        let info = DataFlowSemaPhase.LibraryManifestInfo(metadataPath: libDir.appendingPathComponent("metadata.bin").path, inlineKIRDir: nil, moduleName: "TestMod", isValid: true, formatVersion: 2)
        let target = TargetTriple.hostDefault()
        cache.cacheManifestInfo(info, libraryDir: libDir.path, target: target)

        let retrieved = cache.cachedManifestInfo(libraryDir: libDir.path, target: target)
        #expect(retrieved != nil, "Should hit cache for same libraryDir + mtime + target")
        #expect(retrieved?.metadataPath == info.metadataPath)
        #expect(retrieved?.isValid == true)
    }

    /// A2: Manifest cache miss — different libraryDir
    @Test
    func testManifestCacheMissOnDifferentLibraryDir() throws {
        let fm = FileManager.default
        let baseDir1 = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir1 = baseDir1.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir1, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir1) }
        try "{}".write(to: libDir1.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let baseDir2 = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir2 = baseDir2.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir2, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir2) }
        try "{}".write(to: libDir2.appendingPathComponent("manifest.json"), atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        let info = DataFlowSemaPhase.LibraryManifestInfo(metadataPath: "/some/path", inlineKIRDir: nil, moduleName: "TestMod", isValid: true)
        let target = TargetTriple.hostDefault()
        cache.cacheManifestInfo(info, libraryDir: libDir1.path, target: target)

        let retrieved = cache.cachedManifestInfo(libraryDir: libDir2.path, target: target)
        #expect(retrieved == nil, "Should miss cache for different libraryDir")
    }

    /// A3: Manifest cache miss — mtime changed (file modified)
    @Test
    func testManifestCacheMissOnMtimeChange() throws {
        let fm = FileManager.default
        let baseDir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let libDir = baseDir.appendingPathExtension("kklib")
        try fm.createDirectory(at: libDir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: libDir) }
        let manifestPath = libDir.appendingPathComponent("manifest.json")
        try "{}".write(to: manifestPath, atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        let info = DataFlowSemaPhase.LibraryManifestInfo(metadataPath: "/some/path", inlineKIRDir: nil, moduleName: "TestMod", isValid: true)
        let target = TargetTriple.hostDefault()
        cache.cacheManifestInfo(info, libraryDir: libDir.path, target: target)

        // Verify hit before modification
        #expect(cache.cachedManifestInfo(libraryDir: libDir.path, target: target) != nil, "Should hit before modification")

        // Explicitly set a different mtime to deterministically invalidate the cache
        // (avoids relying on filesystem mtime granularity which can be 1s on some systems)
        let futureDate = Date(timeIntervalSinceNow: 10)
        try fm.setAttributes([.modificationDate: futureDate], ofItemAtPath: manifestPath.path)

        let retrieved = cache.cachedManifestInfo(libraryDir: libDir.path, target: target)
        #expect(retrieved == nil, "Should miss cache after file modification changes mtime")
    }

    /// A4: Metadata cache hit — same interner, same path+mtime
    @Test
    func testMetadataCacheHitWithSameInterner() throws {
        let fm = FileManager.default
        let metadataPath = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin").path
        defer { try? fm.removeItem(atPath: metadataPath) }
        try "symbols=0".write(toFile: metadataPath, atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        let interner = StringInterner()
        let record = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
            kind: .function, mangledName: "", fqName: [interner.intern("test")],
            arity: 0, isSuspend: false, isInline: false,
            valueParameterIsVararg: [], valueParameterHasDefaultValues: [],
            typeSignature: nil, defaultStubExternalLinkName: nil,
            externalLinkName: nil, declaredFieldCount: nil, declaredInstanceSizeWords: nil,
            declaredVtableSize: nil, declaredItableSize: nil, superFQName: nil,
            fieldOffsets: [], vtableSlots: [], itableSlots: [], isDataClass: false,
            isSealedClass: false, isValueClass: false,
            isExpect: false, isActual: false,
            valueClassUnderlyingTypeSig: nil, annotations: [], sealedSubclassFQNames: [],
            propertyReceiverTypeSignature: nil, propertyGetterExternalLinkName: nil,
            abiReturnTypeSignature: nil, propertyGetterAbiReturnTypeSignature: nil,
            isMutable: false
        )
        cache.cacheMetadataRecords([record], metadataPath: metadataPath, interner: interner)

        let retrieved = cache.cachedMetadataRecords(metadataPath: metadataPath, interner: interner)
        #expect(retrieved != nil, "Should hit cache with same interner")
        #expect(retrieved?.count == 1)
    }

    /// A5: Metadata cache miss — different interner
    @Test
    func testMetadataCacheMissWithDifferentInterner() throws {
        let fm = FileManager.default
        let metadataPath = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin").path
        defer { try? fm.removeItem(atPath: metadataPath) }
        try "symbols=0".write(toFile: metadataPath, atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        let interner1 = StringInterner()
        let record = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
            kind: .function, mangledName: "", fqName: [interner1.intern("test")],
            arity: 0, isSuspend: false, isInline: false,
            valueParameterIsVararg: [], valueParameterHasDefaultValues: [],
            typeSignature: nil, defaultStubExternalLinkName: nil,
            externalLinkName: nil, declaredFieldCount: nil, declaredInstanceSizeWords: nil,
            declaredVtableSize: nil, declaredItableSize: nil, superFQName: nil,
            fieldOffsets: [], vtableSlots: [], itableSlots: [], isDataClass: false,
            isSealedClass: false, isValueClass: false,
            isExpect: false, isActual: false,
            valueClassUnderlyingTypeSig: nil, annotations: [], sealedSubclassFQNames: [],
            propertyReceiverTypeSignature: nil, propertyGetterExternalLinkName: nil,
            abiReturnTypeSignature: nil, propertyGetterAbiReturnTypeSignature: nil,
            isMutable: false
        )
        cache.cacheMetadataRecords([record], metadataPath: metadataPath, interner: interner1)

        let interner2 = StringInterner()
        let retrieved = cache.cachedMetadataRecords(metadataPath: metadataPath, interner: interner2)
        #expect(retrieved == nil, "Should miss cache with different interner instance")
    }

    /// A6: Signature cache hit — same TypeSystem + SymbolTable
    @Test
    func testSignatureCacheHitWithSameTypeSystemAndSymbolTable() throws {
        let cache = LibraryMetadataCache()
        let types = TypeSystem()
        let symbols = SymbolTable()

        let intType = types.make(.primitive(.int, .nonNull))
        cache.cacheSignature(intType, for: "I", types: types, symbols: symbols)

        let retrieved = cache.cachedSignature("I", types: types, symbols: symbols)
        #expect(retrieved != nil, "Outer optional should be non-nil (cache hit)")
        #expect(try #require(retrieved) == intType, "Should return the cached TypeID")
    }

    /// A7: Signature cache miss — different TypeSystem
    @Test
    func testSignatureCacheMissWithDifferentTypeSystem() {
        let cache = LibraryMetadataCache()
        let types1 = TypeSystem()
        let symbols = SymbolTable()

        let intType = types1.make(.primitive(.int, .nonNull))
        cache.cacheSignature(intType, for: "I", types: types1, symbols: symbols)

        let types2 = TypeSystem()
        let retrieved = cache.cachedSignature("I", types: types2, symbols: symbols)
        #expect(retrieved == nil, "Should miss cache with different TypeSystem")
    }

    /// A8: Signature cache miss — different SymbolTable
    @Test
    func testSignatureCacheMissWithDifferentSymbolTable() {
        let cache = LibraryMetadataCache()
        let types = TypeSystem()
        let symbols1 = SymbolTable()

        let intType = types.make(.primitive(.int, .nonNull))
        cache.cacheSignature(intType, for: "I", types: types, symbols: symbols1)

        let symbols2 = SymbolTable()
        let retrieved = cache.cachedSignature("I", types: types, symbols: symbols2)
        #expect(retrieved == nil, "Should miss cache with different SymbolTable")
    }

    /// A9: Signature cache correctly caches nil (failed parse)
    @Test
    func testSignatureCacheCachesNilForFailedParse() throws {
        let cache = LibraryMetadataCache()
        let types = TypeSystem()
        let symbols = SymbolTable()

        cache.cacheSignature(nil, for: "INVALID", types: types, symbols: symbols)

        let retrieved = cache.cachedSignature("INVALID", types: types, symbols: symbols)
        // Outer optional should be non-nil (cache hit), inner should be nil (cached failure)
        #expect(retrieved != nil, "Outer optional should be non-nil (cache hit for nil value)")
        #expect(try #require(retrieved) == nil, "Inner value should be nil (cached failed parse)")
        #expect(cache.signatureCacheCount == 1)
    }

    /// A10: Signature cache auto-clears on TypeSystem change
    @Test
    func testSignatureCacheAutoClearsOnTypeSystemChange() {
        let cache = LibraryMetadataCache()
        let types1 = TypeSystem()
        let symbols = SymbolTable()

        let intType1 = types1.make(.primitive(.int, .nonNull))
        cache.cacheSignature(intType1, for: "I", types: types1, symbols: symbols)
        cache.cacheSignature(intType1, for: "J", types: types1, symbols: symbols)
        #expect(cache.signatureCacheCount == 2)

        // Switch to new TypeSystem — old entries should be cleared
        let types2 = TypeSystem()
        let intType2 = types2.make(.primitive(.int, .nonNull))
        cache.cacheSignature(intType2, for: "I", types: types2, symbols: symbols)
        #expect(cache.signatureCacheCount == 1, "Old entries should have been cleared")
    }

    /// A11: Metadata cache auto-clears on interner change
    @Test
    func testMetadataCacheAutoClearsOnInternerChange() throws {
        let fm = FileManager.default
        let metadataPath = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin").path
        defer { try? fm.removeItem(atPath: metadataPath) }
        try "symbols=0".write(toFile: metadataPath, atomically: true, encoding: .utf8)

        let cache = LibraryMetadataCache()
        let interner1 = StringInterner()
        let record = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
            kind: .function, mangledName: "", fqName: [interner1.intern("test")],
            arity: 0, isSuspend: false, isInline: false,
            valueParameterIsVararg: [], valueParameterHasDefaultValues: [],
            typeSignature: nil, defaultStubExternalLinkName: nil,
            externalLinkName: nil, declaredFieldCount: nil, declaredInstanceSizeWords: nil,
            declaredVtableSize: nil, declaredItableSize: nil, superFQName: nil,
            fieldOffsets: [], vtableSlots: [], itableSlots: [], isDataClass: false,
            isSealedClass: false, isValueClass: false,
            isExpect: false, isActual: false,
            valueClassUnderlyingTypeSig: nil, annotations: [], sealedSubclassFQNames: [],
            propertyReceiverTypeSignature: nil, propertyGetterExternalLinkName: nil,
            abiReturnTypeSignature: nil, propertyGetterAbiReturnTypeSignature: nil,
            isMutable: false
        )
        cache.cacheMetadataRecords([record], metadataPath: metadataPath, interner: interner1)
        #expect(cache.metadataCacheCount == 1)

        // Switch to new interner — old entries should be cleared on next store
        let interner2 = StringInterner()
        let record2 = DataFlowSemaPhase.ImportedLibrarySymbolRecord(
            kind: .property, mangledName: "", fqName: [interner2.intern("test2")],
            arity: 0, isSuspend: false, isInline: false,
            valueParameterIsVararg: [], valueParameterHasDefaultValues: [],
            typeSignature: nil, defaultStubExternalLinkName: nil,
            externalLinkName: nil, declaredFieldCount: nil, declaredInstanceSizeWords: nil,
            declaredVtableSize: nil, declaredItableSize: nil, superFQName: nil,
            fieldOffsets: [], vtableSlots: [], itableSlots: [], isDataClass: false,
            isSealedClass: false, isValueClass: false,
            isExpect: false, isActual: false,
            valueClassUnderlyingTypeSig: nil, annotations: [], sealedSubclassFQNames: [],
            propertyReceiverTypeSignature: nil, propertyGetterExternalLinkName: nil,
            abiReturnTypeSignature: nil, propertyGetterAbiReturnTypeSignature: nil,
            isMutable: false
        )
        let otherPath = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".bin").path
        defer { try? fm.removeItem(atPath: otherPath) }
        try "symbols=0".write(toFile: otherPath, atomically: true, encoding: .utf8)
        cache.cacheMetadataRecords([record2], metadataPath: otherPath, interner: interner2)
        #expect(cache.metadataCacheCount == 1, "Old interner entries should have been cleared")
    }

    // --- B. Integration tests (loadImportedLibrarySymbols with cache) ---

    // B1: cache=nil produces identical results to without cache (no regression)
}
#endif
