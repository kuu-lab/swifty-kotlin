import CompilerCore
import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

enum MacOSPrelinkedObjects {
    private static let cacheVersion = "macos-prelink-v1"
    private static let lock = NSLock()
    private static let defaultByteLimit: UInt64 = 4 * 1024 * 1024 * 1024
    private static let newestEntriesAlwaysKept = 2
    private static let recentUseInterval: TimeInterval = 10 * 60
    private static let abandonedTemporaryInterval: TimeInterval = 60 * 60

    final class Leases {
        private var descriptors: [Int32] = []

        func hold(_ path: String) -> Bool {
            let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
            guard descriptor >= 0 else { return false }
            _ = futimens(descriptor, nil)
            guard flock(descriptor, LOCK_SH) == 0 else {
                close(descriptor)
                return true
            }
            var status = stat()
            guard fstat(descriptor, &status) == 0, status.st_nlink > 0 else {
                close(descriptor)
                return false
            }
            descriptors.append(descriptor)
            return true
        }

        func release() {
            descriptors.forEach { _ = close($0) }
            descriptors = []
        }

        deinit { release() }
    }

    static func resolve(
        inputs: [String],
        forceLoadPaths: [String] = [],
        cacheDirectory: URL,
        driver: String,
        target: String,
        phaseTimer: PhaseTimer? = nil,
        environment: [String: String] = ProcessInfo.processInfo.environment,
        leases: Leases? = nil,
        build: (([String], [String], URL) throws -> Void)? = nil
    ) -> String? {
        guard inputs.count > 2,
              environment["KSWIFTK_NO_LINK_PRELINK"] != "1"
        else { return nil }

        lock.lock()
        defer { lock.unlock() }

        let leases = leases ?? Leases()
        var keyParts = [cacheVersion, driver, fileSignature(driver) ?? "missing", target]
        for input in inputs {
            guard let signature = fileSignature(input) else { return nil }
            keyParts.append(input)
            keyParts.append(signature)
        }
        for path in forceLoadPaths {
            guard let signature = fileSignature(path) else { return nil }
            keyParts.append("force_load")
            keyParts.append(path)
            keyParts.append(signature)
        }
        let key = CodegenRuntimeSupport.stableFNV1a64Hex(keyParts.joined(separator: "\u{0}"))
        let cacheDirectory = artifactFixtureCacheDirectory(
            inputs: inputs, forceLoadPaths: forceLoadPaths, environment: environment
        ) ?? cacheDirectory
        let cached = cacheDirectory.appendingPathComponent("prelinked-\(key).o")

        if TrustedFileSystem.isTrustedDirectory(cacheDirectory.path),
           MacOSLinkerPlan.trustedCacheFile(cached),
           leases.hold(cached.path) {
            return cached.path
        }

        try? FileManager.default.createDirectory(
            at: cacheDirectory, withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        guard TrustedFileSystem.isTrustedDirectory(cacheDirectory.path) else { return nil }

        let temporary = cacheDirectory
            .appendingPathComponent("prelinked-\(key)-\(UUID().uuidString).tmp.o")
        defer { try? FileManager.default.removeItem(at: temporary) }
        do {
            if let build {
                try build(inputs, forceLoadPaths, temporary)
            } else {
                _ = try CommandRunner.run(
                    executable: driver,
                    arguments: ["-r", "-nostdlib", "-target", target] + inputs
                        + forceLoadPaths.map { "-Wl,-force_load,\($0)" }
                        + ["-o", temporary.path],
                    phaseTimer: phaseTimer, subPhaseName: "Link/clang-prelink"
                )
            }
        } catch {
            return nil
        }
        guard FileManager.default.fileExists(atPath: temporary.path) else { return nil }
        try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: temporary.path)

        guard publish(temporary, to: cached) else { return nil }
        _ = leases.hold(cached.path)
        prune(cacheDirectory, environment: environment)
        return cached.path
    }

    private static func publish(_ temporary: URL, to cached: URL) -> Bool {
        if (try? FileManager.default.moveItem(at: temporary, to: cached)) != nil {
            return true
        }
        if MacOSLinkerPlan.trustedCacheFile(cached) {
            return true
        }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: cached.path, isDirectory: &isDirectory),
           !isDirectory.boolValue {
            try? FileManager.default.removeItem(at: cached)
        }
        return (try? FileManager.default.moveItem(at: temporary, to: cached)) != nil
    }

    private static func prune(_ directory: URL, environment: [String: String]) {
        let limit = environment["KSWIFTK_PRELINK_CACHE_LIMIT_BYTES"].flatMap { UInt64($0) } ?? defaultByteLimit
        guard limit > 0,
              let names = try? FileManager.default.contentsOfDirectory(atPath: directory.path)
        else { return }

        let now = Date().timeIntervalSince1970
        var entries: [(path: String, lastUse: TimeInterval, bytes: UInt64)] = []
        for name in names {
            let isEntry = name.range(of: #"^prelinked-[0-9a-f]{1,16}\.o$"#, options: .regularExpression) != nil
            let isTemporary = name.range(
                of: #"^prelinked-[0-9a-f]{1,16}-[0-9A-F-]{36}\.tmp\.o$"#, options: .regularExpression
            ) != nil
            guard isEntry || isTemporary else { continue }
            let path = directory.appendingPathComponent(name).path
            var status = stat()
            guard lstat(path, &status) == 0,
                  status.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG),
                  status.st_uid == geteuid()
            else { continue }
            #if os(Linux)
            let lastUse = TimeInterval(status.st_mtim.tv_sec)
            #else
            let lastUse = TimeInterval(status.st_mtimespec.tv_sec)
            #endif
            if isEntry {
                entries.append((path, lastUse, UInt64(status.st_blocks) * 512))
            } else if now - lastUse > abandonedTemporaryInterval {
                _ = unlink(path)
            }
        }

        var total: UInt64 = 0
        for (index, entry) in entries.sorted(by: { $0.lastUse > $1.lastUse }).enumerated() {
            total += entry.bytes
            guard index >= newestEntriesAlwaysKept, total > limit,
                  now - entry.lastUse > recentUseInterval
            else { continue }
            removeUnlessInUse(entry.path)
        }
    }

    private static func removeUnlessInUse(_ path: String) {
        let descriptor = open(path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW)
        guard descriptor >= 0 else { return }
        defer { close(descriptor) }
        guard flock(descriptor, LOCK_EX | LOCK_NB) == 0 else { return }
        _ = unlink(path)
    }

    /// The artifact-suite runner explicitly owns this temporary root until
    /// its test process exits. Keep prelinks of its fresh inputs in that
    /// lifetime, including repeated consumers, instead of accumulating
    /// entries in the shared runtime cache for paths that will disappear.
    private static func artifactFixtureCacheDirectory(
        inputs: [String], forceLoadPaths: [String], environment: [String: String]
    ) -> URL? {
        guard let path = environment["KSWIFTK_TEST_ARTIFACT_TMPDIR"], path.hasPrefix("/") else {
            return nil
        }
        let components = path.split(separator: "/")
        guard !components.isEmpty, !components.contains("."), !components.contains(".."),
              let attributes = try? FileManager.default.attributesOfItem(atPath: path),
              attributes[.type] as? FileAttributeType == .typeDirectory,
              (attributes[.ownerAccountID] as? NSNumber)?.uint32Value == UInt32(geteuid()),
              (attributes[.posixPermissions] as? NSNumber)?.uint16Value == 0o700
        else { return nil }

        let root = URL(fileURLWithPath: path, isDirectory: true)
            .resolvingSymlinksInPath().standardizedFileURL
        let prefix = root.path + "/"
        func isFixtureInput(_ input: String) -> Bool {
            URL(fileURLWithPath: input).resolvingSymlinksInPath().standardizedFileURL.path
                .hasPrefix(prefix)
        }
        guard inputs.contains(where: isFixtureInput) || forceLoadPaths.contains(where: isFixtureInput) else {
            return nil
        }
        let directory = root.appendingPathComponent("link-prelinked", isDirectory: true)
        // A preexisting child alias would not have the fixture root's
        // cleanup lifetime. Keep the ordinary cache in that case.
        if let attributes = try? FileManager.default.attributesOfItem(atPath: directory.path),
           attributes[.type] as? FileAttributeType != .typeDirectory {
            return nil
        }
        guard directory.resolvingSymlinksInPath().standardizedFileURL.path == directory.path else {
            return nil
        }
        return directory
    }

    private static func fileSignature(_ path: String) -> String? {
        var status = stat()
        guard path.withCString({ stat($0, &status) }) == 0 else { return nil }
        #if os(Linux)
        let seconds = status.st_mtim.tv_sec
        let nanoseconds = status.st_mtim.tv_nsec
        #else
        let seconds = status.st_mtimespec.tv_sec
        let nanoseconds = status.st_mtimespec.tv_nsec
        #endif
        return [status.st_dev, status.st_ino, status.st_size, seconds, nanoseconds]
            .map { String(describing: $0) }
            .joined(separator: ":")
    }
}
