import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// The primary cache files used by this type are:
/// ```
/// <cachePath>/
///   manifest.json       — file fingerprints from the previous build
///   deps.json           — dependency graph (symbol ↔ file relationships)
///   frontend.json       — reusable AST/interner state for file-level frontend work
///   diagnostics.json    — warnings/notes emitted by the previous build, replayed on restore
///   stats.json          — cache outcome counters (hits, partial reuses, full builds)
///   integrity.json      — keyed MAC index authenticating every file above
///   artifacts/          — final output artifacts keyed by build configuration
/// ```
///
/// The cache is a trust boundary: it is only read after its location and
/// contents pass `IncrementalCacheTrust` validation, so a cache shipped
/// inside a workspace or tampered with on disk falls back to a full build
/// instead of restoring arbitrary outputs.
public final class IncrementalCompilationCache {
    public let cachePath: String

    private let managedCache: ManagedIncrementalCache?
    private var managedAncestorBase: String? { managedCache?.basePath }

    private var previousFingerprints: [String: FileFingerprint] = [:]
    private var previousBuildConfigurationHash: String?
    private var previousOutputArtifact: CachedOutputArtifact?

    private var configHashMemo: (options: CompilerOptions, hash: String)?

    private func configurationHash(for options: CompilerOptions) -> String {
        if let memo = configHashMemo, memo.options == options {
            return memo.hash
        }
        let hash = Self.buildConfigurationHash(for: options)
        configHashMemo = (options, hash)
        return hash
    }

    private var trustedFileDigests: [String: String]?

    private var previousDependencyGraph: DependencyGraph?

    private var currentFingerprints: [String: FileFingerprint] = [:]

    nonisolated(unsafe) public static var userCacheRootOverride: String?

    nonisolated(unsafe) public static var environmentFingerprintProvider:
        (@Sendable (CompilerOptions) -> [String])?

    public convenience init(cachePath: String, managedAncestorBase: String? = nil) {
        self.init(
            cachePath: cachePath,
            managedAncestorBase: managedAncestorBase,
            managedCacheByteLimit: ManagedIncrementalCache.defaultByteLimit
        )
    }

    init(cachePath: String, managedAncestorBase: String?, managedCacheByteLimit: UInt64) {
        self.cachePath = IncrementalCacheTrust.normalize(cachePath)
        managedCache = managedAncestorBase.map {
            ManagedIncrementalCache(
                basePath: IncrementalCacheTrust.normalize($0),
                byteLimit: managedCacheByteLimit
            )
        }
    }


    public static func userPrivateCacheBase(allowOverride: Bool = true) -> String? {
        if allowOverride, let override = userCacheRootOverride {
            return IncrementalCacheTrust.normalize(override)
        }
        guard let caches = FileManager.default
            .urls(for: .cachesDirectory, in: .userDomainMask)
            .first
        else {
            return nil
        }
        return caches.path + "/kswiftk"
    }

    public static func defaultCachePath(for options: CompilerOptions) -> String? {
        userPrivateCacheBase().map { $0 + "/incremental/" + namespace(for: options) }
    }

    public static func makeDefault(for options: CompilerOptions) -> IncrementalCompilationCache? {
        guard let base = userPrivateCacheBase() else {
            return nil
        }
        return IncrementalCompilationCache(
            cachePath: base + "/incremental/" + namespace(for: options),
            managedAncestorBase: base
        )
    }

    public static func namespace(for options: CompilerOptions) -> String {
        let fm = FileManager.default
        let outputParent = URL(fileURLWithPath: options.outputPath)
            .deletingLastPathComponent()
        let resolvedOutputParent = outputParent.standardized
            .resolvingSymlinksInPath().path
        var repositoryIdentity = resolvedOutputParent
        var cursor = resolvedOutputParent
        while true {
            if fm.fileExists(atPath: cursor + "/.git") {
                repositoryIdentity = cursor
                break
            }
            let parent = URL(fileURLWithPath: cursor).deletingLastPathComponent().path
            if parent == cursor {
                break
            }
            cursor = parent
        }
        let resolvedInputs = options.inputs.map {
            URL(fileURLWithPath: $0).standardized.resolvingSymlinksInPath().path
        }.sorted()
        let material = (["kswiftk-incremental-namespace/v1", repositoryIdentity, CompilerBuildInfo.version] + resolvedInputs)
            .joined(separator: "\n")
        return FileFingerprint.sha256Hex(Data(material.utf8))
    }


    private static let supportedManifestVersion = 1

    public func loadPreviousState() {
        let fm = FileManager.default
        switch IncrementalCacheTrust.validateLocation(
            cachePath: cachePath,
            managedAncestorBase: managedAncestorBase
        ) {
        case .missing:
            return
        case let .untrusted(reason):
            Self.writeStderr(
                "[IncrementalCompilationCache] Ignoring untrusted cache at '\(cachePath)': \(reason)\n"
            )
            return
        case .trusted:
            break
        }

        // Refuse a cache whose on-disk tree contains an intermediate symlink
        // hop (KUU-806), even when the leaf itself looks regular to lstat.
        guard CacheSecurity.isSafeDirectory(at: cachePath) else {
            return
        }

        guard let digests = IncrementalCacheTrust.readIntegrityIndex(cachePath: cachePath) else {
            if fm.fileExists(atPath: cachePath + "/manifest.json") {
                Self.writeStderr(
                    "[IncrementalCompilationCache] Ignoring unauthenticated cache at '\(cachePath)'\n"
                )
            }
            return
        }
        trustedFileDigests = digests

        if let data = IncrementalCacheTrust.authenticatedFileData(
            cachePath: cachePath,
            relativePath: "manifest.json",
            index: digests
        ), let manifest = try? JSONDecoder().decode(CacheManifest.self, from: data),
           manifest.version == Self.supportedManifestVersion
        {
            for fp in manifest.fingerprints {
                previousFingerprints[fp.path] = fp
            }
            previousBuildConfigurationHash = manifest.buildConfigurationHash
            previousOutputArtifact = manifest.outputArtifact
        }

        if let data = IncrementalCacheTrust.authenticatedFileData(
            cachePath: cachePath,
            relativePath: "deps.json",
            index: digests
        ), let graph = try? DependencyGraph.deserialize(from: data) {
            previousDependencyGraph = graph
        }
    }


    public func computeCurrentFingerprints(for paths: [String], sourceManager: SourceManager) {
        currentFingerprints = [:]
        for path in paths {
            guard let fingerprint = computeCurrentFingerprint(for: path, sourceManager: sourceManager) else {
                continue
            }
            currentFingerprints[path] = fingerprint
        }
    }

    public func computeCurrentFingerprints(for paths: [String]) {
        currentFingerprints = [:]
        for path in paths {
            guard let fingerprint = computeCurrentFingerprint(for: path, sourceManager: nil) else {
                continue
            }
            currentFingerprints[path] = fingerprint
        }
    }

    public func changedFiles(allPaths: [String]) -> Set<String> {
        let requestedPaths = Set(allPaths)
        let paths = Array(requestedPaths.union(previousFingerprints.keys))
        var hashIDs: [String: UInt64] = [:]

        func contentHashID(for fingerprint: FileFingerprint?) -> UInt64 {
            guard let hash = fingerprint?.contentHash else { return 0 }
            if let existingID = hashIDs[hash] { return existingID }
            let nextID = UInt64(hashIDs.count) + 1
            hashIDs[hash] = nextID
            return nextID
        }

        var rows: [UInt64] = []
        rows.reserveCapacity(paths.count * 3)
        // Each row stores requested membership and the current and previous hash IDs. Zero means missing.
        for path in paths {
            rows.append(requestedPaths.contains(path) ? 1 : 0)
            rows.append(contentHashID(for: currentFingerprints[path]))
            rows.append(contentHashID(for: previousFingerprints[path]))
        }
        let result = requireLeanResult(LeanParser.runScan(IncrementalFileChangesInput(rows: rows)))
        return Set(result.positions.map { paths[Int($0)] })
    }

    public func recompilationSet(allPaths: [String], options: CompilerOptions? = nil) -> Set<String>? {
        if previousFingerprints.isEmpty {
            return nil
        }

        if let options,
           previousBuildConfigurationHash != configurationHash(for: options)
        {
            return nil
        }

        guard let depGraph = previousDependencyGraph else {
            return nil
        }

        let changed = changedFiles(allPaths: allPaths)
        if changed.isEmpty {
            return Set()
        }

        let recompFiles = depGraph.recompilationSet(
            changedFiles: changed,
            allFiles: allPaths
        )
        return Set(recompFiles)
    }

    public func restoreCachedOutput(for options: CompilerOptions) -> Bool {
        guard previousBuildConfigurationHash == configurationHash(for: options),
              let artifact = previousOutputArtifact
        else {
            return false
        }

        guard let rootFD = CacheSecurity.openSafeDirectory(at: cachePath, allowCreate: false) else {
            return false
        }
        defer { close(rootFD) }

        guard let sourcePath = CacheSecurity.validateContainedArtifactPath(
            cacheRootFD: rootFD,
            cachePath: cachePath,
            relativePath: artifact.relativePath,
            expectedKind: artifact.kind
        ) else {
            return false
        }

        // Re-verify the artifact bytes against the authenticated index at
        // restore time so content swapped in after the state load is caught.
        guard let digests = trustedFileDigests,
              IncrementalCacheTrust.verifyArtifact(
                  cachePath: cachePath,
                  artifact: artifact,
                  index: digests
              )
        else {
            return false
        }

        let destinationPath = Self.outputArtifactPath(for: options)
        let normalizedSource = URL(fileURLWithPath: sourcePath).standardizedFileURL.path
        let normalizedDest = URL(fileURLWithPath: destinationPath).standardizedFileURL.path
        if normalizedSource == normalizedDest {
            return true
        }

        let fm = FileManager.default
        let destinationURL = URL(fileURLWithPath: destinationPath)
        let parent = destinationURL.deletingLastPathComponent().path
        let tempDestinationPath = destinationPath + ".tmp.\(UUID().uuidString)"

        do {
            try fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
            try? fm.removeItem(atPath: tempDestinationPath)
            try fm.copyItem(atPath: sourcePath, toPath: tempDestinationPath)
            if fm.fileExists(atPath: destinationPath) {
                try fm.removeItem(atPath: destinationPath)
            }
            try fm.moveItem(atPath: tempDestinationPath, toPath: destinationPath)
            return true
        } catch {
            try? fm.removeItem(atPath: tempDestinationPath)
            let message = "[IncrementalCompilationCache] Failed to restore cached output at '\(cachePath)': \(error)\n"
            if let data = message.data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
            return false
        }
    }

    public var hasPreviousCache: Bool {
        !previousFingerprints.isEmpty
    }

    public var dependencyGraph: DependencyGraph? {
        previousDependencyGraph
    }

    public func buildConfigurationHash(for options: CompilerOptions) -> String {
        configurationHash(for: options)
    }

    public func loadFrontendState(for options: CompilerOptions) -> IncrementalFrontendState? {
        let buildHash = configurationHash(for: options)
        guard previousBuildConfigurationHash == buildHash else {
            return nil
        }
        guard CacheSecurity.isSafeDirectory(at: cachePath),
              let digests = trustedFileDigests,
              let data = IncrementalCacheTrust.authenticatedFileData(
                  cachePath: cachePath,
                  relativePath: "frontend.json",
                  index: digests
              )
        else {
            return nil
        }
        guard let state = try? JSONDecoder().decode(IncrementalFrontendState.self, from: data),
              state.version == IncrementalFrontendState.supportedVersion,
              state.buildConfigurationHash == buildHash
        else {
            return nil
        }
        return state
    }

    public func loadPersistedDiagnostics() -> [Diagnostic] {
        guard let digests = trustedFileDigests,
              let data = IncrementalCacheTrust.authenticatedFileData(
                  cachePath: cachePath,
                  relativePath: Self.persistedDiagnosticsName,
                  index: digests
              ),
              let stored = try? JSONDecoder().decode([PersistedDiagnostic].self, from: data)
        else {
            return []
        }
        return stored.compactMap { $0.diagnostic() }
    }


    public func saveState(
        dependencyGraph: DependencyGraph,
        options: CompilerOptions? = nil,
        frontendState: IncrementalFrontendState? = nil,
        diagnostics: [Diagnostic] = []
    ) {
        let save = {
            self.saveStateUnlocked(
                dependencyGraph: dependencyGraph,
                options: options,
                frontendState: frontendState,
                diagnostics: diagnostics
            )
        }
        guard let managedCache else {
            save()
            return
        }
        managedCache.withLock(repairPermissions: true) { rootFD in
            save()
            managedCache.prune(in: rootFD)
        }
    }

    @discardableResult
    func withCacheLock<Result>(_ body: () -> Result) -> Result? {
        guard let managedCache else { return body() }
        return managedCache.withLock { _ in body() }
    }

    func pruneManagedNamespaces() {
        guard let managedCache else { return }
        managedCache.withLock { managedCache.prune(in: $0) }
    }

    private func saveStateUnlocked(
        dependencyGraph: DependencyGraph,
        options: CompilerOptions?,
        frontendState: IncrementalFrontendState?,
        diagnostics: [Diagnostic]
    ) {
        let fm = FileManager.default

        guard IncrementalCacheTrust.ensureSecureLocation(
            cachePath: cachePath,
            managedAncestorBase: managedAncestorBase
        ) else {
            Self.writeStderr(
                "[IncrementalCompilationCache] Skipping cache save at untrusted location '\(cachePath)'\n"
            )
            return
        }
        guard let rootFD = CacheSecurity.openSafeDirectory(at: cachePath, allowCreate: true) else {
            Self.writeStderr(
                "[IncrementalCompilationCache] Insecure or inaccessible cache directory at '\(cachePath)'\n"
            )
            return
        }
        defer { close(rootFD) }

        do {
            let fingerprints = currentFingerprints.values.sorted(by: { $0.path < $1.path })
            let cachedArtifact = options.flatMap {
                cacheOutputArtifact(for: $0, rootFD: rootFD, fileManager: fm)
            }
            if let options {
                pruneArtifactGenerations(
                    rootFD: rootFD, keeping: configurationHash(for: options)
                )
            }
            let manifest = CacheManifest(
                version: 1,
                fingerprints: Array(fingerprints),
                buildConfigurationHash: options.map(configurationHash(for:)),
                outputArtifact: cachedArtifact
            )
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.sortedKeys, .prettyPrinted]
            let compactEncoder = JSONEncoder()
            compactEncoder.outputFormatting = [.sortedKeys]
            let manifestData = try encoder.encode(manifest)
            guard CacheSecurity.writeAtomicFile(in: rootFD, filename: "manifest.json", data: manifestData) else {
                return
            }

            let depsData = try dependencyGraph.serialize()
            guard CacheSecurity.writeAtomicFile(in: rootFD, filename: "deps.json", data: depsData) else {
                return
            }

            if let frontendState {
                // PropertyListEncoder(binary) is pathologically slow on the
                // deeply nested AST state (generic wrapGeneric recursion) —
                // JSON stays the frontend-state format.
                let frontendData = try compactEncoder.encode(frontendState)
                guard CacheSecurity.writeAtomicFile(in: rootFD, filename: "frontend.json", data: frontendData) else {
                    return
                }
            } else {
                CacheSecurity.removeEntryIfPresent(in: rootFD, name: "frontend.json")
            }

            let persisted = diagnostics
                .filter { $0.severity != .error }
                .prefix(Self.maxPersistedDiagnostics)
                .map(PersistedDiagnostic.init)
            if !persisted.isEmpty {
                let diagnosticsData = try encoder.encode(persisted)
                guard CacheSecurity.writeAtomicFile(
                    in: rootFD, filename: Self.persistedDiagnosticsName, data: diagnosticsData
                ) else {
                    return
                }
            } else {
                CacheSecurity.removeEntryIfPresent(in: rootFD, name: Self.persistedDiagnosticsName)
            }

            // Publish the authenticated index last so the new state is only
            // trusted once every file on disk matches it.
            guard let digests = IncrementalCacheTrust.writeIntegrityIndex(cachePath: cachePath) else {
                Self.writeStderr(
                    "[IncrementalCompilationCache] Failed to authenticate cache at '\(cachePath)'\n"
                )
                return
            }
            trustedFileDigests = digests

            previousFingerprints = currentFingerprints
            previousBuildConfigurationHash = manifest.buildConfigurationHash
            previousOutputArtifact = manifest.outputArtifact
            previousDependencyGraph = dependencyGraph
        } catch {
            let message = "[IncrementalCompilationCache] Failed to save cache at '\(cachePath)': \(error)\n"
            if let data = message.data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
        }
    }

    private func computeCurrentFingerprint(for path: String, sourceManager: SourceManager?) -> FileFingerprint? {
        if let sourceManager, let fileID = sourceManager.fileID(forPath: path) {
            let contents = sourceManager.contents(of: fileID)
            return FileFingerprint.compute(for: path, contents: contents)
        }
        return FileFingerprint.compute(for: path)
    }

    private func cacheOutputArtifact(
        for options: CompilerOptions,
        rootFD: Int32,
        fileManager fm: FileManager
    ) -> CachedOutputArtifact? {
        let sourcePath = Self.outputArtifactPath(for: options)
        var isDirectory = ObjCBool(false)
        guard fm.fileExists(atPath: sourcePath, isDirectory: &isDirectory) else {
            return nil
        }

        let buildHash = configurationHash(for: options)
        guard let artifactsFD = CacheSecurity.openSubdirectory(in: rootFD, name: "artifacts", allowCreate: true) else {
            return nil
        }
        defer { close(artifactsFD) }

        guard let hashFD = CacheSecurity.openSubdirectory(in: artifactsFD, name: buildHash, allowCreate: true) else {
            return nil
        }
        defer { close(hashFD) }

        CacheSecurity.removeEntryIfPresent(in: hashFD, name: "output")

        let relativePath = "artifacts/\(buildHash)/output"
        let hashDirPath = cachePath + "/artifacts/" + buildHash
        let tempDestinationPath = hashDirPath + "/output.tmp.\(UUID().uuidString)"

        do {
            try fm.copyItem(atPath: sourcePath, toPath: tempDestinationPath)
            let tmpName = URL(fileURLWithPath: tempDestinationPath).lastPathComponent
            if renameat(hashFD, tmpName, hashFD, "output") != 0 {
                try? fm.removeItem(atPath: tempDestinationPath)
                return nil
            }
            return CachedOutputArtifact(
                kind: isDirectory.boolValue ? .directory : .file,
                relativePath: relativePath
            )
        } catch {
            try? fm.removeItem(atPath: tempDestinationPath)
            let message = "[IncrementalCompilationCache] Failed to cache output artifact at '\(cachePath)': \(error)\n"
            if let data = message.data(using: .utf8) {
                FileHandle.standardError.write(data)
            }
            return nil
        }
    }

    private static func writeStderr(_ message: String) {
        if let data = message.data(using: .utf8) {
            FileHandle.standardError.write(data)
        }
    }

    /// Shared with the driver's writers: when the two spelled `--emit kir`
    /// paths differently, `-o out.kir` wrote `out.kir.kir` while the cache
    /// looked for `out.kir`, so the artifact was never cached or restored.
    static func outputArtifactPath(for options: CompilerOptions) -> String {
        switch options.emit {
        case .kirDump:
            outputPath(base: options.outputPath, defaultExtension: "kir")
        case .llvmIR:
            outputPath(base: options.outputPath, defaultExtension: "ll")
        case .object:
            outputPath(base: options.outputPath, defaultExtension: "o")
        case .executable:
            options.outputPath
        case .jvmClass, .jvmJar, .dex, .apk:
            options.outputPath
        case .library:
            options.outputPath.hasSuffix(".kklib") ? options.outputPath : options.outputPath + ".kklib"
        }
    }

    private static func outputPath(base: String, defaultExtension: String) -> String {
        let fileURL = URL(fileURLWithPath: base)
        if fileURL.pathExtension.isEmpty {
            return fileURL.appendingPathExtension(defaultExtension).path
        }
        return base
    }

    private static func buildConfigurationHash(for options: CompilerOptions) -> String {
        let stdlibManifestHash: String
        if let artifactPath = options.stdlibLibraryPath {
            // Hash the manifest advertised by the selected artifact, rather
            // than only the compiler's bundled hash. This prevents a cache hit
            // when a caller replaces the artifact at the same path.
            let manifestPath = URL(fileURLWithPath: artifactPath)
                .appendingPathComponent("manifest.json")
            if let data = try? Data(contentsOf: manifestPath),
               let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let hash = object["stdlibManifestHash"] as? String,
               !hash.isEmpty
            {
                stdlibManifestHash = hash
            } else {
                stdlibManifestHash = "missing"
            }
        } else if options.includeStdlib || options.stdlibOnly {
            stdlibManifestHash = BundledStdlib.manifestHash(profile: options.stdlibProfile)
        } else {
            stdlibManifestHash = ""
        }
        let config = IncrementalBuildConfiguration(
            schemaVersion: IncrementalFrontendState.supportedVersion,
            environmentFingerprint: environmentFingerprint(for: options),
            moduleName: options.moduleName,
            inputPaths: options.inputs,
            emit: options.emit.rawValue,
            searchPaths: options.effectiveLibrarySearchPaths,
            libraryPaths: options.libraryPaths,
            linkLibraries: options.linkLibraries,
            target: IncrementalTargetTriple(
                arch: options.target.arch,
                vendor: options.target.vendor,
                os: options.target.os,
                osVersion: options.target.osVersion
            ),
            optLevel: options.optLevel.rawValue,
            debugInfo: options.debugInfo,
            frontendFlags: options.frontendFlags.filter(Self.isOutputAffectingFrontendFlag),
            irFlags: options.irFlags,
            runtimeFlags: options.runtimeFlags,
            stdlibOnly: options.stdlibOnly,
            stdlibLibraryPath: options.stdlibLibraryPath,
            stdlibManifestHash: stdlibManifestHash,
            // The profile changes import validation and diagnostics even when
            // the same artifact is reused, so it must key the cached output.
            stdlibProfile: options.stdlibProfile.rawValue,
            entryPointFQName: options.entryPointFQName
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let data = (try? encoder.encode(config)) ?? Data()
        return StableFNV1a64.hex(String(decoding: data, as: UTF8.self))
    }

    private static func isOutputAffectingFrontendFlag(_ flag: String) -> Bool {
        flag != "incremental" && flag != "no-incremental"
            && flag != "incremental-stats"
            && flag != "time-phases" && !flag.hasPrefix("jobs=")
    }

    private static func environmentFingerprint(for options: CompilerOptions) -> [String] {
        var parts = IncrementalEnvironmentFingerprint.fingerprint(
            for: options,
            environment: ProcessInfo.processInfo.environment
        )
        if let provider = environmentFingerprintProvider {
            parts.append(contentsOf: provider(options))
        }
        return parts
    }

    private static let maxPersistedDiagnostics = 512
    private static let persistedDiagnosticsName = "diagnostics.json"
    private static let statsFileName = "stats.json"

    private static let maxArtifactGenerations = 8
    private static let minArtifactGenerationAge: TimeInterval = 60

    private func pruneArtifactGenerations(rootFD: Int32, keeping buildHash: String) {
        guard let artifactsFD = CacheSecurity.openSubdirectory(
            in: rootFD, name: "artifacts", allowCreate: false
        ) else {
            return
        }
        defer { close(artifactsFD) }

        let artifactsPath = cachePath + "/artifacts"
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: artifactsPath),
              entries.count > Self.maxArtifactGenerations
        else {
            return
        }
        let now = Date()
        var generations: [(name: String, mtime: Date)] = []
        for entry in entries {
            var info = stat()
            guard fstatat(artifactsFD, entry, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
                  let mtime = try? fm.attributesOfItem(
                      atPath: artifactsPath + "/" + entry
                  )[.modificationDate] as? Date
            else {
                continue
            }
            generations.append((name: entry, mtime: mtime))
        }
        guard let deletionIndices = LeanParser.artifactGenerationDeletionIndices(
            modificationTimes: generations.map(\.mtime),
            currentIndex: generations.firstIndex { $0.name == buildHash },
            maxGenerations: Self.maxArtifactGenerations,
            minimumAge: Self.minArtifactGenerationAge,
            now: now
        ) else {
            return
        }
        for index in deletionIndices {
            CacheSecurity.removeEntryIfPresent(in: artifactsFD, name: generations[index].name)
        }
    }

    func recordOutcome(_ outcome: IncrementalRunOutcome) {
        var stats = readStats() ?? IncrementalStats()
        stats.runs += 1
        switch outcome {
        case .restored:
            stats.restoredOutputs += 1
        case .partial:
            stats.partialReuses += 1
        case .full:
            stats.fullBuilds += 1
        }
        stats.lastRunNanos = Int64(Date().timeIntervalSince1970 * 1_000_000_000)
        guard IncrementalCacheTrust.ensureSecureLocation(
            cachePath: cachePath,
            managedAncestorBase: managedAncestorBase
        ), let rootFD = CacheSecurity.openSafeDirectory(at: cachePath, allowCreate: true),
              let data = try? JSONEncoder().encode(stats)
        else {
            return
        }
        defer { close(rootFD) }
        _ = CacheSecurity.writeAtomicFile(in: rootFD, filename: Self.statsFileName, data: data)
    }

    private func readStats() -> IncrementalStats? {
        let path = cachePath + "/" + Self.statsFileName
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else {
            return nil
        }
        return try? JSONDecoder().decode(IncrementalStats.self, from: data)
    }

    func incrementalStatsSummary() -> String {
        guard let stats = readStats() else {
            return "incremental: no recorded runs"
        }
        let hits = stats.restoredOutputs + stats.partialReuses
        let hitRate = stats.runs > 0 ? 100 * hits / stats.runs : 0
        return "incremental: runs=\(stats.runs) restored=\(stats.restoredOutputs)"
            + " partial=\(stats.partialReuses) full=\(stats.fullBuilds)"
            + " hit-rate=\(hitRate)%"
    }

}


struct CacheManifest: Codable {
    let version: Int
    let fingerprints: [FileFingerprint]
    let buildConfigurationHash: String?
    let outputArtifact: CachedOutputArtifact?

    init(
        version: Int,
        fingerprints: [FileFingerprint],
        buildConfigurationHash: String? = nil,
        outputArtifact: CachedOutputArtifact? = nil
    ) {
        self.version = version
        self.fingerprints = fingerprints
        self.buildConfigurationHash = buildConfigurationHash
        self.outputArtifact = outputArtifact
    }
}

struct CachedOutputArtifact: Codable, Equatable {
    let kind: CachedOutputArtifactKind
    let relativePath: String
}

enum CachedOutputArtifactKind: String, Codable {
    case file
    case directory
}

private struct IncrementalBuildConfiguration: Encodable {
    let schemaVersion: Int
    let environmentFingerprint: [String]
    let moduleName: String
    let inputPaths: [String]
    let emit: String
    let searchPaths: [String]
    let libraryPaths: [String]
    let linkLibraries: [String]
    let target: IncrementalTargetTriple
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
}

private struct IncrementalTargetTriple: Encodable {
    let arch: String
    let vendor: String
    let os: String
    let osVersion: String?
}

enum IncrementalRunOutcome: String, Codable {
    case restored
    case partial
    case full
}

struct IncrementalStats: Codable {
    var runs = 0
    var restoredOutputs = 0
    var partialReuses = 0
    var fullBuilds = 0
    var lastRunNanos: Int64 = 0
}

private struct PersistedDiagnostic: Codable {
    var severity: String
    var code: String
    var message: String
    var primaryRange: SourceRange?
    var secondaryRanges: [SourceRange]

    init(_ diagnostic: Diagnostic) {
        severity = switch diagnostic.severity {
        case .error: "error"
        case .warning: "warning"
        case .note: "note"
        case .info: "info"
        }
        code = diagnostic.code
        message = diagnostic.message
        primaryRange = diagnostic.primaryRange
        secondaryRanges = diagnostic.secondaryRanges
    }

    func diagnostic() -> Diagnostic? {
        let severityValue: DiagnosticSeverity
        switch severity {
        case "error": severityValue = .error
        case "warning": severityValue = .warning
        case "note": severityValue = .note
        case "info": severityValue = .info
        default: return nil
        }
        return Diagnostic(
            severity: severityValue,
            code: code,
            message: message,
            primaryRange: primaryRange,
            secondaryRanges: secondaryRanges
        )
    }
}


enum CacheSecurity {
    static func isOwnerAndModeSecure(st: stat) -> Bool {
        guard st.st_uid == geteuid() else { return false }
        guard (st.st_mode & (mode_t(S_IWGRP) | mode_t(S_IWOTH))) == 0 else { return false }
        return true
    }

    static func openSafeDirectory(at path: String, allowCreate: Bool) -> Int32? {
        let fm = FileManager.default
        if !fm.fileExists(atPath: path) {
            guard allowCreate else { return nil }
            do {
                try fm.createDirectory(atPath: path, withIntermediateDirectories: true)
                chmod(path, 0o700)
            } catch {
                return nil
            }
        }

        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { return nil }
        guard (st.st_mode & mode_t(S_IFMT)) != mode_t(S_IFLNK) else { return nil }
        guard isOwnerAndModeSecure(st: st) else { return nil }

        let fd = open(path, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard fd >= 0 else { return nil }

        var fst = stat()
        guard fstat(fd, &fst) == 0 else {
            close(fd)
            return nil
        }
        guard (fst.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            close(fd)
            return nil
        }
        guard isOwnerAndModeSecure(st: fst) else {
            close(fd)
            return nil
        }
        guard fst.st_dev == st.st_dev, fst.st_ino == st.st_ino else {
            close(fd)
            return nil
        }

        return fd
    }

    static func isSafeDirectory(at path: String) -> Bool {
        guard let fd = openSafeDirectory(at: path, allowCreate: false) else {
            return false
        }
        close(fd)
        return true
    }

    static func openSubdirectory(in parentFD: Int32, name: String, allowCreate: Bool) -> Int32? {
        guard !name.isEmpty, name != ".", name != "..", !name.contains("/") else {
            return nil
        }

        if allowCreate {
            if mkdirat(parentFD, name, 0o700) != 0 && errno != EEXIST {
                return nil
            }
        }

        let fd = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard fd >= 0 else { return nil }

        var st = stat()
        guard fstat(fd, &st) == 0 else {
            close(fd)
            return nil
        }
        guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else {
            close(fd)
            return nil
        }
        guard isOwnerAndModeSecure(st: st) else {
            close(fd)
            return nil
        }

        return fd
    }


    static func writeAtomicFile(in parentFD: Int32, filename: String, data: Data) -> Bool {
        guard !filename.isEmpty, filename != ".", filename != "..", !filename.contains("/") else {
            return false
        }
        let tmpName = "\(filename).tmp.\(UUID().uuidString)"
        let fd = openat(parentFD, tmpName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard fd >= 0 else { return false }

        var writtenAll = true
        data.withUnsafeBytes { rawBuffer in
            guard let baseAddress = rawBuffer.baseAddress else { return }
            var remaining = rawBuffer.count
            var offset = 0
            while remaining > 0 {
                let count = write(fd, baseAddress.advanced(by: offset), remaining)
                if count <= 0 {
                    writtenAll = false
                    break
                }
                remaining -= count
                offset += count
            }
        }
        close(fd)

        guard writtenAll else {
            unlinkat(parentFD, tmpName, 0)
            return false
        }

        if renameat(parentFD, tmpName, parentFD, filename) != 0 {
            unlinkat(parentFD, tmpName, 0)
            return false
        }
        return true
    }

    static func verifyNoSymlinksRecursively(dirFD: Int32) -> Bool {
        let dupFD = dup(dirFD)
        guard dupFD >= 0 else { return false }
        guard let dir = fdopendir(dupFD) else {
            close(dupFD)
            return false
        }
        defer { closedir(dir) }

        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 1) { cStr in
                    String(cString: cStr)
                }
            }
            if name == "." || name == ".." {
                continue
            }

            var st = stat()
            guard fstatat(dirFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
                return false
            }
            if (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFLNK) {
                return false
            }
            guard isOwnerAndModeSecure(st: st) else {
                return false
            }
            if (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) {
                let subFD = openat(dirFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard subFD >= 0 else { return false }
                defer { close(subFD) }
                if !verifyNoSymlinksRecursively(dirFD: subFD) {
                    return false
                }
            }
        }
        return true
    }

    @discardableResult
    static func removeEntryIfPresent(in parentFD: Int32, name: String) -> Bool {
        var st = stat()
        guard fstatat(parentFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            return errno == ENOENT
        }
        if (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) {
            let dirFD = openat(parentFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            if dirFD >= 0 {
                removeDirectoryContentsRecursively(dirFD: dirFD)
                close(dirFD)
            }
            return unlinkat(parentFD, name, AT_REMOVEDIR) == 0
        }
        return unlinkat(parentFD, name, 0) == 0
    }

    private static func removeDirectoryContentsRecursively(dirFD: Int32) {
        let dupFD = dup(dirFD)
        guard dupFD >= 0 else { return }
        guard let dir = fdopendir(dupFD) else {
            close(dupFD)
            return
        }
        defer { closedir(dir) }

        while let entry = readdir(dir) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { ptr in
                ptr.withMemoryRebound(to: CChar.self, capacity: 1) { cStr in
                    String(cString: cStr)
                }
            }
            if name == "." || name == ".." {
                continue
            }

            var st = stat()
            guard fstatat(dirFD, name, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
                continue
            }
            if (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) {
                let subFD = openat(dirFD, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                if subFD >= 0 {
                    removeDirectoryContentsRecursively(dirFD: subFD)
                    close(subFD)
                }
                unlinkat(dirFD, name, AT_REMOVEDIR)
            } else {
                unlinkat(dirFD, name, 0)
            }
        }
    }

    static func validateContainedArtifactPath(
        cacheRootFD: Int32,
        cachePath: String,
        relativePath: String,
        expectedKind: CachedOutputArtifactKind
    ) -> String? {
        guard !relativePath.isEmpty, !relativePath.hasPrefix("/") else {
            return nil
        }
        let components = relativePath.components(separatedBy: "/")
        guard !components.isEmpty else { return nil }
        for comp in components {
            guard !comp.isEmpty, comp != ".", comp != ".." else { return nil }
        }

        var currentFD = cacheRootFD
        var fdsToClose: [Int32] = []
        defer {
            for fd in fdsToClose {
                close(fd)
            }
        }

        if components.count > 1 {
            for comp in components.dropLast() {
                let nextFD = openat(currentFD, comp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard nextFD >= 0 else { return nil }
                fdsToClose.append(nextFD)

                var st = stat()
                guard fstat(nextFD, &st) == 0 else { return nil }
                guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { return nil }
                guard isOwnerAndModeSecure(st: st) else { return nil }

                currentFD = nextFD
            }
        }

        let lastComp = components.last!
        var st = stat()
        guard fstatat(currentFD, lastComp, &st, AT_SYMLINK_NOFOLLOW) == 0 else {
            return nil
        }
        guard (st.st_mode & mode_t(S_IFMT)) != mode_t(S_IFLNK) else {
            return nil
        }
        guard isOwnerAndModeSecure(st: st) else {
            return nil
        }

        switch expectedKind {
        case .file:
            guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG) else { return nil }
        case .directory:
            guard (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { return nil }
            let dirFD = openat(currentFD, lastComp, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
            guard dirFD >= 0 else { return nil }
            defer { close(dirFD) }
            guard verifyNoSymlinksRecursively(dirFD: dirFD) else { return nil }
        }

        return cachePath + "/" + relativePath
    }
}
