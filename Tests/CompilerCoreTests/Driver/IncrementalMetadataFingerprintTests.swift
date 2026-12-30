@testable import CompilerCore
import Foundation
import Testing

@Suite(.serialized)
struct IncrementalMetadataFingerprintTests {
    private func fixture() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let library = root.appendingPathComponent("Dep.kklib")
        try FileManager.default.createDirectory(at: library, withIntermediateDirectories: true)
        return library
    }

    private func options(_ library: URL) -> CompilerOptions {
        CompilerOptions(
            moduleName: "MetadataFingerprint", inputs: [],
            outputPath: library.deletingLastPathComponent().appendingPathComponent("out.kir").path,
            emit: .kirDump, searchPaths: [library.path], target: .hostDefault(),
            includeStdlib: false, allowDefaultStdlibLibrary: false
        )
    }

    private func fingerprint(_ library: URL) -> [String] {
        IncrementalEnvironmentFingerprint.fingerprint(for: options(library), environment: ["PATH": "/usr/bin:/bin"])
    }

    @Test(arguments: [false, true])
    func selectedMetadataContentChangesEvenWithUnchangedSizeAndModificationDate(custom: Bool) throws {
        let library = try fixture()
        defer { try? FileManager.default.removeItem(at: library.deletingLastPathComponent()) }
        let fm = FileManager.default
        let manifest = library.appendingPathComponent("manifest.json")
        let metadata = custom ? library.appendingPathComponent("nested/actual.bin") : library.appendingPathComponent("metadata.bin")
        try fm.createDirectory(at: metadata.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("object".utf8).write(to: library.appendingPathComponent("dep.o"))
        let manifestText = custom ? #"{"objects":["dep.o"],"metadata":"nested/actual.bin"}"# : #"{"objects":["dep.o"]}"#
        try Data(manifestText.utf8).write(to: manifest)
        let firstBytes = Data("metadataA".utf8)
        let secondBytes = Data("metadataB".utf8)
        try firstBytes.write(to: metadata)
        let mtime = try #require((try fm.attributesOfItem(atPath: metadata.path))[.modificationDate] as? Date)
        let first = fingerprint(library)
        #expect(first == fingerprint(library))
        #expect(first.contains { $0.contains("metadata=" + FileFingerprint.sha256Hex(firstBytes)) })
        try secondBytes.write(to: metadata)
        try fm.setAttributes([.modificationDate: mtime], ofItemAtPath: metadata.path)
        #expect(firstBytes.count == secondBytes.count)
        let second = fingerprint(library)
        #expect(first != second)
        #expect(second.contains { $0.contains("metadata=" + FileFingerprint.sha256Hex(secondBytes)) })
        #expect(second == fingerprint(library))
        if custom {
            try Data("unused".utf8).write(to: library.appendingPathComponent("metadata.bin"))
            #expect(fingerprint(library) == second)
        }
        try fm.removeItem(at: metadata)
        let absent = fingerprint(library)
        #expect(absent != second)
        #expect(absent.contains { $0.contains("metadata=unreadable") })
        #expect(absent != fingerprint(library))

        // Build configuration identity is memoized for one cache instance.
        // Unreadable input must never reuse a different build's saved output.
        let cachePath = library.deletingLastPathComponent().appendingPathComponent("cache").path
        let firstCache = IncrementalCompilationCache(cachePath: cachePath)
        let secondCache = IncrementalCompilationCache(cachePath: cachePath)
        let buildOptions = options(library)
        let hash = firstCache.buildConfigurationHash(for: buildOptions)
        #expect(hash == firstCache.buildConfigurationHash(for: buildOptions))
        #expect(hash != secondCache.buildConfigurationHash(for: buildOptions))
    }

    @Test
    func escapingSymlinkAndRegularDirectoryNeverContributeOutsideContent() throws {
        let library = try fixture()
        let root = library.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: root) }
        let fm = FileManager.default
        let manifest = library.appendingPathComponent("manifest.json")
        let metadata = library.appendingPathComponent("metadata.bin")
        let outside = root.appendingPathComponent("outside.bin")
        let outsideBytes = Data("outside".utf8)
        try outsideBytes.write(to: outside)
        try Data(#"{"objects":[]}"#.utf8).write(to: manifest)
        try fm.createSymbolicLink(at: metadata, withDestinationURL: outside)
        let escaped = fingerprint(library)
        #expect(escaped.contains { $0.contains("metadata=unreadable") })
        #expect(!escaped.contains { $0.contains(FileFingerprint.sha256Hex(outsideBytes)) })
        try Data("changed outside".utf8).write(to: outside)
        #expect(fingerprint(library) != escaped)
        #expect(!fingerprint(library).contains { $0.contains(FileFingerprint.sha256Hex(Data("changed outside".utf8))) })
        try fm.removeItem(at: metadata)
        try fm.createDirectory(at: metadata, withIntermediateDirectories: false)
        #expect(fingerprint(library).contains { $0.contains("metadata=unreadable") })

        // Contained canonical symlinks are allowed by the real loader.
        try fm.removeItem(at: metadata)
        let inside = library.appendingPathComponent("actual.bin")
        let contents = Data("inside".utf8)
        try contents.write(to: inside)
        try fm.createSymbolicLink(at: metadata, withDestinationURL: inside)
        #expect(fingerprint(library).contains { $0.contains("metadata=" + FileFingerprint.sha256Hex(contents)) })
    }
}
