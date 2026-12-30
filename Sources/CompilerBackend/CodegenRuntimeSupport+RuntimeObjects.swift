import Foundation

#if canImport(Darwin)
    import Darwin
#elseif canImport(Glibc)
    import Glibc
#endif

import CompilerCore

private final class RuntimeBuildCacheKeyMemo: @unchecked Sendable {
    private let lock = NSLock()
    private var keys: [String: String] = [:]

    func value(for key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return keys[key]
    }

    func store(_ value: String, for key: String) {
        lock.lock()
        defer { lock.unlock() }
        keys[key] = value
    }
}

private let runtimeBuildCacheKeyMemo = RuntimeBuildCacheKeyMemo()

enum CodegenRuntimeSupportError: Error, CustomStringConvertible {
    case runtimeObjectsUnavailable(String)
    case runtimeBuildFailed(String)
    case untrustedRuntimePackageRoot(String)
    case runtimePackageRootUnavailable(String)

    var description: String {
        switch self {
        case let .runtimeObjectsUnavailable(path):
            "Unable to locate packaged runtime object files under \(path)."
        case let .runtimeBuildFailed(reason):
            "Failed to build packaged runtime objects: \(reason)"
        case let .untrustedRuntimePackageRoot(reason):
            "Runtime objects cannot be built from an untrusted package root: \(reason)"
        case let .runtimePackageRootUnavailable(reason):
            "Unable to locate a compiler-owned KSwiftK package root for building runtime objects: \(reason). Set KSWIFTK_PACKAGE_ROOT to a verified KSwiftK checkout to override the search."
        }
    }
}

enum RuntimeBuildConfiguration: String {
    case debug
    case release
}

extension CodegenRuntimeSupport {
    static func runtimeObjectPaths(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration = .release
    ) throws -> [String] {
        try runtimeLinkInputs(target: target, configuration: configuration).objects
    }

    static func runtimeLinkInputs(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration = .release
    ) throws -> (objects: [String], linkerCacheDirectory: URL, fingerprint: String) {
        let packageRoot = try runtimePackageRootURL()
        let scratchRoot = try prepareTrustedRuntimeDirectory(runtimeSharedScratchRoot())
        let cacheKey = try runtimeBuildCacheKey(target: target, configuration: configuration, packageRoot: packageRoot)
        let buildRoot = scratchRoot.appendingPathComponent(cacheKey, isDirectory: true)
        let buildDirectory = runtimeProductsDirectory(in: buildRoot, target: target, configuration: configuration)
        let objects = try withRuntimeBuildLock(cacheKey: cacheKey, scratchRoot: scratchRoot) {
            let manifestURL = runtimeObjectsManifestURL(in: buildRoot, configuration: configuration)
            if FileManager.default.fileExists(atPath: buildRoot.path) {
                guard try prepareTrustedRuntimeDirectory(buildRoot).path == buildRoot.path else {
                    throw CodegenRuntimeSupportError.runtimeBuildFailed("unexpected Runtime cache directory")
                }
                let discovered = manifestValidatedRuntimeObjectPaths(manifestURL: manifestURL)
                if !discovered.isEmpty { return discovered }
                try FileManager.default.removeItem(at: buildRoot)
            }
            _ = try prepareTrustedRuntimeDirectory(buildRoot)

            try buildRuntimeObjects(
                packageRoot: packageRoot,
                arguments: swiftBuildArguments(target: target, configuration: configuration, scratchDirectory: buildRoot)
            )
            let built = discoverRuntimeObjectPaths(
                inScratchBuildDirectory: buildDirectory, scratchRootDirectory: buildRoot
            )
            if !built.isEmpty {
                return try writeRuntimeObjectsManifest(built, to: manifestURL)
            }

            let fallback = discoverPackageBuildRuntimeObjectPaths(
                target: target, configuration: configuration, packageRoot: packageRoot
            )
            let packageBuildRoot = packageRoot.appendingPathComponent(".build", isDirectory: true)
            guard canonicalRuntimeURL(packageBuildRoot)?.path == packageBuildRoot.path else {
                throw CodegenRuntimeSupportError.runtimeObjectsUnavailable(buildDirectory.path)
            }
            let verifiedFallback = fallback.compactMap { trustedRuntimeObject(at: $0, within: packageBuildRoot) }
            guard !fallback.isEmpty, verifiedFallback.count == fallback.count else {
                throw CodegenRuntimeSupportError.runtimeObjectsUnavailable(buildDirectory.path)
            }
            let fallbackRoot = buildRoot.appendingPathComponent("fallback", isDirectory: true)
            let copied = try verifiedFallback.enumerated().map { index, path in
                let directory = fallbackRoot.appendingPathComponent(String(index), isDirectory: true)
                _ = try prepareTrustedRuntimeDirectory(directory)
                let object = directory.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
                try FileManager.default.copyItem(atPath: path, toPath: object.path)
                return object.path
            }
            return try writeRuntimeObjectsManifest(copied, to: manifestURL)
        }
        return (objects, runtimeLinkerCacheDirectory(packageRoot: packageRoot), cacheKey)
    }

    static func runtimeLinkerCacheDirectory() -> URL {
        if let packageRoot = try? runtimePackageRootURL() {
            return runtimeLinkerCacheDirectory(packageRoot: packageRoot)
        }
        let cacheRoot = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return cacheRoot
            .appendingPathComponent("kswiftk", isDirectory: true)
            .appendingPathComponent("link-plans", isDirectory: true)
    }

    private static func runtimeLinkerCacheDirectory(packageRoot: URL) -> URL {
        packageRoot.appendingPathComponent(".runtime-build/link-plans", isDirectory: true)
    }

    private static func buildRuntimeObjects(packageRoot: URL, arguments: [String]) throws {
        guard let packageRoot = canonicalRuntimeURL(packageRoot) else {
            throw CodegenRuntimeSupportError.untrustedRuntimePackageRoot("package directory could not be resolved")
        }
        if let rejection = runtimePackageRootRejection(packageRoot) {
            throw CodegenRuntimeSupportError.untrustedRuntimePackageRoot(rejection)
        }
        let swiftPath = CommandRunner.resolveExecutable("swift", fallback: "/usr/bin/swift")
        do {
            _ = try CommandRunner.run(
                executable: swiftPath,
                arguments: arguments,
                currentDirectoryPath: packageRoot.path,
                phaseTimer: nil,
                subPhaseName: "Link/swift-runtime-build",
                timeout: runtimeBuildTimeoutSeconds()
            )
        } catch let error as CommandRunnerError {
            throw CodegenRuntimeSupportError.runtimeBuildFailed(describeBuild(error))
        } catch {
            throw CodegenRuntimeSupportError.runtimeBuildFailed(String(describing: error))
        }
    }

    // A from-scratch `swift build -c release --target Runtime` (first run in
    // a new worktree, or after `--clean-runtime-cache`) measured 225-330s on
    // a moderately loaded machine, so this default leaves headroom above
    // that observed range. KSWIFTK_RUNTIME_BUILD_TIMEOUT overrides it for
    // machines that are slower or more heavily loaded still.
    private static let defaultRuntimeBuildTimeoutSeconds: TimeInterval = 600

    static func runtimeBuildTimeoutSeconds(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> TimeInterval {
        guard let raw = environment["KSWIFTK_RUNTIME_BUILD_TIMEOUT"],
              let parsed = TimeInterval(raw),
              parsed.isFinite,
              parsed > 0
        else {
            return defaultRuntimeBuildTimeoutSeconds
        }
        return parsed
    }

    private static func describeBuild(_ error: CommandRunnerError) -> String {
        switch error {
        case let .launchFailed(reason):
            return reason
        case let .nonZeroExit(result):
            let stderr = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            return stderr.isEmpty ? "swift build exited with code \(result.exitCode)." : stderr
        case let .timedOut(reason):
            return "\(reason) Set KSWIFTK_RUNTIME_BUILD_TIMEOUT (seconds) to allow more time."
        }
    }

    private struct RuntimeObjectManifestEntry: Codable {
        let path: String
        let sha256: String
    }

    @discardableResult
    static func writeRuntimeObjectsManifest(_ paths: [String], to manifestURL: URL) throws -> [String] {
        let root = try prepareTrustedRuntimeDirectory(manifestURL.deletingLastPathComponent())
        let prefix = root.path + "/"
        let entries = try paths.map { path in
            guard let checked = trustedRuntimeObject(at: path, within: root),
                  let fingerprint = FileFingerprint.compute(for: checked)
            else {
                throw CodegenRuntimeSupportError.runtimeBuildFailed("untrusted Runtime object: \(path)")
            }
            return RuntimeObjectManifestEntry(path: String(checked.dropFirst(prefix.count)), sha256: fingerprint.contentHash)
        }
        let destination = root.appendingPathComponent(manifestURL.lastPathComponent)
        try JSONEncoder().encode(entries).write(to: destination, options: .atomic)
        return entries.map { prefix + $0.path }
    }

    static func manifestValidatedRuntimeObjectPaths(manifestURL: URL) -> [String] {
        guard let root = canonicalRuntimeURL(manifestURL.deletingLastPathComponent()) else { return [] }
        let manifest = root.appendingPathComponent(manifestURL.lastPathComponent)
        guard runtimeDirectoryChainIsTrusted(root),
              untrustedPathRejection(manifest.path, fileManager: .default) == nil,
              (try? manifest.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let data = try? Data(contentsOf: manifest),
              let entries = try? JSONDecoder().decode([RuntimeObjectManifestEntry].self, from: data)
        else {
            return []
        }
        var paths: [String] = []
        var seen = Set<String>()
        for entry in entries {
            guard entry.path.split(separator: "/", omittingEmptySubsequences: false).allSatisfy({
                !$0.isEmpty && $0 != "." && $0 != ".."
            }), !entry.path.utf8.contains(0),
                  let path = trustedRuntimeObject(at: root.path + "/" + entry.path, within: root),
                  seen.insert(path).inserted,
                  FileFingerprint.compute(for: path)?.contentHash == entry.sha256
            else { return [] }
            paths.append(path)
        }
        return paths
    }

    private static func trustedRuntimeObject(at path: String, within directory: URL) -> String? {
        guard path.hasPrefix("/"), !path.utf8.contains(0) else { return nil }
        let source = URL(fileURLWithPath: path)
        guard let root = canonicalRuntimeURL(directory), let resolved = canonicalRuntimeURL(source),
              resolved.path.hasPrefix(root.path + "/"), resolved.pathExtension == "o",
              untrustedPathRejection(source.path, fileManager: .default) == nil,
              untrustedPathRejection(resolved.path, fileManager: .default) == nil,
              (try? resolved.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              runtimeDirectoryChainIsTrusted(resolved.deletingLastPathComponent())
        else { return nil }
        return resolved.path
    }

    static func discoverRuntimeObjectPaths(
        inScratchBuildDirectory buildDirectory: URL,
        scratchRootDirectory rootDirectory: URL
    ) -> [String] {
        discoverRuntimeObjectPaths(
            in: [buildDirectory, rootDirectory],
            wholeModuleFallbackBuildDirectory: buildDirectory
        )
    }

    private static func discoverPackageBuildRuntimeObjectPaths(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration,
        packageRoot: URL
    ) -> [String] {
        let packageBuildRoot = packageRoot
            .appendingPathComponent(".build", isDirectory: true)
        let targetBuildRoot = packageBuildRoot
            .appendingPathComponent(targetTripleString(target), isDirectory: true)
        let searchRoots = [
            targetBuildRoot.appendingPathComponent(configuration.rawValue, isDirectory: true),
            packageBuildRoot.appendingPathComponent(configuration.rawValue, isDirectory: true),
        ]
        return discoverRuntimeObjectPaths(in: searchRoots)
    }

    private static func discoverRuntimeObjectPaths(
        in searchRoots: [URL],
        wholeModuleFallbackBuildDirectory: URL? = nil
    ) -> [String] {
        var evidence: [LeanRuntimeObjectSearchRootEvidence] = []
        for searchRoot in searchRoots {
            evidence.append(runtimeObjectSearchRootEvidence(in: searchRoot))
            let discovered = discoverRuntimeObjectPathsWithLean(roots: evidence, wholeModule: nil)
            if !discovered.isEmpty { return discovered }
        }
        guard let wholeModuleFallbackBuildDirectory else { return [] }
        let wholeModule = wholeModuleRuntimeObjectEvidence(nearBuildDirectory: wholeModuleFallbackBuildDirectory)
        return discoverRuntimeObjectPathsWithLean(roots: evidence, wholeModule: wholeModule)
    }

    private static func runtimeObjectSearchRootEvidence(in searchRoot: URL) -> LeanRuntimeObjectSearchRootEvidence {
        let directObjects = collectObjectPaths(in: searchRoot)
        if !directObjects.isEmpty {
            return LeanRuntimeObjectSearchRootEvidence(
                directObjects: directObjects,
                directABI: runtimeObjectABIEvidence(near: searchRoot),
                productDirectories: []
            )
        }

        var productDirectories: [LeanRuntimeObjectProductDirectoryEvidence] = []
        guard let enumerator = FileManager.default.enumerator(
            at: searchRoot,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return LeanRuntimeObjectSearchRootEvidence(
                directObjects: [], directABI: emptyRuntimeObjectABIEvidence, productDirectories: []
            )
        }

        for case let directoryURL as URL in enumerator {
            guard runtimeBuildProductsDirectoryNames.contains(directoryURL.lastPathComponent) else {
                continue
            }
            let objects = collectObjectPathsRecursively(in: directoryURL)
            productDirectories.append(LeanRuntimeObjectProductDirectoryEvidence(
                name: directoryURL.lastPathComponent,
                objects: objects,
                abi: objects.isEmpty ? emptyRuntimeObjectABIEvidence : runtimeObjectABIEvidence(near: directoryURL)
            ))
            if !objects.isEmpty {
                break
            }
        }
        return LeanRuntimeObjectSearchRootEvidence(
            directObjects: [], directABI: emptyRuntimeObjectABIEvidence, productDirectories: productDirectories
        )
    }

    private static let runtimeBuildProductsDirectoryNames: Set<String> = ["Runtime.build", "Runtime-t.build"]

    private static let emptyRuntimeObjectABIEvidence = LeanRuntimeObjectABIEvidence(
        primaryBuildObjects: [], secondaryBuildObjects: [], flatObjects: []
    )

    private static func runtimeObjectABIEvidence(near runtimeDirectory: URL) -> LeanRuntimeObjectABIEvidence {
        let parent = runtimeDirectory.deletingLastPathComponent()
        let primaryBuildObjects = collectObjectPathsRecursively(
            in: parent.appendingPathComponent("RuntimeABI.build", isDirectory: true)
        )
        let secondaryBuildObjects = collectObjectPathsRecursively(
            in: parent.appendingPathComponent("RuntimeABI-t.build", isDirectory: true)
        )
        let flatObjects = collectNamedObjectPaths(in: parent, requireExistingPath: true)
        return LeanRuntimeObjectABIEvidence(
            primaryBuildObjects: primaryBuildObjects,
            secondaryBuildObjects: secondaryBuildObjects,
            flatObjects: flatObjects
        )
    }

    private static func collectObjectPaths(in directory: URL) -> [String] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries
            .filter { $0.lastPathComponent.hasSuffix(".o") }
            .map(\.path)
            .sorted()
    }

    private static func collectObjectPathsRecursively(in directory: URL) -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var paths: [String] = []
        for case let fileURL as URL in enumerator {
            guard fileURL.lastPathComponent.hasSuffix(".o") else { continue }
            paths.append(fileURL.path)
        }
        return paths.sorted()
    }

    private static func wholeModuleRuntimeObjectEvidence(
        nearBuildDirectory buildDirectory: URL
    ) -> LeanRuntimeObjectWholeModuleEvidence {
        let enclosingDirectory = buildDirectory.deletingLastPathComponent()
        return LeanRuntimeObjectWholeModuleEvidence(
            objects: collectNamedObjectPaths(in: enclosingDirectory),
            abi: runtimeObjectABIEvidence(near: buildDirectory)
        )
    }

    private static func collectNamedObjectPaths(
        in directory: URL,
        requireExistingPath: Bool = false
    ) -> [LeanRuntimeObjectNamedPath] {
        guard let entries = try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        return entries
            .filter {
                $0.lastPathComponent.hasSuffix(".o") &&
                    (!requireExistingPath || FileManager.default.fileExists(atPath: $0.path))
            }
            .map { LeanRuntimeObjectNamedPath(name: $0.lastPathComponent, path: $0.path) }
            .sorted { $0.path < $1.path }
    }

    static func runtimeBuildDirectory(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration
    ) throws -> URL {
        try runtimeProductsDirectory(
            in: runtimeBuildScratchDirectory(target: target, configuration: configuration),
            target: target, configuration: configuration
        )
    }

    static func runtimeProductsDirectory(
        in buildRoot: URL, target: TargetTriple, configuration: RuntimeBuildConfiguration
    ) -> URL {
        buildRoot
            .appendingPathComponent(targetTripleString(target), isDirectory: true)
            .appendingPathComponent(configuration.rawValue, isDirectory: true)
            .appendingPathComponent("Runtime.build", isDirectory: true)
    }

    static func runtimeObjectsManifestURL(
        in buildRoot: URL, configuration: RuntimeBuildConfiguration
    ) -> URL {
        buildRoot.appendingPathComponent("objects-\(configuration.rawValue).manifest")
    }

    static func swiftBuildArguments(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> [String] {
        try swiftBuildArguments(
            target: target, configuration: configuration,
            scratchDirectory: runtimeBuildScratchDirectory(target: target, configuration: configuration),
            environment: environment
        )
    }

    static func swiftBuildArguments(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration,
        scratchDirectory: URL,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> [String] {
        // Never pass --disable-sandbox: the SwiftPM sandbox is a second layer
        // of containment behind the verified package root and keeps any
        // unexpected build-time tool from running unconstrained (KUU-788).
        var arguments = [
            "build",
            "-c", configuration.rawValue,
            "--target", "Runtime",
            "--disable-code-coverage",
            "--scratch-path", scratchDirectory.path,
        ]
        if target != TargetTriple.hostDefault() {
            arguments.append(contentsOf: ["--triple", targetTripleString(target)])
        }
        // The outer test/build job limits do not reach this nested producer.
        // SwiftPM -j alone also does not bound release WMO frontend threads.
        // Match Scripts/lib/common.sh: native SwiftPM honors the explicit
        // frontend flag, whereas swiftbuild may append a higher automatic
        // count. Require that same explicit engine selection.
        if let raw = environment["KSWIFTK_RUNTIME_BUILD_JOBS"] {
            guard let first = raw.utf8.first, (49...57).contains(first),
                  raw.utf8.allSatisfy({ (48...57).contains($0) }),
                  let jobs = Int32(raw)
            else {
                throw CodegenRuntimeSupportError.runtimeBuildFailed(
                    "KSWIFTK_RUNTIME_BUILD_JOBS must be a positive integer at most \(Int32.max)"
                )
            }
            guard environment["SWIFT_BUILD_SYSTEM"] == "native" else {
                throw CodegenRuntimeSupportError.runtimeBuildFailed(
                    "KSWIFTK_RUNTIME_BUILD_JOBS requires explicit native SwiftPM (SWIFT_BUILD_SYSTEM=native); swiftbuild may override -num-threads"
                )
            }
            let count = String(jobs)
            arguments.append(contentsOf: [
                "--build-system", "native", "-j", count,
                "-Xswiftc", "-num-threads", "-Xswiftc", count,
            ])
        }
        return arguments
    }

    static func runtimeSharedScratchRoot(
        environment: [String: String] = ProcessInfo.processInfo.environment,
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) -> URL {
        if let override = environment["KSWIFTK_RUNTIME_CACHE_DIR"], !override.isEmpty {
            return URL(fileURLWithPath: override, isDirectory: true)
        }
        let cachesBase: URL
#if canImport(Darwin)
        cachesBase = homeDirectory
            .appendingPathComponent("Library", isDirectory: true)
            .appendingPathComponent("Caches", isDirectory: true)
#else
        if let xdg = environment["XDG_CACHE_HOME"], !xdg.isEmpty {
            cachesBase = URL(fileURLWithPath: xdg, isDirectory: true)
        } else {
            cachesBase = homeDirectory.appendingPathComponent(".cache", isDirectory: true)
        }
#endif
        return cachesBase
            .appendingPathComponent("kswiftk", isDirectory: true)
            .appendingPathComponent("runtime-build", isDirectory: true)
    }

    private static func withRuntimeBuildLock<T>(cacheKey: String, scratchRoot: URL, body: () throws -> T) throws -> T {
        let lockDirectory = scratchRoot.appendingPathComponent("locks", isDirectory: true)
        guard try prepareTrustedRuntimeDirectory(lockDirectory).path == lockDirectory.path else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed("unexpected Runtime cache lock directory")
        }

        let lockURL = lockDirectory.appendingPathComponent("\(cacheKey).lock")
        let descriptor = lockURL.path.withCString { path in
            open(path, O_CREAT | O_RDWR | O_NOFOLLOW | O_CLOEXEC, S_IRUSR | S_IWUSR)
        }
        guard descriptor >= 0 else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed(systemErrorDescription("open"))
        }
        defer { close(descriptor) }
        var lockInfo = stat()
        guard fstat(descriptor, &lockInfo) == 0, lockInfo.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
              lockInfo.st_uid == getuid(), lockInfo.st_mode & 0o022 == 0
        else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed("untrusted Runtime cache lock")
        }

        guard flock(descriptor, LOCK_EX) == 0 else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed(systemErrorDescription("flock"))
        }
        defer { _ = flock(descriptor, LOCK_UN) }

        return try body()
    }

    private static func prepareTrustedRuntimeDirectory(_ directory: URL) throws -> URL {
        let fileManager = FileManager.default
        var existing = directory.standardizedFileURL
        var missing: [String] = []
        while !fileManager.fileExists(atPath: existing.path) {
            let parent = existing.deletingLastPathComponent()
            guard parent.path != existing.path else {
                throw CodegenRuntimeSupportError.runtimeBuildFailed("directory could not be resolved: \(directory.path)")
            }
            missing.append(existing.lastPathComponent)
            existing = parent
        }
        guard let ancestor = canonicalRuntimeURL(existing),
              runtimeDirectoryChainIsTrusted(ancestor, allowStickyLeaf: !missing.isEmpty)
        else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed("untrusted directory: \(existing.path)")
        }
        let root = missing.reversed().reduce(ancestor) { $0.appendingPathComponent($1, isDirectory: true) }
        if !missing.isEmpty {
            try fileManager.createDirectory(at: root, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        }
        guard runtimeDirectoryChainIsTrusted(root) else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed("untrusted directory: \(root.path)")
        }
        return root
    }

    private static func canonicalRuntimeURL(_ url: URL) -> URL? {
        guard let path = url.path.withCString({ realpath($0, nil) }) else { return nil }
        defer { free(path) }
        return URL(fileURLWithPath: String(cString: path), isDirectory: url.hasDirectoryPath)
    }

    private static func runtimeDirectoryChainIsTrusted(_ directory: URL, allowStickyLeaf: Bool = false) -> Bool {
        let fileManager = FileManager.default
        var current = directory
        var allowSticky = allowStickyLeaf
        while true {
            guard let attributes = try? fileManager.attributesOfItem(atPath: current.path),
                  attributes[.type] as? FileAttributeType == .typeDirectory,
                  untrustedPathRejection(current.path, fileManager: fileManager, allowRootStickyDirectory: allowSticky) == nil
            else { return false }
            if current.path == "/" { return true }
            current.deleteLastPathComponent()
            allowSticky = true
        }
    }

    // Runtime objects are only ever built from a compiler-owned, verified
    // KSwiftK package root. The process working directory is deliberately not
    // a candidate: it belongs to the project being compiled, and an
    // attacker-controlled Package.swift found there would be evaluated —
    // together with its build plugins — with the compiler user's privileges
    // before any Kotlin output runs (KUU-788).
    static func runtimePackageRootURL(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> URL {
        let memoKey = "root\u{0}\(environment["KSWIFTK_PACKAGE_ROOT"] ?? "")"
        if let cachedPath = runtimeBuildCacheKeyMemo.value(for: memoKey) {
            return URL(fileURLWithPath: cachedPath, isDirectory: true)
        }
        let resolved = try resolveRuntimePackageRootURL(environment: environment)
        runtimeBuildCacheKeyMemo.store(resolved.path, for: memoKey)
        return resolved
    }

    private static func resolveRuntimePackageRootURL(
        environment: [String: String]
    ) throws -> URL {
        let overridePath = environment["KSWIFTK_PACKAGE_ROOT"].flatMap { $0.isEmpty ? nil : $0 }
        var overrideCandidate: URL?
        var overrideRejection: String?
        var results: [(candidate: URL?, rejection: String?)] = []
        var plannerCandidates: [LeanRuntimePackageRootPlanner.Candidate] = []
        var selection = LeanRuntimePackageRootPlanner.Decision.noCandidate

        if let overridePath {
            overrideCandidate = firstAncestorContainingPackage(
                startingAt: URL(fileURLWithPath: overridePath, isDirectory: true)
            )
            overrideRejection = overrideCandidate.flatMap(runtimePackageRootRejection)
            if overrideCandidate != nil {
                results.append((overrideCandidate, overrideRejection))
                plannerCandidates.append(.init(
                    origin: .explicitOverride,
                    status: overrideRejection == nil ? .verified : .rejected
                ))
            }
            selection = LeanRuntimePackageRootPlanner.select(
                isOverride: true,
                candidates: plannerCandidates
            )
        } else {
            let starts = runtimePackageRootSearchStarts()
            for (origin, searchStart) in starts {
                let candidate = firstAncestorContainingPackage(startingAt: searchStart)
                let rejection = candidate.flatMap(runtimePackageRootRejection)
                results.append((candidate, rejection))
                plannerCandidates.append(.init(
                    origin: origin,
                    status: candidate == nil ? .noPackageFound : (rejection == nil ? .verified : .rejected)
                ))
                selection = LeanRuntimePackageRootPlanner.select(
                    isOverride: false,
                    candidates: plannerCandidates
                )
                if case let .selected(index) = selection {
                    guard results.indices.contains(index), let candidate = results[index].candidate else {
                        throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean selected a missing package root")
                    }
                    return candidate
                }
            }
        }

        switch selection {
        case .explicitNotFound:
            guard let overridePath else {
                throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean returned an invalid override selection")
            }
            throw CodegenRuntimeSupportError.runtimePackageRootUnavailable(
                "KSWIFTK_PACKAGE_ROOT '\(overridePath)' has no Package.swift in its directory or ancestors"
            )
        case let .explicitAccepted(index):
            guard results.indices.contains(index), let candidate = overrideCandidate else {
                throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean selected a missing package root")
            }
            return candidate
        case let .explicitRejected(index):
            guard results.indices.contains(index), let overridePath, let candidate = overrideCandidate,
                  let rejection = overrideRejection else {
                throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean rejected a verified package root")
            }
            throw CodegenRuntimeSupportError.untrustedRuntimePackageRoot(
                "KSWIFTK_PACKAGE_ROOT '\(overridePath)' resolved to '\(candidate.path)', which failed verification: \(rejection)"
            )
        case .selected:
            throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean returned an invalid search selection")
        case let .firstRejection(index):
            guard results.indices.contains(index), let candidate = results[index].candidate,
                  let rejection = results[index].rejection else {
                throw CodegenRuntimeSupportError.runtimePackageRootUnavailable("Lean selected a missing package root rejection")
            }
            throw CodegenRuntimeSupportError.runtimePackageRootUnavailable(
                "the discovered package root was rejected: '\(candidate.path)': \(rejection)"
            )
        case .noCandidate:
            throw CodegenRuntimeSupportError.runtimePackageRootUnavailable(
                "no Package.swift was found near the kswiftc executable or its build-time source path"
            )
        }
    }

    // Anchors whose ancestors are searched for the compiler-owned package
    // root, in priority order: the real executable path — not
    // CommandLine.arguments[0], which a launcher can rewrite — then the
    // build-time source path embedded via #filePath. Exposed for testing.
    static func runtimePackageRootSearchStarts(
        executableURL: URL? = currentExecutableURL()
    ) -> [(origin: LeanRuntimePackageRootPlanner.Origin, url: URL)] {
        var starts: [LeanRuntimePackageRootPlanner.Origin: URL] = [
            .buildTimeSource: runtimeSourceCheckoutRootURL,
        ]
        if let executableURL {
            starts[.executable] = executableURL.deletingLastPathComponent()
        }
        return LeanRuntimePackageRootPlanner.searchOrder(includeExecutable: executableURL != nil).compactMap { origin in
            starts[origin].map { (origin, $0) }
        }
    }

    static let runtimeSourceCheckoutRootURL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    private static func currentExecutableURL() -> URL? {
#if canImport(Darwin)
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
        var length = UInt32(buffer.count)
        guard _NSGetExecutablePath(&buffer, &length) == 0 else {
            return nil
        }
        return buffer.withUnsafeBufferPointer {
            URL(fileURLWithPath: String(cString: $0.baseAddress!))
        }
#elseif os(Linux)
        return URL(fileURLWithPath: "/proc/self/exe").resolvingSymlinksInPath()
#else
        return nil
#endif
    }

    static func runtimePackageRootRejection(_ root: URL) -> String? {
        let fileManager = FileManager.default
        guard let root = canonicalRuntimeURL(root), runtimeDirectoryChainIsTrusted(root) else {
            return "untrusted package directory '\(root.path)'"
        }

        guard let rootEntries = try? fileManager.contentsOfDirectory(atPath: root.path) else {
            return "cannot enumerate package directory"
        }
        let alternateManifests = rootEntries.filter { $0.hasPrefix("Package@swift-") && $0.hasSuffix(".swift") }
        for name in ["Package.swift"] + alternateManifests {
            let manifestURL = root.appendingPathComponent(name)
            if let reason = untrustedPathRejection(manifestURL.path, fileManager: fileManager) { return reason }
            guard (try? manifestURL.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
                  let manifest = try? String(contentsOf: manifestURL, encoding: .utf8),
                  manifest.range(of: #"name:\s*"KSwiftK""#, options: .regularExpression) != nil
            else {
                return "\(name) is not a KSwiftK package manifest"
            }
        }
        let sources = root.appendingPathComponent("Sources", isDirectory: true)
        if let reason = untrustedPathRejection(sources.path, fileManager: fileManager) {
            return reason
        }

        for component in ["Sources/Runtime", "Sources/RuntimeABI", "Sources/RuntimeCAtomics", "Sources/CSQLite"] {
            let directoryURL = root.appendingPathComponent(component, isDirectory: true)
            var directoryFlag: ObjCBool = false
            guard fileManager.fileExists(atPath: directoryURL.path, isDirectory: &directoryFlag),
                  directoryFlag.boolValue else {
                return "missing Runtime source directory '\(component)'"
            }
            if let reason = untrustedPathRejection(directoryURL.path, fileManager: fileManager) {
                return reason
            }
            guard let enumerator = fileManager.enumerator(
                at: directoryURL,
                includingPropertiesForKeys: nil,
                options: []
            ) else {
                return "cannot enumerate '\(component)'"
            }
            for case let entryURL as URL in enumerator {
                if let reason = untrustedPathRejection(entryURL.path, fileManager: fileManager) {
                    return reason
                }
            }
        }
        return nil
    }

    private static func untrustedPathRejection(
        _ path: String, fileManager: FileManager, allowRootStickyDirectory: Bool = false
    ) -> String? {
        guard let attributes = try? fileManager.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType != .typeSymbolicLink
        else {
            return "'\(path)': attributes could not be read"
        }
        guard let owner = (attributes[.ownerAccountID] as? NSNumber)?.uint32Value,
              owner == 0 || owner == getuid() else {
            return "'\(path)': not owned by the current user or root"
        }
        guard let permissions = (attributes[.posixPermissions] as? NSNumber)?.uint16Value else {
            return "'\(path)': permissions could not be read"
        }
        let rootStickyDirectory = allowRootStickyDirectory && owner == 0 && permissions & 0o1000 != 0
            && attributes[.type] as? FileAttributeType == .typeDirectory
        guard permissions & 0o022 == 0 || rootStickyDirectory else {
            return "'\(path)': writable by other users"
        }
        return nil
    }

    private static func firstAncestorContainingPackage(startingAt url: URL) -> URL? {
        var current = url.standardizedFileURL
        let fileManager = FileManager.default
        while true {
            if fileManager.fileExists(atPath: current.appendingPathComponent("Package.swift").path) {
                return canonicalRuntimeURL(current)
            }
            let parent = current.deletingLastPathComponent()
            if parent.path == current.path {
                return nil
            }
            current = parent
        }
    }

    private static func runtimeBuildScratchDirectory(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration
    ) throws -> URL {
        try runtimeSharedScratchRoot()
            .appendingPathComponent(
                runtimeBuildCacheKey(target: target, configuration: configuration),
                isDirectory: true
            )
    }

    static func runtimeBuildCacheKey(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration
    ) throws -> String {
        try runtimeBuildCacheKey(target: target, configuration: configuration, packageRoot: runtimePackageRootURL())
    }

    private static func runtimeBuildCacheKey(
        target: TargetTriple,
        configuration: RuntimeBuildConfiguration,
        packageRoot: URL
    ) throws -> String {
        let memoKey = [configuration.rawValue, targetTripleString(target), packageRoot.standardizedFileURL.path]
            .joined(separator: "\u{0}")
        if let memoized = runtimeBuildCacheKeyMemo.value(for: memoKey) {
            return memoized
        }
        let triple = targetTripleString(target)
        guard !triple.contains("/"), !triple.utf8.contains(0), triple != ".", triple != ".." else {
            throw CodegenRuntimeSupportError.runtimeBuildFailed("invalid Runtime build target")
        }
        let key = "runtime-nocov-v6-\(configuration.rawValue)-\(triple)-\(try runtimeSourceFingerprint(packageRoot: packageRoot))"
        runtimeBuildCacheKeyMemo.store(key, for: memoKey)
        return key
    }

    private static func runtimeSourceListing(
        packageRoot: URL
    ) -> [(module: String, modulePrefix: String, files: [URL]?)] {
        let sourcesURL = packageRoot.appendingPathComponent("Sources", isDirectory: true)
        var listing: [(module: String, modulePrefix: String, files: [URL]?)] = []
        let modules: [(String, Set<String>)] = [
            ("Runtime", ["swift"]),
            ("RuntimeABI", ["swift"]),
            ("RuntimeCAtomics", ["c", "h"]),
            ("CSQLite", ["h", "modulemap"]),
        ]
        for (module, extensions) in modules {
            let moduleURL = sourcesURL.appendingPathComponent(module, isDirectory: true)
            let modulePrefix = moduleURL.standardizedFileURL.path + "/"
            guard let enumerator = FileManager.default.enumerator(
                at: moduleURL,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else {
                listing.append((module, modulePrefix, nil))
                continue
            }
            let files = (enumerator.allObjects as? [URL] ?? [])
                .filter { extensions.contains($0.pathExtension) }
                .sorted { $0.path < $1.path }
            listing.append((module, modulePrefix, files))
        }
        return listing
    }

    private static func runtimeSourceFingerprint(packageRoot: URL) throws -> String {
        try runtimeSourceFingerprint(
            packageRoot: packageRoot,
            scratchRoot: runtimeSharedScratchRoot()
        )
    }

    package static func runtimeSourceFingerprint(packageRoot: URL, scratchRoot: URL) throws -> String {
        let signature = runtimeSourcesSignature(packageRoot: packageRoot)
        if let persisted = persistedRuntimeFingerprints(scratchRoot: scratchRoot)[signature] {
            return persisted
        }
        // Preserve the historical decoded UTF-8 stream and delimiter bytes,
        // without keeping a second aggregate copy of the entire runtime source.
        var hasher = StableFNV1a64.Hasher()
        for (module, modulePrefix, files) in runtimeSourceListing(packageRoot: packageRoot) {
            guard let files else {
                hasher.update(bytes: "\(module)-sources-missing\u{1}".utf8)
                continue
            }
            for fileURL in files {
                let fullPath = fileURL.standardizedFileURL.path
                let relativePath = fullPath.hasPrefix(modulePrefix)
                    ? String(fullPath.dropFirst(modulePrefix.count))
                    : fileURL.lastPathComponent
                hasher.update(bytes: module.utf8)
                hasher.update(bytes: "/".utf8)
                hasher.update(bytes: relativePath.utf8)
                hasher.update(bytes: "\u{0}".utf8)
                if let data = try? Data(contentsOf: fileURL) {
                    // Decode each file separately exactly as before, including
                    // replacement characters for malformed UTF-8.
                    hasher.update(bytes: String(decoding: data, as: UTF8.self).utf8)
                }
                hasher.update(bytes: "\u{1}".utf8)
            }
        }
        let fingerprint = hasher.hexString(zeroPadded: false)
        persistRuntimeFingerprint(fingerprint, for: signature, scratchRoot: scratchRoot)
        return fingerprint
    }

    private static func runtimeSourcesSignature(packageRoot: URL) -> String {
        var hasher = StableFNV1a64.Hasher()
        for (module, modulePrefix, files) in runtimeSourceListing(packageRoot: packageRoot) {
            hasher.update(bytes: module.utf8)
            guard let files else {
                hasher.update(bytes: "missing".utf8)
                continue
            }
            for fileURL in files {
                let fullPath = fileURL.standardizedFileURL.path
                let relativePath = fullPath.hasPrefix(modulePrefix)
                    ? String(fullPath.dropFirst(modulePrefix.count))
                    : fileURL.lastPathComponent
                var info = stat()
                let record = fullPath.withCString { stat($0, &info) == 0 }
                    ? "\(relativePath)\u{0}\(info.st_size)\u{0}\(fileMtimeNanos(info))\u{0}\(info.st_ino)"
                    : "\(relativePath)\u{0}unreadable"
                hasher.update(bytes: record.utf8)
            }
        }
        return hasher.hexString()
    }

    private static func fileMtimeNanos(_ info: stat) -> Int64 {
        #if canImport(Darwin)
            Int64(info.st_mtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_mtimespec.tv_nsec)
        #else
            Int64(info.st_mtim.tv_sec) * 1_000_000_000 + Int64(info.st_mtim.tv_nsec)
        #endif
    }

    private static let persistedRuntimeFingerprintName = "source-fingerprints.json"
    private static let maxPersistedRuntimeFingerprints = 16

    private static func persistedRuntimeFingerprints(scratchRoot: URL) -> [String: String] {
        guard let root = canonicalRuntimeURL(scratchRoot) else { return [:] }
        let url = root.appendingPathComponent(persistedRuntimeFingerprintName)
        guard runtimeDirectoryChainIsTrusted(root),
              untrustedPathRejection(url.path, fileManager: .default) == nil,
              (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true,
              let data = try? Data(contentsOf: url),
              let entries = try? JSONDecoder().decode([String: String].self, from: data)
        else {
            return [:]
        }
        return entries.filter { _, value in
            (1...16).contains(value.utf8.count) && value.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
        }
    }

    private static func persistRuntimeFingerprint(
        _ fingerprint: String,
        for signature: String,
        scratchRoot: URL
    ) {
        var entries = persistedRuntimeFingerprints(scratchRoot: scratchRoot)
        entries[signature] = fingerprint
        if entries.count > maxPersistedRuntimeFingerprints {
            entries = [signature: fingerprint]
        }
        guard let data = try? JSONEncoder().encode(entries),
              let root = try? prepareTrustedRuntimeDirectory(scratchRoot)
        else { return }
        try? data.write(
            to: root.appendingPathComponent(persistedRuntimeFingerprintName),
            options: .atomic
        )
    }

    private static func systemErrorDescription(_ operation: String) -> String {
        "\(operation) failed: \(String(cString: strerror(errno)))"
    }
}
