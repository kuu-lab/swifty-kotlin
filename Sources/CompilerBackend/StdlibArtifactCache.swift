import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// directory is intended for sandboxes and test isolation. Each target, bundled-source hash, and
/// compiler fingerprint gets its own cache path, so another worktree cannot
/// replace an artifact after a compiler has resolved its path. An advisory
/// lock prevents parallel first launches for the same cache key from
/// publishing a partial `.kklib`; each build stages under a unique
/// `.building-*` path and only a fully validated artifact is moved into place.
public enum StdlibArtifactCache {
    public enum Error: Swift.Error, CustomStringConvertible {
        case explicitArtifactInvalid(path: String, reason: String)
        case cacheDirectoryUnavailable
        case insecureCacheDirectory(path: String)
        case insecureLockFile(path: String)
        case lockFileCreateFailed(path: String, errno: Int32)
        case lockFailed(path: String, errno: Int32)
        case artifactInvalid(path: String, reason: String)
        case buildFailed(String)

        public var description: String {
            switch self {
            case let .explicitArtifactInvalid(path, reason):
                return "KSWIFTK_STDLIB_LIBRARY '\(path)' is not a compatible stdlib artifact: \(reason)"
            case .cacheDirectoryUnavailable:
                return "The user's standard caches directory is unavailable"
            case let .insecureCacheDirectory(path):
                return "Refusing insecure stdlib cache directory '\(path)'"
            case let .insecureLockFile(path):
                return "Refusing insecure stdlib cache lock '\(path)'"
            case let .lockFileCreateFailed(path, errno):
                return "Could not create stdlib cache lock '\(path)': errno \(errno)"
            case let .lockFailed(path, errno):
                return "Could not acquire stdlib cache lock '\(path)': errno \(errno)"
            case let .artifactInvalid(path, reason):
                return "Generated stdlib artifact '\(path)' is invalid: \(reason)"
            case let .buildFailed(message):
                return "stdlib-only artifact build failed: \(message)"
            }
        }
    }

    private static let artifactLayoutVersion = "prelinked-runtime-v1-kkmi-v\(BundledDeclarationIndex.precomputedMemberIndexFormatVersion)"
    private static let kotlinLanguageVersion = "2.4.20"
    private static let compilerVersion = CompilerBuildInfo.version

    public static func resolveOrBuild(
        target: TargetTriple,
        profile: StdlibProfile = .full
    ) throws -> String {
        let fileManager = FileManager.default
        let environment = ProcessInfo.processInfo.environment
        return try resolveOrBuild(
            target: target,
            profile: profile,
            environment: environment,
            fileManager: fileManager
        )
    }

    static func resolveOrBuild(
        target: TargetTriple,
        profile: StdlibProfile,
        environment: [String: String],
        fileManager: FileManager = .default
    ) throws -> String {
        return try resolveOrBuildWithPlan(
            explicitArtifactPath: environment["KSWIFTK_STDLIB_LIBRARY"],
            fileManager: fileManager,
            packagedCandidatePaths: { packagedArtifactCandidates(profile: profile) },
            validateArtifact: { validateArtifact(at: $0, target: target, profile: profile) },
            cacheDirectory: {
                if let override = environment["KSWIFTK_STDLIB_CACHE_DIR"], !override.isEmpty {
                    return URL(fileURLWithPath: override)
                }
                return fileManager.urls(for: .cachesDirectory, in: .userDomainMask).first
            },
            buildFromCache: { cacheDirectory in
                try resolveOrBuildCached(
                    target: target,
                    cacheDirectory: cacheDirectory,
                    fileManager: fileManager,
                    profile: profile
                ) { outputBase in
                    try StdlibArtifactBuilder.build(
                        outputBase: outputBase,
                        target: target,
                        includeRuntimePrelink: true,
                        profile: profile
                    )
                }
            }
        )
    }

    package static func resolveOrBuildWithPlan(
        explicitArtifactPath: String?,
        fileManager: FileManager,
        packagedCandidatePaths: () -> [String],
        validateArtifact: (String) -> ValidationResult,
        cacheDirectory: () -> URL?,
        buildFromCache: (URL) throws -> String
    ) throws -> String {
        let explicitPath = explicitArtifactPath.flatMap { $0.isEmpty ? nil : $0 }
        var explicitStatus: LeanStdlibExplicitArtifactStatus = explicitPath == nil ? .absent : .pending
        var explicitFailureReason: String?
        var packagedCandidates: [String] = []
        var packagedCandidatesLoaded = false
        var packagedStatuses: [LeanStdlibPackagedArtifactStatus] = []
        var cacheStatus: LeanStdlibCacheDirectoryStatus = .pending
        var resolvedCacheDirectory: URL?

        while true {
            let action = LeanStdlibArtifactResolutionPlanner.nextAction(
                explicitStatus: explicitStatus,
                candidateCount: packagedCandidatesLoaded ? packagedCandidates.count : nil,
                packageStatuses: packagedStatuses,
                cacheStatus: cacheStatus
            )
            switch action {
            case .invalidInput:
                throw Error.buildFailed("Lean returned an invalid stdlib artifact resolution action")
            case .inspectExplicit:
                guard let explicitPath else {
                    throw Error.buildFailed("Lean requested validation for an absent explicit stdlib artifact")
                }
                switch validateArtifact(explicitPath) {
                case .valid:
                    explicitStatus = .valid
                case let .invalid(reason):
                    explicitStatus = .invalid
                    explicitFailureReason = reason
                }
            case .useExplicit:
                guard let explicitPath else {
                    throw Error.buildFailed("Lean selected an absent explicit stdlib artifact")
                }
                return normalizedPath(explicitPath)
            case .rejectExplicit:
                guard let explicitPath else {
                    throw Error.buildFailed("Lean rejected an absent explicit stdlib artifact")
                }
                throw Error.explicitArtifactInvalid(
                    path: explicitPath,
                    reason: explicitFailureReason ?? "artifact validation failed"
                )
            case .loadPackagedCandidates:
                packagedCandidates = packagedCandidatePaths()
                packagedCandidatesLoaded = true
            case let .inspectPackaged(index):
                guard packagedCandidates.indices.contains(index) else {
                    throw Error.buildFailed("Lean selected an unavailable packaged stdlib candidate")
                }
                let candidate = packagedCandidates[index]
                if !fileManager.fileExists(atPath: candidate) {
                    packagedStatuses.append(.missing)
                } else if case .valid = validateArtifact(candidate) {
                    packagedStatuses.append(.valid)
                } else {
                    packagedStatuses.append(.invalid)
                }
            case let .usePackaged(index):
                guard packagedCandidates.indices.contains(index) else {
                    throw Error.buildFailed("Lean selected an unavailable packaged stdlib candidate")
                }
                return normalizedPath(packagedCandidates[index])
            case .resolveCacheDirectory:
                resolvedCacheDirectory = cacheDirectory()
                cacheStatus = resolvedCacheDirectory == nil ? .unavailable : .available
            case .buildFromCache:
                guard let resolvedCacheDirectory else { throw Error.cacheDirectoryUnavailable }
                return try buildFromCache(resolvedCacheDirectory)
            case .cacheUnavailable:
                throw Error.cacheDirectoryUnavailable
            }
        }
    }

    static func resolveOrBuildCached(
        target: TargetTriple,
        cacheDirectory: URL,
        fileManager: FileManager = .default,
        profile: StdlibProfile = .full,
        builder: (_ outputBase: String) throws -> String
    ) throws -> String {
        try resolveOrBuildCached(
            target: target,
            cacheDirectory: cacheDirectory,
            fileManager: fileManager,
            compilerFingerprint: CompilerImageIdentity.processFingerprint(for: target),
            profile: profile,
            builder: builder
        )
    }

    /// this method returns. The builder receives a private output-base path
    /// and must return the `.kklib` directory it produced there; it is injected
    /// so tests can exercise the locking, staging, and recovery paths without
    /// paying for a real stdlib build.
    /// Recovery contract: a build that is killed or fails midway can only
    /// leave its own uniquely-named staging tree behind — never a partially
    /// published `KSwiftKStdlib.kklib` — and a cached artifact that fails
    /// validation (e.g. inline-KIR blobs deleted out from under it) is
    /// rebuilt instead of being handed to a compile that would fail later
    /// with KSWIFTK-LIB-0019 or missing link symbols.
    static func resolveOrBuildCached(
        target: TargetTriple,
        cacheDirectory: URL,
        fileManager: FileManager = .default,
        compilerFingerprint: String?,
        profile: StdlibProfile = .full,
        builder: (_ outputBase: String) throws -> String
    ) throws -> String {
        let cacheFingerprint = compilerFingerprint.flatMap {
            CompilerImageIdentity.targetFingerprint($0, target: target, profile: profile)
        } ?? "unavailable-\(UUID().uuidString)"
        let artifactURL = cacheArtifactURL(
            for: target,
            cacheDirectory: cacheDirectory,
            stdlibManifestHash: BundledStdlib.manifestHash(profile: profile, forWasmTarget: target.isWasm),
            compilerFingerprint: cacheFingerprint,
            profile: profile
        )
        let artifactPath = artifactURL.path
        let lockPath = artifactPath + ".lock"
        // Verify each managed directory before creating its children. A
        // permissive or symlinked ancestor would otherwise undermine the lock.
        let cacheRoot = cacheDirectory.appendingPathComponent("kswiftk", isDirectory: true)
        let stdlibRoot = cacheRoot.appendingPathComponent("stdlib", isDirectory: true)
        for directory in [cacheDirectory, cacheRoot, stdlibRoot, artifactURL.deletingLastPathComponent()] {
            try prepareOwnedCacheDirectory(at: directory, fileManager: fileManager)
        }

        return try withFileLock(at: lockPath) {
            func isReusable(_ path: String) -> Bool {
                if case .valid = validateArtifact(at: path, target: target, profile: profile) {
                    return true
                }
                return false
            }
            if isReusable(artifactPath) { return artifactPath }

            removeStaleStagingDirectories(artifactPath: artifactPath, fileManager: fileManager)

            // Stage each build under a per-attempt path: an interrupted build
            // leaves an inert partial tree that is never published, and no
            // other process ever shares or deletes this staging path.
            let buildingBase = artifactPath + ".building-\(getpid())-\(UUID().uuidString)"
            let buildingArtifactPath = buildingBase + ".kklib"

            let builtArtifactPath: String
            do {
                builtArtifactPath = try builder(buildingBase)
            } catch {
                try? fileManager.removeItem(atPath: buildingBase)
                try? fileManager.removeItem(atPath: buildingArtifactPath)
                throw Error.buildFailed(String(describing: error))
            }

            // The first invalid result is authoritative for this staging
            // attempt; do not re-read a possibly changing artifact for its reason.
            if case let .invalid(reason) = validateArtifact(at: builtArtifactPath, target: target, profile: profile) {
                try? fileManager.removeItem(atPath: buildingBase)
                try? fileManager.removeItem(atPath: builtArtifactPath)
                throw Error.artifactInvalid(
                    path: builtArtifactPath,
                    reason: reason
                )
            }

            if fileManager.fileExists(atPath: artifactPath) {
                try? fileManager.removeItem(atPath: artifactPath)
            }
            do {
                try fileManager.moveItem(atPath: builtArtifactPath, toPath: artifactPath)
            } catch {
                // Unreachable while the lock holds, but a deleted or recreated
                // lock file can split the critical section and let another
                // builder publish first. Prefer whatever landed when it
                // validates instead of reporting a spurious failure.
                if isReusable(artifactPath) {
                    try? fileManager.removeItem(atPath: buildingBase)
                    try? fileManager.removeItem(atPath: builtArtifactPath)
                    return artifactPath
                }
                try? fileManager.removeItem(atPath: buildingBase)
                try? fileManager.removeItem(atPath: builtArtifactPath)
                throw Error.buildFailed(
                    "could not publish the stdlib artifact: \(error.localizedDescription)"
                )
            }
            return artifactPath
        }
    }

    /// `KSWIFTK_STDLIB_LIBRARY` is handled separately because it is explicit
    /// and must fail loudly when it points at an incompatible artifact.
    public static func packagedArtifactCandidates(
        executablePath: String? = nil,
        profile: StdlibProfile = .full
    ) -> [String] {
        let candidateRelativePaths = LeanStdlibArtifactResolutionPlanner.candidateRelativePaths(profile: profile)
        var candidates: [String] = []
        let executableURL = executablePath.map { URL(fileURLWithPath: $0) } ?? resolvedExecutableURL()
        if let executableURL {
            let resolvedExecutable = executableURL.resolvingSymlinksInPath().standardizedFileURL
            let binDirectory = resolvedExecutable.deletingLastPathComponent()
            for relativePath in candidateRelativePaths {
                let url = URL(fileURLWithPath: relativePath, relativeTo: binDirectory).standardizedFileURL
                if !candidates.contains(url.path) {
                    candidates.append(url.path)
                }
            }
        }

        return candidates
    }

    private static func cacheArtifactURL(
        for target: TargetTriple,
        cacheDirectory: URL,
        stdlibManifestHash: String,
        compilerFingerprint: String,
        profile: StdlibProfile
    ) -> URL {
        let targetKey = [target.arch, target.vendor, target.os, target.osVersion ?? "none"]
            .map { component in
                component.replacingOccurrences(of: "/", with: "_")
                    .replacingOccurrences(of: "\\", with: "_")
            }
            .joined(separator: "-")
        let fingerprintKey = compilerFingerprint
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "\\", with: "_")
        return cacheDirectory
            .appendingPathComponent("kswiftk", isDirectory: true)
            .appendingPathComponent("stdlib", isDirectory: true)
            .appendingPathComponent(
                "\(kotlinLanguageVersion)-\(compilerVersion)-\(targetKey)-\(stdlibManifestHash)-\(artifactLayoutVersion)-\(fingerprintKey)",
                isDirectory: true
            )
            .appendingPathComponent(profile.artifactFileName, isDirectory: true)
    }

    private static let staleStagingAge: TimeInterval = 3600

    /// Called while the cache lock is held, so only trees too old to belong to
    /// a still-running builder are reclaimed — anything newer is left alone.
    private static func removeStaleStagingDirectories(
        artifactPath: String,
        fileManager: FileManager
    ) {
        let parentPath = URL(fileURLWithPath: artifactPath).deletingLastPathComponent().path
        let prefix = URL(fileURLWithPath: artifactPath).lastPathComponent + ".building"
        guard let entries = try? fileManager.contentsOfDirectory(atPath: parentPath) else { return }
        let cutoff = Date().addingTimeInterval(-staleStagingAge)
        for entry in entries where entry.hasPrefix(prefix) {
            let entryPath = parentPath + "/" + entry
            guard let attributes = try? fileManager.attributesOfItem(atPath: entryPath),
                  let modified = attributes[.modificationDate] as? Date,
                  modified < cutoff
            else { continue }
            try? fileManager.removeItem(atPath: entryPath)
        }
    }

    private static func normalizedPath(_ path: String) -> String {
        URL(fileURLWithPath: path).standardizedFileURL.path
    }

    package enum ValidationResult {
        case valid
        case invalid(String)
    }

    // Codegen's stdlib manifest contains fixed compatibility fields and
    // relative object paths (not metadata bodies). Keep generous headroom for
    // partitioned Native artifacts while bounding the JSON input itself.
    static let maximumManifestBytes = 16 * 1024 * 1024

    enum ManifestRead: Equatable {
        case data(Data)
        case unavailable
        case tooLarge
    }

    static func readManifest(at url: URL, limit: Int = maximumManifestBytes) -> ManifestRead {
        guard limit >= 0, limit < Int.max else { return .unavailable }
        // The caller already resolves and checks containment. Use one
        // descriptor for the size/type check and bounded reads.
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK)
        guard descriptor >= 0 else { return .unavailable }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_size >= 0
        else { return .unavailable }
        guard Int64(info.st_size) <= Int64(limit) else { return .tooLarge }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let requested = min(buffer.count, limit - data.count + 1)
            let count = buffer.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, requested) }
            if count < 0 {
                if errno == EINTR { continue }
                return .unavailable
            }
            if count == 0 { return .data(data) }
            guard count <= limit - data.count else { return .tooLarge }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func validateArtifact(
        at path: String,
        target: TargetTriple,
        profile: StdlibProfile
    ) -> ValidationResult {
        let fileManager = FileManager.default
        let rootURL = URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL
        var isDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: rootURL.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            return .invalid("artifact directory does not exist")
        }

        guard let manifestURL = CompilerFileSystem.containedURL(relativePath: "manifest.json", under: rootURL),
              CompilerFileSystem.isRegularFile(at: manifestURL)
        else {
            return .invalid("manifest.json is missing, not a regular file, or escapes the artifact")
        }
        let data: Data
        switch readManifest(at: manifestURL) {
        case let .data(bytes):
            data = bytes
        case .unavailable:
            return .invalid("manifest.json is missing")
        case .tooLarge:
            return .invalid("manifest.json exceeds \(maximumManifestBytes) bytes")
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              let manifest = object as? [String: Any]
        else {
            return .invalid("manifest.json is not valid JSON")
        }

        let targetString = "\(target.arch)-\(target.vendor)-\(target.os)"
        let compatibility = LeanStdlibArtifactCompatibility.evaluate(
            formatVersion: manifest["formatVersion"] as? Int,
            moduleName: manifest["moduleName"] as? String,
            libraryKind: manifest["libraryKind"] as? String,
            kotlinLanguageVersion: manifest["kotlinLanguageVersion"] as? String,
            expectedKotlinLanguageVersion: kotlinLanguageVersion,
            compilerVersion: manifest["compilerVersion"] as? String,
            expectedCompilerVersion: compilerVersion,
            target: manifest["target"] as? String,
            expectedTarget: targetString,
            profile: manifest["stdlibProfile"] as? String,
            requestedProfile: profile.rawValue,
            stdlibManifestHash: manifest["stdlibManifestHash"] as? String,
            expectedManifestHash: BundledStdlib.manifestHash(profile: profile, forWasmTarget: target.isWasm)
        )
        guard compatibility.formatVersion != nil else {
            return .invalid(compatibility.reason ?? "unknown compatibility failure")
        }

        // Keep containment resolution before the regular-file check; callers
        // retain their role-specific diagnostics and failure ordering.
        func regularFile(_ relativePath: String) -> URL? {
            CompilerFileSystem.containedURL(relativePath: relativePath, under: rootURL)
                .flatMap { CompilerFileSystem.isRegularFile(at: $0) ? $0 : nil }
        }

        guard let metadata = manifest["metadata"] as? String,
              let metadataURL = regularFile(metadata)
        else {
            return .invalid("metadata file is missing or escapes the artifact")
        }
        guard let inlineKIRDir = manifest["inlineKIRDir"] as? String,
              let inlineURL = CompilerFileSystem.containedURL(relativePath: inlineKIRDir, under: rootURL)
        else {
            return .invalid("inlineKIRDir is missing or escapes the artifact")
        }
        let bundledMemberIndexURL: URL?
        if let bundledMemberIndex = manifest["bundledMemberIndex"] as? String {
            guard let resolved = regularFile(bundledMemberIndex)
            else {
                return .invalid("bundled member index is missing or escapes the artifact")
            }
            bundledMemberIndexURL = resolved
        } else {
            bundledMemberIndexURL = nil
        }
        if manifest["precomputedSyntheticStubs"] as? Bool == true,
           bundledMemberIndexURL == nil
        {
            return .invalid("precomputed synthetic stubs require a bundled member index")
        }
        var inlineIsDirectory: ObjCBool = false
        guard fileManager.fileExists(atPath: inlineURL.path, isDirectory: &inlineIsDirectory), inlineIsDirectory.boolValue else {
            return .invalid("inline-KIR directory is missing")
        }

        let objects = (manifest["objects"] as? [String]) ?? []
        if !target.isWasm, objects.isEmpty {
            return .invalid("manifest objects are missing")
        }
        for objectPath in objects {
            guard regularFile(objectPath) != nil
            else {
                return .invalid("an object path is missing or escapes the artifact")
            }
        }

        if let prelinkedObject = manifest["prelinkedObject"] as? String {
            guard regularFile(prelinkedObject) != nil,
               manifest["prelinkedObjectIncludesRuntime"] as? Bool == true,
               manifest["prelinkedCompilerVersion"] as? String == compilerVersion,
               manifest["prelinkedFormatVersion"] as? Int == 1,
               let runtimeFingerprint = manifest["prelinkedRuntimeFingerprint"] as? String,
               !runtimeFingerprint.isEmpty,
               let linkPlanKey = manifest["prelinkedLinkPlanKey"] as? String,
               !linkPlanKey.isEmpty
            else {
                return .invalid("prelinked runtime object is missing, escapes the artifact, or has an incompatible fingerprint")
            }
        }

        if let bitcode = manifest["bitcode"] as? [String] {
            for bitcodePath in bitcode {
                guard regularFile(bitcodePath) != nil
                else {
                    return .invalid("a bitcode path is missing or escapes the artifact")
                }
            }
        }

        guard let bundledMemberIndexURL else {
            return .invalid("obsolete stdlib artifact; rebuild with a compatible compiler (compact metadata and bundled member index required)")
        }
        guard hasCurrentMemberIndexHeader(at: bundledMemberIndexURL) else {
            return .invalid("malformed or obsolete bundled member index; rebuild with a compatible compiler")
        }

        // The manifest lists only object files; inline-KIR blobs are
        // referenced indirectly through the metadata index (`inline=1`
        // records). A cache entry left by an interrupted or racing build can
        // keep the manifest while losing blobs, after which consumers fail
        // lazily with KSWIFTK-LIB-0019 or undefined link symbols. Verify every
        // referenced blob instead of trusting the directory layout.
        guard let metadataData = try? Data(contentsOf: metadataURL, options: .mappedIfSafe) else {
            return .invalid("metadata file is unreadable")
        }
        guard let names = MetadataEncoder.compactInlineKIRMangledNames(in: metadataData) else {
            return .invalid("compact metadata index is malformed")
        }
        let inlineNames = Set(names)
        // Inline-KIR blob validation. Two invariants make the fast path safe:
        //  - `MetadataEncoder.inlineKIRFileName` always yields a single path
        //    component (a safe-ASCII mangled name or a decimal FNV hash, with a
        //    ".kirbin" suffix) — never a separator or a bare "..".
        //  - `inlineURL` was already resolved and containment-checked above, so
        //    `inlineDirPath` cannot escape the artifact.
        // A regular file (`lstat` reports S_IFREG, i.e. not a symlink) at
        // `inlineDirPath/<fileName>` is therefore guaranteed to be contained and
        // regular — exactly what the strict check below would conclude — so it
        // can be accepted with one `lstat` instead of a per-blob `containedURL`
        // walk that resolves symlinks on every component (~2k times per compile).
        // Every ambiguous case — a symlink (which may resolve outside the
        // artifact), a non-regular file, a missing blob, or a defensive filename
        // containing "/" — falls through to the strict `containedURL` +
        // `isRegularFile` check, preserving the original containment and
        // regular-file validation unchanged.
        let inlineDirPath = inlineURL.path
        for mangledName in inlineNames {
            let fileName = MetadataEncoder.inlineKIRFileName(for: mangledName)
            let blobPath = inlineDirPath + "/" + fileName
            var info = stat()
            if !fileName.contains("/"),
               blobPath.withCString({ lstat($0, &info) }) == 0
            {
                let fileType = info.st_mode & S_IFMT
                if fileType == S_IFREG { continue }
                if fileType != S_IFLNK {
                    return .invalid(
                        "inline KIR blob for '\(mangledName)' is missing or is not a regular file"
                    )
                }
            } else if !fileName.contains("/"), !fileManager.fileExists(atPath: blobPath) {
                return .invalid(
                    "inline KIR blob for '\(mangledName)' is missing or is not a regular file"
                )
            }
            let blobRelativePath = inlineKIRDir + "/" + fileName
            guard regularFile(blobRelativePath) != nil
            else {
                return .invalid(
                    "inline KIR blob for '\(mangledName)' is missing or is not a regular file"
                )
            }
        }

        guard manifest["sourceVarargStorageABI"] as? String == "array-v1" else {
            return .invalid("obsolete source storage ABI; rebuild with a compatible compiler")
        }
        return .valid
    }

    private static func hasCurrentMemberIndexHeader(at url: URL) -> Bool {
        // Read only the fixed header. The actual importer validates every entry.
        let descriptor = open(url.path, O_RDONLY | O_CLOEXEC | O_NONBLOCK | O_NOFOLLOW)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_size >= 0
        else { return false }
        var header = [UInt8](repeating: 0, count: 12)
        var offset = 0
        while offset < header.count {
            let remaining = header.count - offset
            let count = header.withUnsafeMutableBytes { read(descriptor, $0.baseAddress!.advanced(by: offset), remaining) }
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { return false }
            offset += count
        }
        return BundledDeclarationIndex.hasCurrentPrecomputedMemberIndexHeader(
            Data(header), totalByteCount: UInt64(info.st_size)
        )
    }

    private static func resolvedExecutableURL() -> URL? {
        let fileManager = FileManager.default
        if let bundleExecutable = Bundle.main.executableURL,
           fileManager.isExecutableFile(atPath: bundleExecutable.path)
        {
            return bundleExecutable
        }
        guard let rawPath = CommandLine.arguments.first, !rawPath.isEmpty else { return nil }
        let rawURL = URL(fileURLWithPath: rawPath)

        if rawURL.path.hasPrefix("/") {
            return rawURL
        }
        if rawPath.contains("/") {
            return URL(fileURLWithPath: fileManager.currentDirectoryPath)
                .appendingPathComponent(rawPath)
        }

        let pathEntries = ProcessInfo.processInfo.environment["PATH"]?
            .split(separator: ":", omittingEmptySubsequences: true)
            .map(String.init) ?? []
        for entry in pathEntries {
            let candidate = URL(fileURLWithPath: entry, isDirectory: true)
                .appendingPathComponent(rawPath)
            if fileManager.isExecutableFile(atPath: candidate.path) {
                return candidate
            }
        }

        return Bundle.main.executableURL
    }

    private static func prepareOwnedCacheDirectory(at directory: URL, fileManager: FileManager) throws {
        var info = stat()
        if lstat(directory.path, &info) != 0 {
            guard errno == ENOENT else { throw Error.insecureCacheDirectory(path: directory.path) }
            // Existing safe cache directories are not chmod'ed. Request a
            // private mode for new directories; the umask may further restrict it.
            try fileManager.createDirectory(
                at: directory, withIntermediateDirectories: true,
                attributes: [.posixPermissions: 0o700]
            )
        }
        guard lstat(directory.path, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
              info.st_uid == geteuid(),
              (info.st_mode & mode_t(0o022)) == 0,
              TrustedFileSystem.isTrustedDirectory(directory.path, fileManager: fileManager)
        else { throw Error.insecureCacheDirectory(path: directory.path) }
    }

    private static func withFileLock<Result>(at path: String, _ body: () throws -> Result) throws -> Result {
        let descriptor = path.withCString { pointer in
            open(pointer, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else {
            throw Error.lockFileCreateFailed(path: path, errno: errno)
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              info.st_uid == geteuid(),
              (info.st_mode & mode_t(0o022)) == 0
        else { throw Error.insecureLockFile(path: path) }

        guard flock(descriptor, LOCK_EX) == 0 else {
            throw Error.lockFailed(path: path, errno: errno)
        }
        defer { _ = flock(descriptor, LOCK_UN) }
        return try body()
    }
}

public enum StdlibArtifactBuilder {
    public enum Error: Swift.Error, CustomStringConvertible {
        case diagnostics(String)
        case artifactMissing(String)

        public var description: String {
            switch self {
            case let .diagnostics(message):
                return message
            case let .artifactMissing(path):
                return "artifact was not produced at \(path)"
            }
        }
    }

    public static func build(
        outputBase: String,
        target: TargetTriple,
        includeRuntimePrelink: Bool = false,
        profile: StdlibProfile = .full
    ) throws -> String {
        guard ProcessInfo.processInfo.environment["KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS"] != "1" else {
            throw Error.diagnostics("KSWIFTK_FORBID_STDLIB_BUILD_IN_TESTS=1 forbids StdlibArtifactBuilder.build(); no stdlib artifact may be built in this test lane.")
        }
        let defaultJobs = min(max(ProcessInfo.processInfo.activeProcessorCount, 1), 8)
        let jobs = ProcessInfo.processInfo.environment["KSWIFTK_STDLIB_JOBS"]
            .flatMap(Int.init)
            .map { max($0, 1) } ?? defaultJobs
        let disableParallel = ProcessInfo.processInfo.environment["KSWIFTK_STDLIB_SERIAL"] == "1"
        let frontendFlags: [String] = (!disableParallel && jobs > 1)
            ? ["jobs=\(jobs)", "sema-parallel", "codegen-parallel"]
            : []
        let options = CompilerOptions(
            moduleName: "KSwiftKStdlib",
            inputs: [],
            outputPath: outputBase,
            emit: .library,
            target: target,
            frontendFlags: frontendFlags,
            runtimeFlags: ["reflection-metadata=all"],
            includeStdlib: true,
            stdlibOnly: true,
            allowDefaultStdlibLibrary: false,
            stdlibProfile: profile
        )
        let context = CompilationContext(
            options: options,
            sourceManager: SourceManager(),
            diagnostics: DiagnosticEngine(),
            interner: StringInterner()
        )

        func describeDiagnostics() -> String {
            context.diagnostics.diagnostics
                .map { diagnostic in
                    guard let range = diagnostic.primaryRange else {
                        return "\(diagnostic.code): \(diagnostic.message)"
                    }
                    let location = context.sourceManager.lineColumn(of: range.start)
                    let path = context.sourceManager.path(of: range.start.file)
                    return "\(path):\(location.line):\(location.column): \(diagnostic.code): \(diagnostic.message)"
                }
                .joined(separator: "; ")
        }

        do {
            try LoadSourcesPhase().run(context)
            try LexPhase().run(context)
            try ParsePhase().run(context)
            try BuildASTPhase().run(context)
            try SemaPhase().run(context)
            try BuildKIRPhase().run(context)
            try LoweringPhase().run(context)
            try CodegenPhase().run(context)
        } catch {
            let diagnostics = describeDiagnostics()
            throw Error.diagnostics(diagnostics.isEmpty ? String(describing: error) : diagnostics)
        }

        if context.diagnostics.hasError {
            throw Error.diagnostics(describeDiagnostics())
        }

        let artifactPath = outputBase.hasSuffix(".kklib") ? outputBase : outputBase + ".kklib"
        guard FileManager.default.fileExists(atPath: artifactPath) else {
            throw Error.artifactMissing(artifactPath)
        }
        if includeRuntimePrelink {
            attachRuntimePrelinkIfAvailable(outputBase: artifactPath, target: target)
        }
        return artifactPath
    }

    public static func attachRuntimePrelinkIfAvailable(outputBase: String, target: TargetTriple) {
        let artifactPath = outputBase.hasSuffix(".kklib") ? outputBase : outputBase + ".kklib"
        try? attachRuntimePrelinkedObject(to: artifactPath, target: target)
    }

    private static func attachRuntimePrelinkedObject(to artifactPath: String, target: TargetTriple) throws {
        guard target.vendor == "apple", target.os == "macosx" else { return }
        let fileManager = FileManager.default
        let manifestURL = URL(fileURLWithPath: artifactPath).appendingPathComponent("manifest.json")
        guard let manifestData = try? Data(contentsOf: manifestURL),
              var manifest = try? JSONSerialization.jsonObject(with: manifestData) as? [String: Any],
              let objectPaths = manifest["objects"] as? [String], !objectPaths.isEmpty
        else { return }

        let artifactRoot = URL(fileURLWithPath: artifactPath)
        let stdlibObjects = objectPaths.map { artifactRoot.appendingPathComponent($0).path }
        guard stdlibObjects.allSatisfy({ fileManager.fileExists(atPath: $0) }) else { return }

        let runtime = try CodegenRuntimeSupport.runtimeLinkInputs(target: target, configuration: .release)
        let linker = LinkPhase()
        let swiftcPath = CommandRunner.resolveExecutable("swiftc", fallback: "/usr/bin/swiftc")
        guard let plan = try MacOSLinkerPlan.load(
            swiftcPath: swiftcPath,
            driverArguments: linker.linkerDriverArgs(for: target),
            cacheDirectory: runtime.linkerCacheDirectory
        ) else { return }
        guard let prelinked = MacOSPrelinkedObjects.resolve(
            inputs: runtime.objects + stdlibObjects,
            cacheDirectory: runtime.linkerCacheDirectory.appendingPathComponent("stdlib-prelinked", isDirectory: true),
            driver: plan.executable,
            target: linker.linkerTargetTriple(target)
        ) else { return }

        let relativePath = "objects/KSwiftKStdlibRuntime_prelinked.o"
        let destination = artifactRoot.appendingPathComponent(relativePath)
        try fileManager.copyItem(atPath: prelinked, toPath: destination.path)
        try fileManager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: destination.path)
        manifest["prelinkedObject"] = relativePath
        manifest["prelinkedObjectIncludesRuntime"] = true
        manifest["prelinkedCompilerVersion"] = CompilerBuildInfo.version
        manifest["prelinkedFormatVersion"] = 1
        manifest["prelinkedRuntimeFingerprint"] = runtime.fingerprint
        manifest["prelinkedLinkPlanKey"] = plan.cacheKey
        let updatedManifest = try JSONSerialization.data(withJSONObject: manifest, options: [.sortedKeys, .prettyPrinted])
        try updatedManifest.write(to: manifestURL, options: .atomic)
    }
}
