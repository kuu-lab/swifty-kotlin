#if canImport(Testing) && canImport(Darwin)
@testable import CompilerBackend
@testable import TestStdlibCache
import Foundation
import Testing

@Suite
struct TestStdlibCacheLinkedObjectTests {
    private struct Product {
        static let core = "CompilerCore-t.build/Objects-normal/arm64/Core.o"
        static let backend = "CompilerBackend-t.build/Objects-normal/arm64/Backend.o"
        static let test = "CompilerBackendTests-p.build/Objects-normal/arm64/Case.o"

        let root: URL
        var image: URL { root.appendingPathComponent("Products/CompilerBackendTests") }

        init() throws {
            root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try write(Self.core, "core-v1")
            try write(Self.backend, "backend-v1")
            try write(Self.test, "test-v1")
        }

        func path(_ object: String) -> String {
            root.appendingPathComponent(object).path
        }

        func write(_ object: String, _ contents: String) throws {
            let url = root.appendingPathComponent(object)
            try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(contents.utf8).write(to: url)
        }

        func setModified(_ url: String, secondsFromNow: TimeInterval) throws {
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(secondsFromNow)], ofItemAtPath: url
            )
        }

        @discardableResult
        func link(_ objects: [String] = [Product.core, Product.backend, Product.test], build: UInt8 = 1) throws -> Data {
            let uuid = Data(repeating: build, count: 16)
            try FileManager.default.createDirectory(at: image.deletingLastPathComponent(), withIntermediateDirectories: true)
            try machO(uuid: uuid, objects: objects.map(path)).write(to: image)
            try setModified(image.path, secondsFromNow: 10)
            return uuid
        }

        private func machO(uuid: Data, objects: [String]) -> Data {
            var strings = Data([0])
            var symbols = Data()
            for object in objects {
                symbols.append(word(strings.count))
                symbols.append(contentsOf: [0x66, 0, 0, 0])
                symbols.append(Data(count: 8))
                strings.append(contentsOf: object.utf8)
                strings.append(0)
            }
            let symbolOffset = 32 + 24 + 24
            var data = Data()
            for value in [0xFEED_FACF, 0, 0, 0, 2, 48, 0, 0, 0x1B, 24] {
                data.append(word(value))
            }
            data.append(uuid)
            for value in [0x2, 24, symbolOffset, objects.count, symbolOffset + symbols.count, strings.count] {
                data.append(word(value))
            }
            data.append(symbols)
            data.append(strings)
            return data
        }

        private func word(_ value: Int) -> Data {
            withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) }
        }
    }

    private func withProduct(_ body: (Product) throws -> Void) throws {
        let product = try Product()
        defer { try? FileManager.default.removeItem(at: product.root) }
        try body(product)
    }

    private func cacheKey(_ product: Product, uuid: Data) throws -> String {
        let result = TestStdlibCache.compilerFingerprint(imageURL: product.image, loadedUUID: uuid, context: "test")
        #expect(result.keyedOn == "compiler objects")
        return try TestStdlibCache.contentKey(manifestHash: "manifest", compilerFingerprint: result.fingerprint)
    }

    private func fingerprint(_ product: Product, uuid: Data) throws -> String {
        try LinkedObjectFingerprint.fingerprint(imageURL: product.image, loadedUUID: uuid)
    }

    @Test
    func changedTestObjectReusesTheArtifact() throws {
        try withProduct { product in
            let cache = product.root.appendingPathComponent("cache")
            var builds = 0
            func resolve(_ key: String) throws -> String {
                try TestStdlibCache.resolveOrBuildArtifact(buildDirectory: cache, contentKey: key) { base in
                    builds += 1
                    let path = base + ".kklib"
                    try FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
                    return path
                }
            }
            let first = try cacheKey(product, uuid: product.link(build: 1))
            let artifact = try resolve(first)
            try product.write(Product.test, "test-v2")
            let second = try cacheKey(product, uuid: product.link(build: 2))
            #expect(first == second)
            #expect(try resolve(second) == artifact)
            #expect(builds == 1)
        }
    }

    @Test
    func changedCompilerObjectChangesTheFingerprint() throws {
        try withProduct { product in
            let first = try cacheKey(product, uuid: product.link(build: 1))
            try product.write(Product.core, "core-v2")
            let second = try cacheKey(product, uuid: product.link(build: 2))
            #expect(first != second)
        }
    }

    @Test
    func jvmABIObjectsParticipateInCompilerFingerprint() throws {
        try withProduct { product in
            let abi = "CompilerJVMABI-t.build/Objects-normal/arm64/Metadata.o"
            let objects = [Product.core, Product.backend, abi, Product.test]
            try product.write(abi, "abi-v1")
            let first = try cacheKey(product, uuid: product.link(objects, build: 1))
            try product.write(Product.test, "test-v2")
            let second = try cacheKey(product, uuid: product.link(objects, build: 2))
            #expect(first == second)
            try product.write(abi, "abi-v2")
            let third = try cacheKey(product, uuid: product.link(objects, build: 3))
            #expect(second != third)
            let missingABI = try product.link(build: 4)
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: missingABI) }
        }
    }

    @Test
    func changedCompilerObjectMissingFromTheDebugMapChangesTheKey() throws {
        try withProduct { product in
            let unlisted = "CompilerCore-t.build/Objects-normal/arm64/Aliases.o"
            try product.write(unlisted, "aliases-v1")
            let first = try cacheKey(product, uuid: product.link(build: 1))
            try product.write(unlisted, "aliases-v2")
            let second = try cacheKey(product, uuid: product.link(build: 2))
            #expect(first != second)
        }
    }

    @Test
    func compilerModuleWithNoObjectInTheDebugMapIsUnavailable() throws {
        try withProduct { product in
            try product.write("CSHA256-t.build/Objects-normal/arm64/sha.o", "sha")
            let uuid = try product.link()
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: uuid) }
        }
    }

    @Test
    func missingCompilerObjectIsUnavailable() throws {
        try withProduct { product in
            let uuid = try product.link()
            try FileManager.default.removeItem(atPath: product.path(Product.core))
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: uuid) }
        }
    }

    @Test
    func compilerObjectReplacedByAnOlderOneIsUnavailable() throws {
        try withProduct { product in
            let uuid = try product.link()
            try product.setModified(product.image.path, secondsFromNow: 0)
            Thread.sleep(forTimeInterval: 0.05)
            try product.write(Product.core, "core-older")
            try product.setModified(product.path(Product.core), secondsFromNow: -200)
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: uuid) }
        }
    }

    @Test
    func unknownOrMissingModulesAreUnavailable() throws {
        try withProduct { product in
            let unknown = "Surprise-t.build/Objects-normal/arm64/Surprise.o"
            try product.write(unknown, "surprise")
            var uuid = try product.link([Product.core, Product.backend, unknown])
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: uuid) }
            uuid = try product.link([Product.backend, Product.test])
            #expect(throws: LinkedObjectsUnavailable.self) { try fingerprint(product, uuid: uuid) }
        }
    }

    @Test
    func imageThatIsNotTheRunningOneIsUnavailable() throws {
        try withProduct { product in
            try product.link(build: 1)
            #expect(throws: LinkedObjectsUnavailable.self) {
                try fingerprint(product, uuid: Data(repeating: 2, count: 16))
            }
        }
    }

    @Test
    func unreadableDebugMapFallsBackToTheWholeImage() throws {
        try withProduct { product in
            try product.link()
            try Data("not a Mach-O image".utf8).write(to: product.image)
            let result = TestStdlibCache.compilerFingerprint(imageURL: product.image, loadedUUID: nil, context: "test")
            #expect(result.fingerprint == TestStdlibCache.fullImageFingerprint(imageURL: product.image, context: "test"))
            #expect(result.keyedOn.contains("no readable debug map"))
        }
    }

    @Test
    func leanParserLibraryChangesTheFingerprint() throws {
        try withProduct { product in
            let library = "liblean_parser.dylib"
            let directories = [product.root.appendingPathComponent("sibling"), product.root]
            #expect(TestStdlibCache.leanParserFingerprint(resourceDirectories: []) == nil)
            #expect(TestStdlibCache.leanParserFingerprint(resourceDirectories: [product.root]) == nil)
            try product.write(library, "parser-v1")
            try product.write("sibling/" + library, "parser-v1")
            let first = TestStdlibCache.leanParserFingerprint(resourceDirectories: directories)
            try product.write("sibling/" + library, "parser-v2")
            let second = TestStdlibCache.leanParserFingerprint(resourceDirectories: directories)
            #expect(first != nil)
            #expect(first != second)
        }
    }

    @Test
    func thisTestProductCanLocateItsLeanParserLibrary() {
        let directories = TestStdlibCache.leanParserResourceDirectories()
        #expect(TestStdlibCache.leanParserFingerprint(resourceDirectories: directories) != nil)
    }

    @Test
    func everyModuleLinkedIntoThisTestProductIsClassified() throws {
        let image = try #require(TestStdlibCache.currentCompilerImageURL())
        let data = try Data(contentsOf: image, options: .mappedIfSafe)
        let result = data.withUnsafeBytes { LinkedObjectFingerprint.parse($0, readsDebugMap: true) }
        let parsed = try #require(result)
        #expect(parsed.uuid == TestStdlibCache.loadedImageUUID())
        let modules = Set(parsed.objectPaths.compactMap(LinkedObjectFingerprint.module(ofObject:)))
        #expect(LinkedObjectFingerprint.requiredModules.isSubset(of: modules))
        let known = LinkedObjectFingerprint.compilerModules.union(LinkedObjectFingerprint.unaffectingModules)
        #expect(modules.subtracting(known) == [])
    }
}
#endif
