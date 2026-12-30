@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct IncrementalMetadataArtifactTests {
    @Test(arguments: [0, 2])
    func samePathMetadataOnlyChangesInvalidateRealIncrementalConsumer(level: Int) throws {
        let optimization = try #require(OptimizationLevel(rawValue: level))
        let directory = try makeBackendTestTemporaryDirectory()
        let fm = FileManager.default
        defer { try? fm.removeItem(at: directory) }

        let producer = directory.appendingPathComponent("Producer.kt")
        try """
            package metadataIdentity
            fun valueA(): Int = 1
            fun valueB(): Int = 2
            """.write(to: producer, atomically: true, encoding: .utf8)
        let library = directory.appendingPathComponent("Producer.kklib")
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "Producer", inputs: [producer.path], outputPath: library.path,
            emit: .library, target: .hostDefault(), optLevel: optimization,
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )))
        let metadataURL = library.appendingPathComponent("metadata.bin")
        let original = try Data(contentsOf: metadataURL)
        let originalRecords = MetadataDecoder().decode(original)
        let linkA = try #require(originalRecords.first { $0.fqName == "metadataIdentity.valueA" }?.externalLinkName)
        let linkB = try #require(originalRecords.first { $0.fqName == "metadataIdentity.valueB" }?.externalLinkName)
        let bytesA = Data(linkA.utf8)
        let bytesB = Data(linkB.utf8)
        try #require(bytesA.count == bytesB.count)

        // Fix both stat identity and size, keeping the manifest and the actual
        // object(s) unchanged. The cache must depend on metadata contents.
        let mtime = Date(timeIntervalSince1970: 1_700_000_000)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: metadataURL.path)
        let originalStat = try #require(IncrementalEnvironmentFingerprint.signature(of: metadataURL.path))
        let manifestURL = library.appendingPathComponent("manifest.json")
        let manifest = try Data(contentsOf: manifestURL)
        let manifestJSON = try #require(JSONSerialization.jsonObject(with: manifest) as? [String: Any])
        let objectPaths = try #require(manifestJSON["objects"] as? [String])
        #expect(!objectPaths.isEmpty)
        let objects = try objectPaths.map { try Data(contentsOf: library.appendingPathComponent($0)) }
        #expect(objects.allSatisfy { !$0.isEmpty })

        let consumer = directory.appendingPathComponent("Consumer.kt")
        try """
            import metadataIdentity.valueA
            fun probe(): Int = valueA()
            """.write(to: consumer, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("consumer.ll")
        let cache = directory.appendingPathComponent("consumer-cache")
        // The explicit private cache path only isolates stats from other tests;
        // no incremental frontend flag is needed for a no-stdlib compilation.
        let options = CompilerOptions(
            moduleName: "Consumer", inputs: [consumer.path], outputPath: output.path,
            emit: .llvmIR, searchPaths: [library.path], target: .hostDefault(),
            optLevel: optimization, includeStdlib: false,
            incrementalCachePath: cache.path, allowDefaultStdlibLibrary: false
        )
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let firstIR = try String(contentsOf: output, encoding: .utf8)
        #expect(firstIR.contains("call i64 @\(linkA)("))
        try fm.removeItem(at: output)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        #expect(try String(contentsOf: output, encoding: .utf8) == firstIR)
        let restoredStats = try #require(JSONSerialization.jsonObject(
            with: Data(contentsOf: cache.appendingPathComponent("stats.json"))
        ) as? [String: Any])
        #expect(restoredStats["restoredOutputs"] as? Int == 1)

        // A valid metadata-only redirect to the other real implementation in
        // the same object: replace the exact link in both the compact index
        // and body. The consumer source and its selected callable are unchanged.
        var changed = original
        var position = 0
        var replacements = 0
        while let span = changed.range(of: bytesA, in: position..<changed.count) {
            changed.replaceSubrange(span, with: bytesB)
            position = span.upperBound
            replacements += 1
        }
        #expect(replacements >= 2)
        #expect(changed.count == original.count)
        #expect(MetadataDecoder().decode(changed).first { $0.fqName == "metadataIdentity.valueA" }?.externalLinkName == linkB)
        try changed.write(to: metadataURL)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: metadataURL.path)
        #expect(IncrementalEnvironmentFingerprint.signature(of: metadataURL.path) == originalStat)
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: options))
        let secondIR = try String(contentsOf: output, encoding: .utf8)
        #expect(secondIR.contains("call i64 @\(linkB)("))
        #expect(!secondIR.contains("call i64 @\(linkA)("))

        // Missing compact magic makes the now-changed real metadata invalid.
        // A same-path cache hit on the preceding successful output is wrong.
        changed[changed.startIndex] = UInt8(ascii: "X")
        try changed.write(to: metadataURL)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: metadataURL.path)
        #expect(IncrementalEnvironmentFingerprint.signature(of: metadataURL.path) == originalStat)
        let invalid = makeTestDriver().runForTesting(options: options)
        #expect(invalid.exitCode != 0)
        #expect(invalid.diagnostics.contains { $0.severity == .error && $0.code == "KSWIFTK-LIB-0024" })
        #expect(try Data(contentsOf: manifestURL) == manifest)
        #expect(try objectPaths.map { try Data(contentsOf: library.appendingPathComponent($0)) } == objects)
    }
}
