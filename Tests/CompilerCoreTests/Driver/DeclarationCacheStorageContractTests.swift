@testable import CompilerCore
import Foundation
import Testing

@Suite
struct ContentAddressedEntryHeaderTests {
    enum Fixture: String, CaseIterable {
        case valid, emptyPayload, missing, wrongMagic, truncatedMagic, truncatedDigest, truncatedSeparator
        case uppercaseHex, invalidUTF8, missingMagicNewline, missingDigestNewline, extraDigestByte, tamperedPayload

        var payload: Data {
            self == .emptyPayload ? Data() : Data([0x00, 0xFF, 0x0A, 0x61])
        }

        var expected: Data? {
            switch self {
            case .valid, .emptyPayload: payload
            default: nil
            }
        }

        func entry(from original: Data) -> Data? {
            var entry = original
            switch self {
            case .valid, .emptyPayload: break
            case .missing: return nil
            case .wrongMagic: entry[0] ^= 1
            case .truncatedMagic: return Data(entry.prefix(8))
            case .truncatedDigest: return Data(entry.prefix(72))
            case .truncatedSeparator: return Data(entry.prefix(73))
            case .uppercaseHex:
                let uppercase = String(decoding: entry[9 ..< 73], as: UTF8.self).uppercased()
                entry.replaceSubrange(9 ..< 73, with: uppercase.utf8)
            case .invalidUTF8: entry[9] = 0xFF
            case .missingMagicNewline: entry.remove(at: 8)
            case .missingDigestNewline: entry.remove(at: 73)
            case .extraDigestByte: entry.insert(0x30, at: 73)
            case .tamperedPayload: entry[74] ^= 1
            }
            return entry
        }
    }

    @Test(arguments: Fixture.allCases)
    func preservesEntryBytesAndLoadStatistics(_ fixture: Fixture) throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = ContentAddressedStore(rootPath: root.path)
        let key = String(repeating: "a", count: 64)
        let storedEntry = root.appendingPathComponent("aa").appendingPathComponent(key)
        let expectedEntry = Data("KSWKCAS1\n\(FileFingerprint.sha256Hex(fixture.payload))\n".utf8) + fixture.payload

        #expect(store.store(key: key, payload: fixture.payload))
        #expect(try Data(contentsOf: storedEntry) == expectedEntry)

        let entry = fixture.entry(from: expectedEntry)
        if let entry {
            try entry.write(to: storedEntry)
        } else {
            try FileManager.default.removeItem(at: storedEntry)
        }

        let expectedPayload = fixture.expected
        #expect(store.load(key: key) == expectedPayload)
        #expect(store.statistics == .init(
            hits: expectedPayload == nil ? 0 : 1,
            misses: expectedPayload == nil ? 1 : 0,
            corrupted: entry != nil && expectedPayload == nil ? 1 : 0,
            stores: 1
        ))
        #expect(store.contains(key: key) == (expectedPayload != nil))
    }
}

#if canImport(Testing)
@Suite
struct DeclarationCompileCacheTests {
    private func unit(_ id: String, sig: String = "s", body: String = "b", refs: Set<String> = []) -> DeclarationUnit {
        DeclarationUnit(id: id, signatureHash: sig, bodyHash: body, references: refs)
    }

    private func graph(_ units: DeclarationUnit...) -> DeclarationDependencyGraph {
        DeclarationDependencyGraph(units: units)
    }

    private func tempRoot() -> String {
        NSTemporaryDirectory() + "kswk-cas-\(UUID().uuidString)"
    }

    // MARK: - Invalidation minimality

    @Test
    func bodyOnlyChangeInvalidatesOnlyThatDeclaration() {
        let old = graph(unit("a", refs: ["b"]), unit("b"), unit("c", refs: ["a"]))
        let new = graph(unit("a", refs: ["b"]), unit("b", body: "b2"), unit("c", refs: ["a"]))
        #expect(new.invalidated(since: old) == ["b"])
    }

    @Test
    func signatureChangeInvalidatesDirectDependentsOnly() {
        let old = graph(unit("a", refs: ["b"]), unit("b"), unit("c", refs: ["a"]))
        let new = graph(unit("a", refs: ["b"]), unit("b", sig: "s2"), unit("c", refs: ["a"]))
        #expect(new.invalidated(since: old) == ["a", "b"])
    }

    @Test
    func signatureChangePropagatesTransitivelyOnlyWhenDependentSignatureChanges() {
        let old = graph(unit("a", refs: ["b"]), unit("b"), unit("c", refs: ["a"]))
        let new = graph(unit("a", sig: "s2", refs: ["b"]), unit("b", sig: "s2"), unit("c", refs: ["a"]))
        #expect(new.invalidated(since: old) == ["a", "b", "c"])
    }

    @Test
    func addedDeclarationIsInvalidatedAndRemovalInvalidatesFormerCallers() {
        let old = graph(unit("a", refs: ["b"]), unit("b"))
        let added = graph(unit("a", refs: ["b"]), unit("b"), unit("z"))
        #expect(added.invalidated(since: old) == ["z"])
        let removed = graph(unit("a", refs: ["b"]))
        #expect(removed.invalidated(since: old) == ["a"])
    }

    @Test
    func unchangedGraphInvalidatesNothing() {
        let g = graph(unit("a", refs: ["b"]), unit("b"))
        #expect(g.invalidated(since: g).isEmpty)
    }

    // MARK: - Cache keys

    @Test
    func cacheKeyIgnoresBodiesOfReferencesButTracksTheirSignatures() {
        let base = graph(unit("a", refs: ["b"]), unit("b"))
        let bodyEdited = graph(unit("a", refs: ["b"]), unit("b", body: "b2"))
        let sigEdited = graph(unit("a", refs: ["b"]), unit("b", sig: "s2"))
        let key = base.cacheKey(for: "a", environment: "env")
        #expect(key == bodyEdited.cacheKey(for: "a", environment: "env"))
        #expect(key != sigEdited.cacheKey(for: "a", environment: "env"))
        #expect(key != base.cacheKey(for: "a", environment: "env2"))
        #expect(base.cacheKey(for: "missing", environment: "env") == nil)
    }

    @Test
    func makeKeyIsLengthPrefixed() {
        #expect(ContentAddressedStore.makeKey(parts: ["ab", "c"]) != ContentAddressedStore.makeKey(parts: ["a", "bc"]))
    }

    // MARK: - Store safety

    @Test
    func storeRoundTripsAndCountsStatistics() {
        let store = ContentAddressedStore(rootPath: tempRoot())
        let key = ContentAddressedStore.makeKey(parts: ["x"])
        #expect(store.load(key: key) == nil)
        #expect(store.store(key: key, payload: Data("obj".utf8)))
        #expect(store.contains(key: key))
        #expect(store.load(key: key) == Data("obj".utf8))
        #expect(store.statistics == .init(hits: 1, misses: 1, corrupted: 0, stores: 1))
    }

    @Test
    func corruptedEntryIsAMissAndIsRemoved() throws {
        let root = tempRoot()
        let store = ContentAddressedStore(rootPath: root)
        let key = ContentAddressedStore.makeKey(parts: ["y"])
        #expect(store.store(key: key, payload: Data("payload".utf8)))
        let path = "\(root)/\(key.prefix(2))/\(key)"
        var bytes = try Data(contentsOf: URL(fileURLWithPath: path))
        bytes[bytes.count - 1] ^= 0xFF
        try bytes.write(to: URL(fileURLWithPath: path))
        #expect(store.load(key: key) == nil)
        #expect(!store.contains(key: key))
        #expect(store.statistics.corrupted == 1)
        // Truncated entries are also rejected.
        #expect(store.store(key: key, payload: Data("payload".utf8)))
        try Data("KSW".utf8).write(to: URL(fileURLWithPath: path))
        #expect(store.load(key: key) == nil)
    }

    @Test
    func invalidKeysAreRejected() {
        let store = ContentAddressedStore(rootPath: tempRoot())
        #expect(!store.store(key: "../../etc/passwd", payload: Data()))
        #expect(store.load(key: "ABC") == nil)
    }

    @Test
    func symlinkedRootIsUntrusted() throws {
        let real = tempRoot()
        try FileManager.default.createDirectory(atPath: real, withIntermediateDirectories: true)
        let link = tempRoot()
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: real)
        let store = ContentAddressedStore(rootPath: link)
        #expect(!store.store(key: ContentAddressedStore.makeKey(parts: ["z"]), payload: Data("p".utf8)))
    }

    @Test
    func leafDeclarationHasStableCacheKey() {
        let graph = DeclarationDependencyGraph(units: [unit("main")])
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "2de56aed55d4588a9f30d1a4068e1d1f1204f181048fe45707e7f3b22b0c1bda")
    }

    @Test
    func dependencyOrderAndExternalMarker() {
        let a = DeclarationUnit(id: "A", signatureHash: "x", bodyHash: "ignored", references: [])
        let z = DeclarationUnit(id: "z", signatureHash: "", bodyHash: "ignored", references: [])
        let first = DeclarationDependencyGraph(units: [unit("main", refs: ["z", "A", "abc"]), a, z])
        let second = DeclarationDependencyGraph(units: [z, a, unit("main", refs: ["abc", "A", "z"])])
        let expected = "230a5e30cdf12688a1f03092ba54ccb2e5fcf436460e59689adcc41085a37602"
        #expect(first.cacheKey(for: "main", environment: "dev") == expected)
        #expect(second.cacheKey(for: "main", environment: "dev") == expected)
    }

    @Test
    func longKeyMaterialCrossesPackedInputCapacity() {
        let hash = String(repeating: "f", count: 64)
        let graph = DeclarationDependencyGraph(units: [
            unit("main", refs: ["dep"]), DeclarationUnit(id: "dep", signatureHash: hash, bodyHash: "", references: []),
        ])
        let environment = String(repeating: "環", count: 256)
        let key = graph.cacheKey(for: "main", environment: environment)
        #expect(key == ContentAddressedStore.makeKey(parts: ["decl-v1", environment, "main", "s", "b", "dep=\(hash)"]))
    }

    @Test
    func largeExternalSetHasEnoughOutputSpace() {
        let names = Set((0 ..< 1024).map { "dep\($0)" })
        let graph = DeclarationDependencyGraph(units: [unit("main", refs: names)])
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "1a2e883b9af4a7d9c19208f5a04a6f2958084da1039869da2e3b2330c6a17726")
    }

    @Test
    func swiftOrderingWithOriginalReferenceSpelling() {
        // Swift compares decomposed é after z and resolves it to composed é,
        // but the key includes the three bytes of the original reference.
        let accent = DeclarationUnit(id: "é", signatureHash: "x", bodyHash: "ignored", references: [])
        let graph = DeclarationDependencyGraph(units: [accent, unit("main", refs: ["e\u{301}", "z"])])
        #expect(graph.cacheKey(for: "main", environment: "dev") ==
            "9be8b3334c6d8874b694e3b73db66767465b102f43a0458fa73abde9b13e9e63")
    }
}
#endif

#if canImport(Testing)
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif
@testable import CompilerTestSupport

@Suite
struct IncrementalCacheDescriptorLeakTests {
    @Test
    func testLoadingCachedStateClosesCacheDirectoryDescriptors() throws {
        let root = NSTemporaryDirectory() + "IncrementalCacheDescriptorLeak_\(UUID().uuidString)"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createDirectory(atPath: root, withIntermediateDirectories: true)
        let cachePath = root + "/cache"
        let sourceFile = root + "/main.kt"
        try "fun main() {}".write(toFile: sourceFile, atomically: true, encoding: .utf8)
        let options = CompilerOptions(
            moduleName: "M",
            inputs: [sourceFile],
            outputPath: root + "/out",
            emit: .executable,
            target: TargetTriple.hostDefault(),
            includeStdlib: false
        )

        let writer = IncrementalCompilationCache(cachePath: cachePath)
        writer.computeCurrentFingerprints(for: [sourceFile])
        writer.saveState(
            dependencyGraph: DependencyGraph(),
            options: options,
            frontendState: IncrementalFrontendState(
                buildConfigurationHash: writer.buildConfigurationHash(for: options),
                internerValues: [],
                files: [],
                arenaSnapshot: ASTArena().snapshot(),
                activeDeclsByFileRawID: [:],
                tokenCountsByFileRawID: [:],
                declarationCount: 0,
                tokenCount: 0
            )
        )

        let reader = IncrementalCompilationCache(cachePath: cachePath)
        reader.loadPreviousState()
        try #require(reader.hasPreviousCache)
        try #require(reader.loadFrontendState(for: options) != nil)

        #expect(openDescriptorCount(referringTo: cachePath) == 0)
    }

    private func openDescriptorCount(referringTo path: String) -> Int {
        var target = stat()
        guard stat(path, &target) == 0 else { return 0 }
        #if canImport(Darwin)
        let descriptorDirectory = "/dev/fd"
        #else
        let descriptorDirectory = "/proc/self/fd"
        #endif
        let descriptors = (try? FileManager.default.contentsOfDirectory(atPath: descriptorDirectory)) ?? []
        return descriptors.compactMap { Int32($0) }.filter { descriptor in
            var info = stat()
            return fstat(descriptor, &info) == 0
                && info.st_dev == target.st_dev
                && info.st_ino == target.st_ino
        }.count
    }
}
#endif
