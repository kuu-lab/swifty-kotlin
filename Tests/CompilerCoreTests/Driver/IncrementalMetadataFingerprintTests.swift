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

@Suite
struct IncrementalBuildConfigurationTests {
    @Test
    func matchesLegacyKeyAcrossManifestSourcesAndOptionalFields() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let env = ["env-v1", "ordered/Z", "ordered/A", "null\u{0}separator"]
        let artifact = directory.appendingPathComponent("stdlib.kklib")
        var options = makeOptions(in: directory)

        func compare(manifestHash: String) throws {
            let legacy = try LegacyConfiguration(options, env: env, manifestHash: manifestHash).hash()
            #expect(IncrementalBuildConfiguration.hash(for: options, environmentFingerprint: env) == legacy)
        }

        try compare(manifestHash: "")
        options.entryPointFQName = "p.run"
        options.target = TargetTriple(arch: "aarch64", vendor: "apple", os: "macosx", osVersion: "13.0")
        options.includeStdlib = true
        options.stdlibProfile = .minimal
        try compare(manifestHash: BundledStdlib.manifestHash(profile: .minimal))
        options.includeStdlib = false
        options.stdlibOnly = true
        try compare(manifestHash: BundledStdlib.manifestHash(profile: .minimal))
        options.stdlibLibraryPath = artifact.path
        try compare(manifestHash: "missing")
        try FileManager.default.createDirectory(at: artifact, withIntermediateDirectories: true)
        let manifest = artifact.appendingPathComponent("manifest.json")
        try Data(#"{"stdlibManifestHash":"first"}"#.utf8).write(to: manifest)
        try compare(manifestHash: "first")
        try Data(#"{"stdlibManifestHash":"replacement"}"#.utf8).write(to: manifest)
        try compare(manifestHash: "replacement")
    }

    @Test
    func restoresLegacyArtifactAndInvalidatesOutputAffectingChanges() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let options = makeOptions(in: directory)
        var env = IncrementalEnvironmentFingerprint.fingerprint(
            for: options, environment: ProcessInfo.processInfo.environment
        )
        if let provider = IncrementalCompilationCache.environmentFingerprintProvider {
            env.append(contentsOf: provider(options))
        }
        let legacy = try LegacyConfiguration(options, env: env, manifestHash: "").hash()
        let cacheRoot = directory.appendingPathComponent("cache")
        let relativePath = "artifacts/\(legacy)/output"
        let artifact = cacheRoot.appendingPathComponent(relativePath)
        try FileManager.default.createDirectory(at: artifact.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: cacheRoot.path)
        try Data("legacy output".utf8).write(to: artifact)
        let manifest = """
        {
          "version": 1,
          "fingerprints": [],
          "buildConfigurationHash": "\(legacy)",
          "outputArtifact": {"kind": "file", "relativePath": "\(relativePath)"}
        }
        """
        try Data(manifest.utf8).write(to: cacheRoot.appendingPathComponent("manifest.json"))
        try #require(IncrementalCacheTrust.writeIntegrityIndex(cachePath: cacheRoot.path) != nil)

        let cache = IncrementalCompilationCache(cachePath: cacheRoot.path)
        cache.loadPreviousState()
        var diagnosticsOnly = options
        diagnosticsOnly.frontendFlags += ["no-incremental", "time-phases", "jobs=16", "incremental-stats"]
        #expect(cache.buildConfigurationHash(for: options) == legacy)
        #expect(cache.buildConfigurationHash(for: diagnosticsOnly) == legacy)
        #expect(cache.restoreCachedOutput(for: diagnosticsOnly))
        #expect(try String(contentsOfFile: options.outputPath, encoding: .utf8) == "legacy output")

        let changes: [(String, (inout CompilerOptions) -> Void)] = [
            ("optimization", { $0.optLevel = .O2 }),
            ("debug info", { $0.debugInfo = true }),
            ("entry point", { $0.entryPointFQName = "p.main" }),
            ("profile", { $0.stdlibProfile = .minimal }),
            ("input order", { $0.inputs.reverse() }),
            ("search order", { $0.searchPaths.reverse() }),
            ("library path order", { $0.libraryPaths.reverse() }),
            ("link library order", { $0.linkLibraries.reverse() }),
            ("frontend flag order", { $0.frontendFlags.reverse() }),
            ("frontend flag value", { $0.frontendFlags.append("opt-in=another") }),
            ("IR flag order", { $0.irFlags.reverse() }),
            ("runtime flag order", { $0.runtimeFlags.reverse() }),
        ]
        for (name, change) in changes {
            var changed = options
            change(&changed)
            #expect(cache.buildConfigurationHash(for: changed) != legacy, "\(name)")
            #expect(!cache.restoreCachedOutput(for: changed), "\(name)")
        }
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    private func makeOptions(in directory: URL) -> CompilerOptions {
        CompilerOptions(
            moduleName: "M/\"\\é\u{2028}\u{0000}",
            inputs: ["z.kt", "é/a.kt"],
            outputPath: directory.appendingPathComponent("output").path,
            emit: .executable,
            searchPaths: [directory.appendingPathComponent("z").path, directory.appendingPathComponent("a").path],
            libraryPaths: ["/nonexistent/z", "/nonexistent/a"],
            linkLibraries: ["z", "a"],
            target: .hostDefault(),
            frontendFlags: [
                "jobs=4", "opt-in=B", "incremental", "opt-in=A", "opt-in=B", "",
                "jobs=\u{0301}", "jobs", "incremental-stats-extra", "time-phases\u{0301}", "\u{0}embedded",
            ],
            irFlags: ["z", "a"],
            runtimeFlags: ["z", "a"],
            includeStdlib: false
        )
    }

    private struct LegacyConfiguration: Encodable {
        struct Target: Encodable {
            let arch: String
            let vendor: String
            let os: String
            let osVersion: String?
        }

        let schemaVersion = IncrementalFrontendState.supportedVersion
        let environmentFingerprint: [String]
        let moduleName: String
        let inputPaths: [String]
        let emit: String
        let searchPaths: [String]
        let libraryPaths: [String]
        let linkLibraries: [String]
        let target: Target
        let optLevel: Int
        let debugInfo: Bool
        let frontendFlags: [String]
        let irFlags: [String]
        let runtimeFlags: [String]
        let stdlibOnly: Bool
        let stdlibLibraryPath: String?
        let stdlibManifestHash: String
        let stdlibProfile: String
        let entryPointFQName: String?

        init(_ options: CompilerOptions, env: [String], manifestHash: String) {
            environmentFingerprint = env
            moduleName = options.moduleName
            inputPaths = options.inputs
            emit = options.emit.rawValue
            searchPaths = options.effectiveLibrarySearchPaths
            libraryPaths = options.libraryPaths
            linkLibraries = options.linkLibraries
            target = Target(
                arch: options.target.arch, vendor: options.target.vendor,
                os: options.target.os, osVersion: options.target.osVersion
            )
            optLevel = options.optLevel.rawValue
            debugInfo = options.debugInfo
            frontendFlags = options.frontendFlags.filter {
                $0 != "incremental" && $0 != "no-incremental" && $0 != "incremental-stats"
                    && $0 != "time-phases" && !$0.hasPrefix("jobs=")
            }
            irFlags = options.irFlags
            runtimeFlags = options.runtimeFlags
            stdlibOnly = options.stdlibOnly
            stdlibLibraryPath = options.stdlibLibraryPath
            stdlibManifestHash = manifestHash
            stdlibProfile = options.stdlibProfile.rawValue
            entryPointFQName = options.entryPointFQName
        }

        func hash() throws -> String {
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys]
            return StableFNV1a64.hex(String(decoding: try encoder.encode(self), as: UTF8.self))
        }
    }
}
