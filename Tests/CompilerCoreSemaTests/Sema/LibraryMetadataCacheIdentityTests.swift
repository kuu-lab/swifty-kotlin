#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing

extension LibraryMetadataCacheBehaviorTests {
    @Test
    func manifestIdentityKeepsRawPathAndTargetComponents() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }
        let manifest = dir.appendingPathComponent("manifest.json")
        let cache = LibraryMetadataCache()
        let target = TargetTriple(arch: "a", vendor: "v", os: "o", osVersion: nil)
        let newerVersion = TargetTriple(arch: "a", vendor: "v", os: "o", osVersion: "2")
        let otherTarget = TargetTriple(arch: "a", vendor: "v", os: "p", osVersion: nil)
        let info = DataFlowSemaPhase.LibraryManifestInfo(
            metadataPath: "/unused", inlineKIRDir: nil, moduleName: "Missing", isValid: false
        )

        // A missing manifest retains the existing zero-mtime cache behavior.
        cache.cacheManifestInfo(info, libraryDir: dir.path, target: target)
        #expect(cache.cachedManifestInfo(libraryDir: dir.path, target: newerVersion)?.isValid == false)
        #expect(cache.cachedManifestInfo(libraryDir: dir.path, target: otherTarget) == nil)
        let alias = dir.path + "/."
        #expect(cache.cachedManifestInfo(libraryDir: alias, target: target) == nil)
        cache.cacheManifestInfo(info, libraryDir: alias, target: target)
        #expect(cache.manifestCacheCount == 2)

        try "{}".write(to: manifest, atomically: true, encoding: .utf8)
        try fm.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1000)], ofItemAtPath: manifest.path)
        #expect(cache.cachedManifestInfo(libraryDir: dir.path, target: target) == nil)
        #expect(cache.cachedManifestInfo(libraryDir: alias, target: target) == nil)
        cache.cacheManifestInfo(info, libraryDir: alias, target: target)
        #expect(cache.cachedManifestInfo(libraryDir: alias, target: newerVersion)?.moduleName == "Missing")
        #expect(cache.cachedManifestInfo(libraryDir: dir.path, target: target) == nil)
    }

    @Test
    func signatureIdentityDistinguishesMissFailureAndSuccessAcrossStores() {
        let cache = LibraryMetadataCache()
        let types = TypeSystem()
        let symbols = SymbolTable()
        let otherSymbols = SymbolTable()
        #expect(cache.cachedSignature("I", types: types, symbols: symbols) == nil)
        cache.cacheSignature(nil, for: "I", types: types, symbols: symbols)
        #expect(cache.cachedSignature("I", types: types, symbols: symbols) == .some(nil))
        #expect(cache.cachedSignature("I", types: types, symbols: otherSymbols) == nil)
        cache.cacheSignature(types.intType, for: "I", types: types, symbols: symbols)
        #expect(cache.cachedSignature("I", types: types, symbols: symbols) == .some(.some(types.intType)))
        cache.cacheSignature(nil, for: "I", types: types, symbols: otherSymbols)
        #expect(cache.cachedSignature("I", types: types, symbols: symbols) == nil)
        #expect(cache.cachedSignature("I", types: types, symbols: otherSymbols) == .some(nil))
    }
}
#endif
