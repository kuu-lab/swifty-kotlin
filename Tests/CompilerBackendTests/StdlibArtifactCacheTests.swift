@testable import CompilerCore
@testable import CompilerBackend
import Foundation
import Testing

@Suite
struct StdlibArtifactCacheTests {
    @Test
    func packagedCandidatesCoverDeveloperAndInstalledLayouts() {
        let candidates = StdlibArtifactCache.packagedArtifactCandidates(
            executablePath: "/opt/kswiftk/bin/kswiftc"
        )

        #expect(candidates == [
            "/opt/kswiftk/bin/KSwiftKStdlib.kklib",
            "/opt/kswiftk/bin/stdlib/KSwiftKStdlib.kklib",
            "/opt/kswiftk/bin/KSwiftK_CompilerCore.resources/KSwiftKStdlib.kklib",
            "/opt/kswiftk/bin/KSwiftK_CompilerCore.bundle/Contents/Resources/KSwiftKStdlib.kklib",
            "/opt/kswiftk/bin/CompilerCore_CompilerCore.resources/KSwiftKStdlib.kklib",
            "/opt/kswiftk/lib/kswiftk/stdlib/KSwiftKStdlib.kklib",
        ])
        #expect(StdlibProfile.full.artifactFileName == "KSwiftKStdlib.kklib")
        #expect(StdlibProfile.minimal.artifactFileName == "KSwiftKStdlibMinimal.kklib")
        #expect(StdlibArtifactCache.packagedArtifactCandidates(
            executablePath: "/opt/kswiftk/bin/kswiftc",
            profile: .minimal
        ) == candidates.map {
            $0.replacingOccurrences(of: "KSwiftKStdlib.kklib", with: "KSwiftKStdlibMinimal.kklib")
        })
    }

    @Test
    func packagedCandidatesFollowResolvedToolchainExecutable() throws {
        let fileManager = FileManager.default
        let root = makeTemporaryCacheDirectory()
        defer { try? fileManager.removeItem(at: root) }

        let toolchainBinary = root.appendingPathComponent("active-toolchain/bin/kswiftc")
        let aliasBinary = root.appendingPathComponent("current/bin/kswiftc")
        try fileManager.createDirectory(
            at: toolchainBinary.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try fileManager.createDirectory(
            at: aliasBinary.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try Data().write(to: toolchainBinary)
        try fileManager.createSymbolicLink(
            atPath: aliasBinary.path,
            withDestinationPath: toolchainBinary.path
        )

        let candidates = StdlibArtifactCache.packagedArtifactCandidates(executablePath: aliasBinary.path)
        let minimalCandidates = StdlibArtifactCache.packagedArtifactCandidates(
            executablePath: aliasBinary.path,
            profile: .minimal
        )
        #expect(candidates.last == root.appendingPathComponent("active-toolchain/lib/kswiftk/stdlib/KSwiftKStdlib.kklib").path)
        #expect(minimalCandidates.last == root.appendingPathComponent("active-toolchain/lib/kswiftk/stdlib/KSwiftKStdlibMinimal.kklib").path)
    }

    @Test
    func invalidExplicitArtifactIsRejectedBeforePackagedOrCacheFallback() throws {
        let explicitPath = "/tmp/invalid-stdlib-explicit.kklib"
        var packagedCandidatesRequested = false
        var cacheDirectoryRequested = false
        var cacheBuildRequested = false
        var caughtExpectedError = false

        do {
            _ = try StdlibArtifactCache.resolveOrBuildWithPlan(
                explicitArtifactPath: explicitPath,
                fileManager: .default,
                packagedCandidatePaths: {
                    packagedCandidatesRequested = true
                    return []
                },
                validateArtifact: { path in
                    #expect(path == explicitPath)
                    return .invalid("explicit artifact rejected")
                },
                cacheDirectory: {
                    cacheDirectoryRequested = true
                    return nil
                },
                buildFromCache: { _ in
                    cacheBuildRequested = true
                    return "unexpected cache artifact"
                }
            )
        } catch let error as StdlibArtifactCache.Error {
            if case let .explicitArtifactInvalid(path, reason) = error {
                caughtExpectedError = true
                #expect(path == explicitPath)
                #expect(reason == "explicit artifact rejected")
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(caughtExpectedError)
        #expect(!packagedCandidatesRequested)
        #expect(!cacheDirectoryRequested)
        #expect(!cacheBuildRequested)
    }

    @Test
    func validExplicitArtifactWinsBeforePackagedOrCacheFallback() throws {
        let explicitPath = "/tmp/valid-stdlib-explicit.kklib"
        var packagedCandidatesRequested = false
        var cacheDirectoryRequested = false

        let resolved = try StdlibArtifactCache.resolveOrBuildWithPlan(
            explicitArtifactPath: explicitPath,
            fileManager: .default,
            packagedCandidatePaths: {
                packagedCandidatesRequested = true
                return []
            },
            validateArtifact: { path in
                #expect(path == explicitPath)
                return .valid
            },
            cacheDirectory: {
                cacheDirectoryRequested = true
                return nil
            },
            buildFromCache: { _ in "unexpected cache artifact" }
        )

        #expect(resolved == URL(fileURLWithPath: explicitPath).standardizedFileURL.path)
        #expect(!packagedCandidatesRequested)
        #expect(!cacheDirectoryRequested)
    }

    @Test
    func invalidPackagedArtifactFallsThroughInOrderAndStopsAtFirstValid() throws {
        let fileManager = FileManager.default
        let root = makeTemporaryCacheDirectory()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }
        let first = root.appendingPathComponent("invalid.kklib")
        let second = root.appendingPathComponent("valid.kklib")
        let third = root.appendingPathComponent("not-checked.kklib")
        try Data().write(to: first)
        try Data().write(to: second)
        try Data().write(to: third)
        var validations: [String] = []
        var cacheDirectoryRequested = false

        let resolved = try StdlibArtifactCache.resolveOrBuildWithPlan(
            explicitArtifactPath: nil,
            fileManager: fileManager,
            packagedCandidatePaths: { [first.path, second.path, third.path] },
            validateArtifact: { path in
                validations.append(path)
                return path == second.path ? .valid : .invalid("packaged artifact rejected")
            },
            cacheDirectory: {
                cacheDirectoryRequested = true
                return nil
            },
            buildFromCache: { _ in "unexpected cache artifact" }
        )

        #expect(resolved == second.standardizedFileURL.path)
        #expect(validations == [first.path, second.path])
        #expect(!cacheDirectoryRequested)
    }

    @Test
    func allRejectedPackagedArtifactsFallThroughToCache() throws {
        let fileManager = FileManager.default
        let root = makeTemporaryCacheDirectory()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }
        let packaged = root.appendingPathComponent("invalid.kklib")
        let cacheDirectory = root.appendingPathComponent("cache", isDirectory: true)
        try Data().write(to: packaged)
        var cacheDirectoryRequests = 0
        var cacheBuilds = 0

        let resolved = try StdlibArtifactCache.resolveOrBuildWithPlan(
            explicitArtifactPath: nil,
            fileManager: fileManager,
            packagedCandidatePaths: { [packaged.path, root.appendingPathComponent("missing.kklib").path] },
            validateArtifact: { _ in .invalid("packaged artifact rejected") },
            cacheDirectory: {
                cacheDirectoryRequests += 1
                return cacheDirectory
            },
            buildFromCache: { directory in
                cacheBuilds += 1
                #expect(directory == cacheDirectory)
                return directory.appendingPathComponent("cached.kklib").path
            }
        )

        #expect(resolved == cacheDirectory.appendingPathComponent("cached.kklib").path)
        #expect(cacheDirectoryRequests == 1)
        #expect(cacheBuilds == 1)
    }

    @Test
    func unavailableCacheIsReportedAfterPackagedCandidatesAreRejected() throws {
        let fileManager = FileManager.default
        let root = makeTemporaryCacheDirectory()
        try fileManager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fileManager.removeItem(at: root) }
        let packaged = root.appendingPathComponent("invalid.kklib")
        try Data().write(to: packaged)
        var caughtExpectedError = false

        do {
            _ = try StdlibArtifactCache.resolveOrBuildWithPlan(
                explicitArtifactPath: nil,
                fileManager: fileManager,
                packagedCandidatePaths: { [packaged.path] },
                validateArtifact: { _ in .invalid("packaged artifact rejected") },
                cacheDirectory: { nil },
                buildFromCache: { _ in "unexpected cache artifact" }
            )
        } catch let error as StdlibArtifactCache.Error {
            if case .cacheDirectoryUnavailable = error {
                caughtExpectedError = true
            }
        } catch {
            Issue.record("Unexpected error: \(error)")
        }

        #expect(caughtExpectedError)
    }

    @Test
    func sharedBuilderProducesAValidatedStdlibManifest() throws {
        let outputBase = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-stdlib-cache-test-\(UUID().uuidString)")
            .path
        defer {
            try? FileManager.default.removeItem(atPath: outputBase + ".kklib")
        }

        let artifactPath = try StdlibArtifactBuilder.build(
            outputBase: outputBase,
            target: TargetTriple.hostDefault()
        )
        let manifestPath = URL(fileURLWithPath: artifactPath)
            .appendingPathComponent("manifest.json")
        let data = try Data(contentsOf: manifestPath)
        let manifest = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])

        #expect(manifest["formatVersion"] as? Int == 2)
        #expect(manifest["moduleName"] as? String == "KSwiftKStdlib")
        #expect(manifest["libraryKind"] as? String == "stdlib")
        #expect(manifest["kotlinLanguageVersion"] as? String == "2.4.20")
        #expect(manifest["target"] as? String == "\(TargetTriple.hostDefault().arch)-\(TargetTriple.hostDefault().vendor)-\(TargetTriple.hostDefault().os)")
        #expect(manifest["stdlibManifestHash"] as? String == BundledStdlib.manifestHash())
        #expect(manifest["bundledMemberIndex"] as? String == "bundled-members.bin")
        #expect(manifest["precomputedSyntheticStubs"] as? Bool == true)
        #expect(manifest["precomputedReflectionRecords"] as? Bool == true)
        #expect(FileManager.default.fileExists(atPath: artifactPath + "/bundled-members.bin"))

        let snapshotURL = URL(fileURLWithPath: artifactPath).appendingPathComponent("sema.snapshot")
        #expect(!FileManager.default.fileExists(atPath: snapshotURL.path))
    }

    @Test
    func boundedManifestReaderAcceptsExactLimitAndRejectsOversize() throws {
        let fm = FileManager.default
        let root = makeTemporaryCacheDirectory()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }
        let manifest = root.appendingPathComponent("manifest.json")
        let bytes = Data("{\"formatVersion\":2}".utf8)
        try bytes.write(to: manifest)
        #expect(StdlibArtifactCache.readManifest(at: manifest, limit: bytes.count) == .data(bytes))
        #expect(StdlibArtifactCache.readManifest(at: manifest, limit: bytes.count - 1) == .tooLarge)
        #expect(StdlibArtifactCache.readManifest(at: manifest, limit: 0) == .tooLarge)
        #expect(StdlibArtifactCache.readManifest(at: root, limit: bytes.count) == .unavailable)
        #expect(StdlibArtifactCache.readManifest(at: root.appendingPathComponent("missing"), limit: bytes.count) == .unavailable)
        try Data().write(to: manifest)
        #expect(StdlibArtifactCache.readManifest(at: manifest, limit: 0) == .data(Data()))
    }

    @Test
    func oversizedManifestRejectsExplicitArtifactAndRebuildsCache() throws {
        let fm = FileManager.default
        let root = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: root) }
        let target = TargetTriple.hostDefault()
        var builds = 0
        func resolve() throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target, cacheDirectory: root, compilerFingerprint: "manifest-bound"
            ) { base in
                builds += 1
                return try Self.writeFakeArtifact(at: base, target: target, inlineMangledNames: [])
            }
        }
        let artifact = try resolve()
        let manifest = URL(fileURLWithPath: artifact + "/manifest.json")
        #expect(try resolve() == artifact)
        #expect(builds == 1)

        func explicitReason() throws -> String? {
            do {
                _ = try StdlibArtifactCache.resolveOrBuild(
                    target: target, profile: .full, environment: ["KSWIFTK_STDLIB_LIBRARY": artifact]
                )
                return nil
            } catch let error as StdlibArtifactCache.Error {
                if case let .explicitArtifactInvalid(_, reason) = error { return reason }
                throw error
            }
        }
        #expect(try explicitReason() == nil)

        // Sparse extension exercises the production size cap without allocating
        // or constructing a large JSON payload in the test process.
        let handle = try FileHandle(forWritingTo: manifest)
        try handle.truncate(atOffset: UInt64(StdlibArtifactCache.maximumManifestBytes) + 1)
        try handle.close()
        #expect(try explicitReason() == "manifest.json exceeds \(StdlibArtifactCache.maximumManifestBytes) bytes")
        #expect(try resolve() == artifact)
        #expect(builds == 2)
        #expect(try explicitReason() == nil)

        try Data([0xff]).write(to: manifest)
        #expect(try explicitReason() == "manifest.json is not valid JSON")
        #expect(try resolve() == artifact)
        #expect(builds == 3)
    }

    @Test
    func explicitArtifactCompatibilityUsesLeanOrderAndPreservesProfileFallbacks() throws {
        let target = TargetTriple.hostDefault()
        let artifactPath = try Self.writeFakeArtifact(at: makeTemporaryCacheDirectory().path, target: target, inlineMangledNames: [])
        defer { try? FileManager.default.removeItem(atPath: artifactPath) }
        let manifestURL = URL(fileURLWithPath: artifactPath).appendingPathComponent("manifest.json")
        let baseManifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])

        func writeManifest(_ overrides: [String: Any]) throws {
            var manifest = baseManifest
            for (key, value) in overrides {
                manifest[key] = value
            }
            try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        }

        func explicitReason(profile: StdlibProfile = .full) throws -> String? {
            do {
                _ = try StdlibArtifactCache.resolveOrBuild(
                    target: target,
                    profile: profile,
                    environment: ["KSWIFTK_STDLIB_LIBRARY": artifactPath]
                )
                return nil
            } catch let error as StdlibArtifactCache.Error {
                if case let .explicitArtifactInvalid(_, reason) = error {
                    return reason
                }
                throw error
            }
        }

        var invalidManifest: [String: Any] = [
            "formatVersion": 3,
            "moduleName": "wrong",
            "libraryKind": "wrong",
            "kotlinLanguageVersion": "wrong",
            "compilerVersion": "wrong",
            "target": "wrong",
            "stdlibProfile": "minimal",
            "stdlibManifestHash": "wrong",
        ]
        let expectedFirstErrors: [(String, String)] = [
            ("formatVersion", "manifest formatVersion must be 2 (obsolete stdlib artifact; rebuild with a compatible compiler)"),
            ("moduleName", "manifest moduleName must be KSwiftKStdlib"),
            ("libraryKind", "manifest libraryKind must be stdlib"),
            ("kotlinLanguageVersion", "manifest kotlinLanguageVersion is incompatible"),
            ("compilerVersion", "manifest compilerVersion is incompatible"),
            ("target", "manifest target does not match \(target.arch)-\(target.vendor)-\(target.os)"),
            ("stdlibProfile", "manifest stdlibProfile 'minimal' does not match requested 'full'"),
            ("stdlibManifestHash", "manifest stdlibManifestHash does not match bundled sources"),
        ]
        for (field, expected) in expectedFirstErrors {
            try writeManifest(invalidManifest)
            #expect(try explicitReason() == expected, "field=\(field)")
            invalidManifest.removeValue(forKey: field)
        }

        try writeManifest([:])
        #expect(try explicitReason() == nil)
        try writeManifest(["stdlibProfile": "not-a-profile"])
        #expect(try explicitReason() == nil)
        try writeManifest(["stdlibProfile": 17])
        #expect(try explicitReason() == nil)
        #expect(try explicitReason(profile: .minimal) == "manifest stdlibProfile 'full' does not match requested 'minimal'")

        let minimalV2 = try Self.writeFakeArtifact(
            at: makeTemporaryCacheDirectory().path,
            target: target,
            inlineMangledNames: [],
            compact: true,
            profile: .minimal,
            manifestOverrides: ["stdlibProfile": StdlibProfile.minimal.rawValue]
        )
        defer { try? FileManager.default.removeItem(atPath: minimalV2) }
        #expect(try StdlibArtifactCache.resolveOrBuild(
            target: target,
            profile: .minimal,
            environment: ["KSWIFTK_STDLIB_LIBRARY": minimalV2]
        ) == URL(fileURLWithPath: minimalV2).standardizedFileURL.path)
    }

    @Test(arguments: StdlibProfile.allCases)
    func explicitWasmArtifactRejectsLegacyNativeManifestHash(profile: StdlibProfile) throws {
        let root = makeTemporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let target = TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil)
        let artifact = try Self.writeFakeArtifact(
            at: root.appendingPathComponent("wasm").path,
            target: target,
            inlineMangledNames: [],
            profile: profile,
            manifestOverrides: ["stdlibProfile": profile.rawValue]
        )
        let environment = ["KSWIFTK_STDLIB_LIBRARY": artifact]
        #expect(try StdlibArtifactCache.resolveOrBuild(
            target: target, profile: profile, environment: environment
        ) == URL(fileURLWithPath: artifact).standardizedFileURL.path)
        let manifestURL = URL(fileURLWithPath: artifact).appendingPathComponent("manifest.json")
        var manifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest["stdlibManifestHash"] = BundledStdlib.manifestHash(profile: profile)
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        do {
            _ = try StdlibArtifactCache.resolveOrBuild(target: target, profile: profile, environment: environment)
            Issue.record("Wasm artifact carrying the former Native hash was accepted")
        } catch let StdlibArtifactCache.Error.explicitArtifactInvalid(_, reason) {
            #expect(reason == "manifest stdlibManifestHash does not match bundled sources")
        }
    }

    @Test
    func oldOrMissingStdlibOwnershipIndexIsRejectedAndCacheRebuilt() throws {
        let target = TargetTriple.hostDefault()
        let cache = makeTemporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        let v1 = try Self.writeFakeArtifact(
            at: cache.appendingPathComponent("legacy").path, target: target, inlineMangledNames: [], compact: false
        )
        func explicitReason(_ path: String) throws -> String? {
            do {
                _ = try StdlibArtifactCache.resolveOrBuild(
                    target: target, profile: .full, environment: ["KSWIFTK_STDLIB_LIBRARY": path]
                )
                return nil
            } catch let StdlibArtifactCache.Error.explicitArtifactInvalid(_, reason) {
                return reason
            }
        }
        #expect(try explicitReason(v1)?.contains("obsolete stdlib artifact") == true)
        var builds = 0
        func resolve() throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(target: target, cacheDirectory: cache) { base in
                builds += 1
                return try Self.writeFakeArtifact(at: base, target: target, inlineMangledNames: [])
            }
        }
        let artifact = try resolve()
        #expect(try resolve() == artifact)
        #expect(builds == 1)
        let index = URL(fileURLWithPath: artifact + "/bundled-members.bin")
        var stale = try Data(contentsOf: index)
        stale[4] = 1
        try stale.write(to: index)
        #expect(try explicitReason(artifact)?.contains("obsolete bundled member index") == true)
        #expect(try resolve() == artifact)
        #expect(builds == 2)
        // A structurally impossible current index must trigger rebuild too.
        let validEmptyIndex = try Data(contentsOf: index)
        var truncated = validEmptyIndex
        truncated[8] = 1
        try truncated.write(to: index)
        #expect(try explicitReason(artifact)?.contains("obsolete bundled member index") == true)
        #expect(try resolve() == artifact)
        #expect(builds == 3)
        var trailing = validEmptyIndex
        trailing.append(0)
        try trailing.write(to: index)
        #expect(try explicitReason(artifact)?.contains("obsolete bundled member index") == true)
        #expect(try resolve() == artifact)
        #expect(builds == 4)
        let manifestURL = URL(fileURLWithPath: artifact + "/manifest.json")
        var manifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
        manifest.removeValue(forKey: "bundledMemberIndex")
        try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
        #expect(try explicitReason(artifact)?.contains("obsolete stdlib artifact") == true)
        #expect(try resolve() == artifact)
        #expect(builds == 5)
    }

    @Test
    func obsoleteSourceABIIsRejectedAndCacheRebuilt() throws {
        let target = TargetTriple.hostDefault()
        let cache = makeTemporaryCacheDirectory()
        defer { try? FileManager.default.removeItem(at: cache) }
        var builds = 0
        func resolve() throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(target: target, cacheDirectory: cache) { base in
                builds += 1
                return try Self.writeFakeArtifact(at: base, target: target, inlineMangledNames: [])
            }
        }
        let artifact = try resolve()
        #expect(try resolve() == artifact)
        #expect(builds == 1)
        let manifestURL = URL(fileURLWithPath: artifact + "/manifest.json")
        for marker in [nil, "array-v2"] as [String?] {
            var manifest = try #require(try JSONSerialization.jsonObject(with: Data(contentsOf: manifestURL)) as? [String: Any])
            manifest["sourceVarargStorageABI"] = marker
            try JSONSerialization.data(withJSONObject: manifest).write(to: manifestURL)
            do {
                _ = try StdlibArtifactCache.resolveOrBuild(
                    target: target, profile: .full, environment: ["KSWIFTK_STDLIB_LIBRARY": artifact]
                )
                Issue.record("Obsolete source ABI was accepted")
            } catch let StdlibArtifactCache.Error.explicitArtifactInvalid(_, reason) {
                #expect(reason.contains("obsolete source storage ABI"))
            }
            #expect(try resolve() == artifact)
        }
        #expect(builds == 3)
    }

    @Test
    func cachedArtifactMissingInlineKIRBlobIsRebuilt() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        var buildCount = 0

        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline", "beta_inline"]
            )
        }
        #expect(buildCount == 1)

        let missingBlob = artifactPath + "/inline-kir/"
            + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        try fm.removeItem(atPath: missingBlob)

        let rebuilt = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline", "beta_inline"]
            )
        }

        #expect(buildCount == 2)
        #expect(rebuilt == artifactPath)
        #expect(fm.fileExists(atPath: missingBlob))
    }

    @Test
    func cachedArtifactInlineKIRBlobSymlinkEscapeIsRebuilt() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        var buildCount = 0

        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        #expect(buildCount == 1)

        let outsideFile = cacheDirectory
            .appendingPathComponent("outside-\(UUID().uuidString).bin")
        try Data("outside".utf8).write(to: outsideFile)
        defer { try? fm.removeItem(at: outsideFile) }

        let blobPath = artifactPath + "/inline-kir/"
            + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        try fm.removeItem(atPath: blobPath)
        try fm.createSymbolicLink(atPath: blobPath, withDestinationPath: outsideFile.path)

        let rebuilt = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }

        #expect(buildCount == 2)
        #expect(rebuilt == artifactPath)
        #expect((try? fm.destinationOfSymbolicLink(atPath: blobPath)) == nil)
    }

    @Test
    func cachedArtifactInlineKIRBlobInternalSymlinkStaysValid() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        var buildCount = 0

        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        #expect(buildCount == 1)

        let blobPath = artifactPath + "/inline-kir/"
            + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        try fm.removeItem(atPath: blobPath)
        try fm.createSymbolicLink(
            atPath: blobPath,
            withDestinationPath: "../objects/KSwiftKStdlib_0.o"
        )

        let resolved = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }

        #expect(buildCount == 1)
        #expect(resolved == artifactPath)
    }

    @Test
    func cachedArtifactInlineKIRBlobNonRegularFileIsRebuilt() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        var buildCount = 0

        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        #expect(buildCount == 1)

        let blobPath = artifactPath + "/inline-kir/"
            + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        try fm.removeItem(atPath: blobPath)
        try fm.createDirectory(atPath: blobPath, withIntermediateDirectories: true)

        let rebuilt = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }

        #expect(buildCount == 2)
        #expect(rebuilt == artifactPath)
    }

    @Test
    func differentCompilerFingerprintsKeepArtifactsAtSeparatePaths() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()
        var buildCounts: [String: Int] = [:]

        func resolve(fingerprint: String) throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target,
                cacheDirectory: cacheDirectory,
                compilerFingerprint: fingerprint
            ) { outputBase in
                buildCounts[fingerprint, default: 0] += 1
                let path = try Self.writeFakeArtifact(
                    at: outputBase,
                    target: target,
                    inlineMangledNames: ["alpha_inline"]
                )
                try fingerprint.write(
                    toFile: path + "/compiler-id",
                    atomically: true,
                    encoding: .utf8
                )
                return path
            }
        }

        let firstPath = try resolve(fingerprint: "worktree-a")
        let secondPath = try resolve(fingerprint: "worktree-b")
        let firstPathAgain = try resolve(fingerprint: "worktree-a")

        #expect(firstPath != secondPath)
        #expect(firstPathAgain == firstPath)
        #expect(try String(contentsOfFile: firstPath + "/compiler-id", encoding: .utf8) == "worktree-a")
        #expect(try String(contentsOfFile: secondPath + "/compiler-id", encoding: .utf8) == "worktree-b")
        #expect(buildCounts["worktree-a"] == 1)
        #expect(buildCounts["worktree-b"] == 1)
    }

    @Test
    func interruptedBuildRemnantsDoNotBlockResolution() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()

        var artifactParent: String?
        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            artifactParent = URL(fileURLWithPath: outputBase).deletingLastPathComponent().path
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        let parent = try #require(artifactParent)

        // Seed remnants a killed build would leave: a half-written staging
        // tree (manifest present, blobs never written) and a fresh one that
        // must not be swept because it could still belong to a live builder.
        let staleStaging = parent + "/KSwiftKStdlib.kklib.building-1-\(UUID().uuidString).kklib"
        let freshStaging = parent + "/KSwiftKStdlib.kklib.building-2-\(UUID().uuidString).kklib"
        try fm.createDirectory(atPath: staleStaging + "/inline-kir", withIntermediateDirectories: true)
        try fm.createDirectory(atPath: freshStaging, withIntermediateDirectories: true)
        try fm.setAttributes(
            [.modificationDate: Date().addingTimeInterval(-7200)],
            ofItemAtPath: staleStaging
        )

        var buildCount = 0
        let resolved = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        #expect(buildCount == 0)
        #expect(resolved == artifactPath)

        let missingBlob = artifactPath + "/inline-kir/"
            + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        try fm.removeItem(atPath: missingBlob)
        _ = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory
        ) { outputBase in
            buildCount += 1
            return try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }
        #expect(buildCount == 1)
        #expect(!fm.fileExists(atPath: staleStaging))
        #expect(fm.fileExists(atPath: freshStaging))
        #expect(fm.fileExists(
            atPath: artifactPath + "/inline-kir/"
                + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        ))
    }

    @Test
    func cacheDirectoriesAndLocksRequireOwnedNonWritablePaths() throws {
        let fm = FileManager.default
        let root = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: root) }
        let target = TargetTriple.hostDefault()
        let cache = root.appendingPathComponent("cache")
        var builds = 0
        func resolve(_ directory: URL) throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target, cacheDirectory: directory, compilerFingerprint: "trust-test"
            ) { base in
                builds += 1
                return try Self.writeFakeArtifact(at: base, target: target, inlineMangledNames: [])
            }
        }

        let artifact = try resolve(cache)
        #expect(try resolve(cache) == artifact)
        #expect(builds == 1)
        let cacheRoot = cache.appendingPathComponent("kswiftk")
        let stdlibRoot = cacheRoot.appendingPathComponent("stdlib")
        let keyDirectory = URL(fileURLWithPath: artifact).deletingLastPathComponent()
        for directory in [cache, cacheRoot, stdlibRoot, keyDirectory] {
            let attributes = try fm.attributesOfItem(atPath: directory.path)
            let mode = try #require((attributes[.posixPermissions] as? NSNumber)?.intValue)
            // A restrictive umask may remove owner bits, but must not grant
            // any access to group/other. Successful cache use is tested above.
            #expect(mode & 0o077 == 0)
        }

        // Reject an insecure existing ancestor before entering the builder.
        try fm.setAttributes([.posixPermissions: 0o777], ofItemAtPath: stdlibRoot.path)
        #expect(throws: StdlibArtifactCache.Error.self) { try resolve(cache) }
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: stdlibRoot.path)

        let linkedRoot = root.appendingPathComponent("linked-cache")
        try fm.createSymbolicLink(at: linkedRoot, withDestinationURL: cache)
        #expect(throws: StdlibArtifactCache.Error.self) { try resolve(linkedRoot) }

        let lock = URL(fileURLWithPath: artifact + ".lock")
        try fm.setAttributes([.posixPermissions: 0o666], ofItemAtPath: lock.path)
        #expect(throws: StdlibArtifactCache.Error.self) { try resolve(cache) }
        try fm.removeItem(at: lock)

        let outside = root.appendingPathComponent("outside")
        try Data([9]).write(to: outside)
        try fm.createSymbolicLink(at: lock, withDestinationURL: outside)
        #expect(throws: StdlibArtifactCache.Error.self) { try resolve(cache) }
        #expect(try Data(contentsOf: outside) == Data([9]))
        try fm.removeItem(at: lock)
        try fm.createDirectory(at: lock, withIntermediateDirectories: false)
        #expect(throws: StdlibArtifactCache.Error.self) { try resolve(cache) }
        try fm.removeItem(at: lock)

        // Recreating a normal lock still allows the cached artifact to be used.
        #expect(try resolve(cache) == artifact)
        #expect(builds == 1)
        let lockAttributes = try fm.attributesOfItem(atPath: lock.path)
        let lockMode = try #require((lockAttributes[.posixPermissions] as? NSNumber)?.intValue)
        #expect(lockMode & 0o177 == 0)
    }

    @Test
    func failedRebuildKeepsExistingArtifact() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()

        let artifactPath = try StdlibArtifactCache.resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory,
            compilerFingerprint: "worktree-a"
        ) { outputBase in
            try Self.writeFakeArtifact(
                at: outputBase,
                target: target,
                inlineMangledNames: ["alpha_inline"]
            )
        }

        struct FakeBuildError: Error {}
        #expect(throws: (any Error).self) {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target,
                cacheDirectory: cacheDirectory,
                compilerFingerprint: "worktree-b"
            ) { _ in
                throw FakeBuildError()
            }
        }
        #expect(fm.fileExists(atPath: artifactPath + "/manifest.json"))
        #expect(fm.fileExists(
            atPath: artifactPath + "/inline-kir/"
                + MetadataEncoder.inlineKIRFileName(for: "alpha_inline")
        ))
    }

    @Test
    func invalidBuilderOutputIsNotPublished() throws {
        let fm = FileManager.default
        let cacheDirectory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: cacheDirectory) }
        let target = TargetTriple.hostDefault()

        #expect(throws: (any Error).self) {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target,
                cacheDirectory: cacheDirectory
            ) { outputBase in
                try Self.writeFakeArtifact(
                    at: outputBase,
                    target: target,
                    inlineMangledNames: ["alpha_inline"],
                    omitBlobs: ["alpha_inline"]
                )
            }
        }

        let keyDirectory = cacheDirectory
            .appendingPathComponent("kswiftk", isDirectory: true)
            .appendingPathComponent("stdlib", isDirectory: true)
        let keyDirs = try fm.contentsOfDirectory(
            at: keyDirectory,
            includingPropertiesForKeys: nil
        )
        for keyDir in keyDirs {
            let entries = try fm.contentsOfDirectory(atPath: keyDir.path)
            #expect(entries == ["KSwiftKStdlib.kklib.lock"])
        }
    }

    @Test(arguments: [false, true])
    func compactCacheChecksIndexButKeepsUnusedBodyLazy(corruptIndex: Bool) throws {
        let fm = FileManager.default
        let directory = makeTemporaryCacheDirectory()
        defer { try? fm.removeItem(at: directory) }
        let target = TargetTriple.hostDefault()
        var builds = 0
        func resolve() throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(target: target, cacheDirectory: directory) { base in
                builds += 1
                return try Self.writeFakeArtifact(
                    at: base, target: target, inlineMangledNames: ["test_inline"], compact: true
                )
            }
        }
        let artifact = try resolve()
        let metadata = URL(fileURLWithPath: artifact + "/metadata.bin")
        var data = try Data(contentsOf: metadata)
        if corruptIndex {
            let countOffset = "kklib-metadata-v3\n".utf8.count
            data.replaceSubrange(countOffset ..< countOffset + 4, with: repeatElement(UInt8(0xFF), count: 4))
        } else {
            data[data.count - 2] = 0xFF
        }
        try data.write(to: metadata)
        #expect(try resolve() == artifact)
        #expect(builds == (corruptIndex ? 2 : 1))
    }

    @Test
    func identicalImagesWithDifferentTimestampsAndPathsHit() throws {
        let fixture = try ImageFixture()
        defer { fixture.remove() }
        let original = try fixture.images(in: "original", main: "main-bytes", dependency: "dependency")
        let copy = try fixture.images(in: "copy", main: "main-bytes", dependency: "dependency")
        for path in copy {
            try fixture.setModificationDate(Date(timeIntervalSince1970: 1_600_000_000), of: path)
        }
        let first = try fixture.resolve(imagePaths: original)
        #expect(try fixture.resolve(imagePaths: copy) == first)
        try fixture.setModificationDate(Date(timeIntervalSince1970: 1_500_000_000), of: original[0])
        #expect(try fixture.resolve(imagePaths: original) == first)
        #expect(fixture.builds == 1)
    }

    @Test(arguments: [0, 1])
    func changedBytesWithSameSizeAndTimestampMiss(changedImage: Int) throws {
        let fm = FileManager.default
        let fixture = try ImageFixture()
        defer { fixture.remove() }
        let images = try fixture.images(in: "images", main: "main-bytes", dependency: "dependency")
        let changed = images[changedImage]
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try fixture.setModificationDate(date, of: changed)
        let before = try fm.attributesOfItem(atPath: changed)
        let first = try fixture.resolve(imagePaths: images)

        var bytes = try Data(contentsOf: URL(fileURLWithPath: changed))
        bytes[0] ^= 1
        try bytes.write(to: URL(fileURLWithPath: changed))
        try fixture.setModificationDate(date, of: changed)
        let after = try fm.attributesOfItem(atPath: changed)
        #expect(before[.size] as? NSNumber == after[.size] as? NSNumber)
        #expect(before[.modificationDate] as? Date == after[.modificationDate] as? Date)

        #expect(try fixture.resolve(imagePaths: images) != first)
        #expect(fixture.builds == 2)
    }

    @Test
    func unknownImageIdentityNeverReusesAnArtifact() throws {
        let fixture = try ImageFixture()
        defer { fixture.remove() }
        let images = try fixture.images(in: "images", main: "main-bytes", dependency: "dependency")
        let missing = images + [fixture.root.appendingPathComponent("missing").path]
        #expect(CompilerImageIdentity.fingerprint(imagePaths: nil, context: []) == nil)
        #expect(CompilerImageIdentity.fingerprint(imagePaths: [], context: []) == nil)
        #expect(CompilerImageIdentity.fingerprint(imagePaths: missing, context: []) == nil)
        let first = try fixture.resolve(imagePaths: missing)
        #expect(try fixture.resolve(imagePaths: missing) != first)
        #expect(fixture.builds == 2)
    }

    @Test
    func wasmStdlibSourcesAreOnlyPartOfWasmIdentity() throws {
        let fm = FileManager.default
        let fixture = try ImageFixture()
        defer { fixture.remove() }
        let source = fixture.root.appendingPathComponent("Stdlib/wasm/Fixture.kt")
        try fm.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("package fixture".utf8).write(to: source)
        let wasm = Self.wasmTarget
        func identity(_ target: TargetTriple) -> String? {
            CompilerImageIdentity.targetFingerprint(
                "images", target: target, profile: .full, resourcePath: fixture.root.path
            )
        }
        #expect(CompilerImageIdentity.targetFingerprint("images", target: wasm, profile: .full) != nil)
        let wasmBefore = try #require(identity(wasm))
        #expect(identity(TargetTriple.hostDefault()) == "images")
        try Data("package changed".utf8).write(to: source)
        #expect(try #require(identity(wasm)) != wasmBefore)
        #expect(identity(TargetTriple.hostDefault()) == "images")
        try fm.removeItem(at: fixture.root.appendingPathComponent("Stdlib"))
        #expect(identity(wasm) == nil)
    }

    @Test
    func onlyNativeImageListsIncludeLLVM() throws {
        func names(_ target: TargetTriple) throws -> [String] {
            try #require(CompilerImageIdentity.imagePaths(for: target))
                .map { URL(fileURLWithPath: $0).lastPathComponent }
        }
        let native = try names(TargetTriple.hostDefault())
        #expect(native.contains { $0.hasPrefix("liblean_parser") })
        #expect(native.contains { $0.hasPrefix("libLLVM") })
        let wasm = try names(Self.wasmTarget)
        #expect(wasm.contains { $0.hasPrefix("liblean_parser") })
        #expect(!wasm.contains { $0.hasPrefix("libLLVM") })
    }

    @Test
    func unavailableLLVMOnlyPreventsNativeReuse() throws {
        let fixture = try ImageFixture()
        defer { fixture.remove() }
        let images = try fixture.images(in: "images", main: "main-bytes", dependency: "dependency")
        var llvmLoads = 0
        func resolve(_ target: TargetTriple) throws -> String {
            try fixture.resolve(
                imagePaths: CompilerImageIdentity.imagePaths(
                    for: target,
                    beforeLLVM: { images },
                    withLLVM: {
                        llvmLoads += 1
                        return nil
                    }
                ),
                target: target
            )
        }
        let wasm = try resolve(Self.wasmTarget)
        #expect(try resolve(Self.wasmTarget) == wasm)
        #expect(fixture.builds == 1)
        #expect(llvmLoads == 0)
        let native = try resolve(TargetTriple.hostDefault())
        #expect(try resolve(TargetTriple.hostDefault()) != native)
        #expect(fixture.builds == 3)
        #expect(llvmLoads == 2)
    }

    private static let wasmTarget = TargetTriple(arch: "wasm32", vendor: "unknown", os: "wasi", osVersion: nil)

    private final class ImageFixture {
        let root: URL
        private(set) var builds = 0

        init() throws {
            root = FileManager.default.temporaryDirectory
                .appendingPathComponent("kswiftk-image-identity-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(
                at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
            )
        }

        func remove() {
            try? FileManager.default.removeItem(at: root)
        }

        func images(in directory: String, main: String, dependency: String) throws -> [String] {
            let base = root.appendingPathComponent(directory, isDirectory: true)
            try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
            return try [("kswiftc", main), ("libdependency.dylib", dependency)].map { name, contents in
                let url = base.appendingPathComponent(name)
                try Data(contents.utf8).write(to: url)
                return url.path
            }
        }

        func setModificationDate(_ date: Date, of path: String) throws {
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: path)
        }

        func resolve(imagePaths: [String]?, target: TargetTriple = .hostDefault()) throws -> String {
            try StdlibArtifactCache.resolveOrBuildCached(
                target: target,
                cacheDirectory: root.appendingPathComponent("cache", isDirectory: true),
                compilerFingerprint: CompilerImageIdentity.fingerprint(imagePaths: imagePaths, context: [])
            ) { outputBase in
                builds += 1
                return try StdlibArtifactCacheTests.writeFakeArtifact(
                    at: outputBase, target: target, inlineMangledNames: []
                )
            }
        }
    }

    private func makeTemporaryCacheDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-cache-test-\(UUID().uuidString)", isDirectory: true)
    }

    private static func writeFakeArtifact(
        at outputBase: String,
        target: TargetTriple,
        inlineMangledNames: [String],
        omitBlobs: Set<String> = [],
        compact: Bool = true,
        profile: StdlibProfile = .full,
        manifestOverrides: [String: Any] = [:]
    ) throws -> String {
        let fm = FileManager.default
        let artifactPath = outputBase + ".kklib"
        try fm.createDirectory(
            atPath: artifactPath + "/inline-kir",
            withIntermediateDirectories: true
        )
        try fm.createDirectory(
            atPath: artifactPath + "/objects",
            withIntermediateDirectories: true
        )
        try Data().write(to: URL(fileURLWithPath: artifactPath + "/objects/KSwiftKStdlib_0.o"))

        var lines = [
            "kklib-metadata-v2",
            "records=\(inlineMangledNames.count)",
            "index",
        ]
        for (index, name) in inlineMangledNames.enumerated() {
            lines.append(
                "\(index)\t0\tfunction \(name) fq=test.\(name) schema=v1 arity=0 suspend=0 inline=1 operator=0 infix=0"
            )
        }
        lines.append("body")
        if compact {
            let records = inlineMangledNames.map {
                MetadataRecord(kind: .function, mangledName: $0, fqName: "test.\($0)", isInline: true)
            }
            try MetadataEncoder().serializeCompactIndexed(records)
                .write(to: URL(fileURLWithPath: artifactPath + "/metadata.bin"))
            try BundledDeclarationIndex.precomputedMemberIndexData(records: records, interner: StringInterner())
                .write(to: URL(fileURLWithPath: artifactPath + "/bundled-members.bin"))
        } else {
            try lines.joined(separator: "\n").write(
                toFile: artifactPath + "/metadata.bin", atomically: true, encoding: .utf8
            )
        }

        for name in inlineMangledNames where !omitBlobs.contains(name) {
            try Data().write(
                to: URL(
                    fileURLWithPath: artifactPath + "/inline-kir/"
                        + MetadataEncoder.inlineKIRFileName(for: name)
                )
            )
        }

        var manifest: [String: Any] = [
            "formatVersion": compact ? 2 : 1,
            "moduleName": "KSwiftKStdlib",
            "libraryKind": "stdlib",
            "kotlinLanguageVersion": "2.4.20",
            "compilerVersion": CompilerBuildInfo.version,
            "target": "\(target.arch)-\(target.vendor)-\(target.os)",
            "stdlibManifestHash": BundledStdlib.manifestHash(profile: profile, forWasmTarget: target.isWasm),
            "objects": ["objects/KSwiftKStdlib_0.o"],
            "metadata": "metadata.bin",
            "inlineKIRDir": "inline-kir",
        ]
        if compact {
            manifest["bundledMemberIndex"] = "bundled-members.bin"
            manifest["sourceVarargStorageABI"] = "array-v1"
        }
        for (key, value) in manifestOverrides {
            manifest[key] = value
        }
        try JSONSerialization.data(withJSONObject: manifest)
            .write(to: URL(fileURLWithPath: artifactPath + "/manifest.json"))
        return artifactPath
    }
}
