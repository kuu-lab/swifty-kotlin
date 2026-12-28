import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

/// The cache is a security boundary, not trusted workspace input: a poisoned
/// cache must never be able to substitute attacker-chosen build outputs.
///
/// Two layers are enforced:
/// - Location: a cache directory must be a private, current-user-owned
///   directory — never a symlink and never accessible by group/other. For the
///   managed default location every ancestor inside the per-user cache root
///   is validated the same way.
/// - Integrity: every file read back must match `integrity.json`, a keyed
///   HMAC-SHA256 index written at save time. The MAC key lives in the
///   per-user cache root outside any workspace, so a repository can never
///   carry a self-authenticating cache.
///
/// Anything that fails validation is a cache miss and falls back to a full
/// build.
enum IncrementalCacheTrust {
    enum LocationTrust {
        case trusted
        case missing
        case untrusted(String)
    }

    private static let directoryMode: mode_t = 0o700
    private static let keyFileMode: mode_t = 0o600
    static let integrityIndexName = "integrity.json"
    static let integrityKeyName = "incremental-cache.key"

    private static let supportedIndexVersion = 1
    // Resource policy, not a format change: oversized metadata is a cache
    // miss. Normal keys are generated at 32 bytes; allow legacy keys up to
    // 64 KiB (without truncation or replacement). The index budget applies
    // to encoded JSON bytes, not decoder working memory.
    static let maximumIntegrityKeyBytes = 64 * 1024
    static let maximumIntegrityIndexBytes = 16 * 1024 * 1024

    private struct IntegrityIndex: Codable {
        struct Entry: Codable {
            let path: String
            let sha256: String
        }
        let version: Int
        let entries: [Entry]
        let mac: String
    }


    static func validateLocation(cachePath: String, managedAncestorBase: String?) -> LocationTrust {
        let fm = FileManager.default
        guard fm.fileExists(atPath: cachePath) else {
            return .missing
        }
        for component in strictComponents(cachePath: cachePath, managedAncestorBase: managedAncestorBase) {
            if let violation = privateDirectoryViolation(at: component) {
                return .untrusted(violation)
            }
        }
        if let base = managedAncestorBase.map(normalize) {
            let parent = parentPath(of: base)
            if parent != base, let violation = sharedDirectoryViolation(at: parent) {
                return .untrusted(violation)
            }
        }
        return .trusted
    }

    static func ensureSecureLocation(cachePath: String, managedAncestorBase: String?) -> Bool {
        guard !cachePath.utf8.contains(0), managedAncestorBase?.utf8.contains(0) != true else { return false }
        let fm = FileManager.default
        if let base = managedAncestorBase.map(normalize) {
            let parent = parentPath(of: base)
            if parent != base {
                if !fm.fileExists(atPath: parent) {
                    try? fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
                }
                if sharedDirectoryViolation(at: parent) != nil {
                    return false
                }
            }
            for component in strictComponents(cachePath: cachePath, managedAncestorBase: base).reversed() {
                if !secureDirectory(at: component) {
                    return false
                }
            }
            return true
        }
        return secureDirectory(at: normalize(cachePath))
    }

    private static func strictComponents(cachePath: String, managedAncestorBase: String?) -> [String] {
        let leaf = normalize(cachePath)
        guard let base = managedAncestorBase.map(normalize) else {
            return [leaf]
        }
        var components: [String] = []
        var cursor = leaf
        while true {
            components.append(cursor)
            if cursor == base {
                return components
            }
            let parent = parentPath(of: cursor)
            if parent == cursor {
                return [leaf]
            }
            cursor = parent
        }
    }

    private static func privateDirectoryViolation(at path: String) -> String? {
        guard let info = lstatInfo(path) else {
            return "'\(path)' is missing"
        }
        guard info.isDirectory, !info.isSymlink else {
            return "'\(path)' is a symlink or not a directory"
        }
        guard info.uid == geteuid() else {
            return "'\(path)' is not owned by the current user"
        }
        guard info.mode & 0o077 == 0 else {
            return "'\(path)' grants group/other access"
        }
        return nil
    }

    private static func sharedDirectoryViolation(at path: String) -> String? {
        guard let info = lstatInfo(path) else {
            return "'\(path)' is missing"
        }
        guard info.isDirectory, !info.isSymlink else {
            return "'\(path)' is a symlink or not a directory"
        }
        guard info.uid == geteuid() else {
            return "'\(path)' is not owned by the current user"
        }
        guard info.mode & 0o022 == 0 else {
            return "'\(path)' is writable by group/other"
        }
        return nil
    }

    private static func secureDirectory(at path: String) -> Bool {
        let fm = FileManager.default
        if lstatInfo(path) == nil {
            let parent = parentPath(of: path)
            if !parent.isEmpty, parent != path, !fm.fileExists(atPath: parent) {
                try? fm.createDirectory(atPath: parent, withIntermediateDirectories: true)
            }
            _ = path.withCString { mkdir($0, directoryMode) }
        }
        guard let descriptor = openOwnedItem(at: path, flags: O_DIRECTORY, kind: mode_t(S_IFDIR)) else {
            return false
        }
        defer { close(descriptor) }
        guard fchmod(descriptor, directoryMode) == 0 else { return false }
        var secured = stat()
        return fstat(descriptor, &secured) == 0
            && (secured.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR)
            && secured.st_uid == geteuid() && (secured.st_mode & 0o077 == 0)
    }


    static func readIntegrityIndex(cachePath: String) -> [String: String]? {
        guard let key = integrityKey(createIfMissing: false) else { return nil }
        return readIntegrityIndex(cachePath: cachePath, key: key)
    }

    // The explicit key also permits isolated, disposable authentication
    // fixtures without reading or altering the real user's integrity key.
    static func readIntegrityIndex(cachePath: String, key: Data) -> [String: String]? {
        guard let data = readContainedRegularFile(
                  cachePath: cachePath,
                  relativePath: integrityIndexName,
                  maximumBytes: maximumIntegrityIndexBytes
              ),
              let index = try? JSONDecoder().decode(IntegrityIndex.self, from: data),
              index.version == supportedIndexVersion,
              secureCompare(index.mac, mac(for: index.entries, key: key))
        else {
            return nil
        }
        return Dictionary(uniqueKeysWithValues: index.entries.map { ($0.path, $0.sha256) })
    }

    @discardableResult
    static func writeIntegrityIndex(cachePath: String) -> [String: String]? {
        guard let key = integrityKey(createIfMissing: true) else { return nil }
        return writeIntegrityIndex(cachePath: cachePath, key: key)
    }

    // Explicit fixture key avoids touching the real user key in tests.
    static func writeIntegrityIndex(cachePath: String, key: Data) -> [String: String]? {
        guard let rootFD = openPrivateCacheRoot(cachePath) else { return nil }
        defer { close(rootFD) }
        return writeIntegrityIndex(in: rootFD, key: key)
    }

    static func writeIntegrityIndex(in rootFD: Int32) -> [String: String]? {
        guard let key = integrityKey(createIfMissing: true) else { return nil }
        return writeIntegrityIndex(in: rootFD, key: key)
    }

    static func writeIntegrityIndex(
        in rootFD: Int32,
        key: Data,
        maximumIndexBytes: Int = IncrementalCacheTrust.maximumIntegrityIndexBytes
    ) -> [String: String]? {
        guard maximumIndexBytes >= 0, maximumIndexBytes <= maximumIntegrityIndexBytes,
              isPrivateCacheRoot(rootFD),
              var entries = collectIntegrityEntries(in: rootFD, maximumIndexBytes: maximumIndexBytes)
        else { return nil }
        // Do not publish an ambiguous dictionary (e.g. canonically equivalent
        // Unicode names on a filesystem that distinguishes their byte forms).
        guard Set(entries.map(\.path)).count == entries.count else { return nil }
        entries.sort { $0.path < $1.path }
        let index = IntegrityIndex(
            version: supportedIndexVersion,
            entries: entries,
            mac: mac(for: entries, key: key)
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(index), data.count <= maximumIndexBytes,
              CacheSecurity.writeAtomicFile(in: rootFD, filename: integrityIndexName, data: data)
        else { return nil }
        return Dictionary(uniqueKeysWithValues: index.entries.map { ($0.path, $0.sha256) })
    }

    private struct IndexWalkFrame {
        let fd: Int32
        let prefix: String
        let names: [String]
        var nextIndex = 0
    }

    /// Use a fresh directory cursor instead of dup, which shares the caller's
    /// directory offset. Reject malformed names and readdir errors rather than
    /// publishing an incomplete authenticated index.
    private static func entryNames(in directoryFD: Int32) -> [String]? {
        let cursorFD = openat(directoryFD, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard cursorFD >= 0 else { return nil }
        guard let directory = fdopendir(cursorFD) else {
            close(cursorFD)
            return nil
        }
        defer { closedir(directory) }
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else { return errno == 0 ? names : nil }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: 1) {
                    String(validatingCString: $0)
                }
            }
            guard let name, !name.isEmpty else { return nil }
            if name != "." && name != ".." { names.append(name) }
        }
    }

    /// Enumerate only beneath the held root descriptor. Explicit DFS frames
    /// avoid recursion on attacker-controlled directory depth and close each
    /// owned subdirectory descriptor either on completion or early failure.
    private static func collectIntegrityEntries(
        in rootFD: Int32, maximumIndexBytes: Int
    ) -> [IntegrityIndex.Entry]? {
        guard let rootNames = entryNames(in: rootFD) else { return nil }
        var stack = [IndexWalkFrame(fd: rootFD, prefix: "", names: rootNames)]
        defer {
            for frame in stack where frame.fd != rootFD { close(frame.fd) }
        }
        var entries: [IntegrityIndex.Entry] = []
        var minimumEncodedBytes = 0
        while let frame = stack.last {
            if frame.nextIndex == frame.names.count {
                _ = stack.removeLast()
                if frame.fd != rootFD { close(frame.fd) }
                continue
            }
            let name = frame.names[frame.nextIndex]
            stack[stack.count - 1].nextIndex += 1
            let relative = frame.prefix + name
            if relative == integrityIndexName { continue }

            var expected = stat()
            guard fstatat(frame.fd, name, &expected, AT_SYMLINK_NOFOLLOW) == 0 else { return nil }
            let kind = expected.st_mode & mode_t(S_IFMT)
            // Keep existing enumeration semantics: symlinks and special
            // files are not indexed and are never opened or followed.
            guard kind == mode_t(S_IFDIR) || kind == mode_t(S_IFREG) else { continue }
            guard CacheSecurity.isOwnerAndModeSecure(st: expected) else { return nil }
            let flags = kind == mode_t(S_IFDIR) ? O_DIRECTORY : 0
            let fd = openat(frame.fd, name, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | flags)
            guard fd >= 0 else { return nil }
            var actual = stat()
            guard fstat(fd, &actual) == 0,
                  (actual.st_mode & mode_t(S_IFMT)) == kind,
                  CacheSecurity.isOwnerAndModeSecure(st: actual),
                  actual.st_dev == expected.st_dev, actual.st_ino == expected.st_ino
            else {
                close(fd)
                return nil
            }
            if kind == mode_t(S_IFDIR) {
                guard let names = entryNames(in: fd) else {
                    close(fd)
                    return nil
                }
                stack.append(IndexWalkFrame(fd: fd, prefix: relative + "/", names: names))
            } else {
                // Each row necessarily contains its UTF-8 path and 64 digest
                // hex bytes, even before JSON punctuation/escaping. Stop
                // accumulating rows when that lower bound exceeds the budget.
                let remaining = maximumIndexBytes - minimumEncodedBytes
                guard remaining >= 64, relative.utf8.count <= remaining - 64 else {
                    close(fd)
                    return nil
                }
                minimumEncodedBytes += relative.utf8.count + 64
                let data = readDescriptor(fd)
                close(fd)
                guard let data else { return nil }
                entries.append(IntegrityIndex.Entry(path: relative, sha256: FileFingerprint.sha256Hex(data)))
            }
        }
        return entries
    }

    static func authenticatedFileData(
        cachePath: String,
        relativePath: String,
        index: [String: String]
    ) -> Data? {
        guard let expectedDigest = index[relativePath] else {
            return nil
        }
        guard let data = readContainedRegularFile(cachePath: cachePath, relativePath: relativePath),
              FileFingerprint.sha256Hex(data) == expectedDigest
        else {
            return nil
        }
        return data
    }

    /// Traverse only beneath an opened private cache directory, rejecting
    /// symlinks at every descendant component. Read the same regular file
    /// descriptor whose ownership and mode were validated; no path reopen.
    /// This does not pin later callers' independent path-based restore steps.
    private static func readContainedRegularFile(
        cachePath: String, relativePath: String, maximumBytes: Int? = nil
    ) -> Data? {
        guard !cachePath.utf8.contains(0), !relativePath.utf8.contains(0),
              !relativePath.isEmpty, !relativePath.hasPrefix("/")
        else { return nil }
        let components = relativePath.components(separatedBy: "/")
        guard components.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }),
              let filename = components.last,
              let rootFD = openPrivateCacheRoot(cachePath)
        else { return nil }
        defer { close(rootFD) }

        var currentFD = rootFD
        defer {
            if currentFD != rootFD { close(currentFD) }
        }
        for component in components.dropLast() {
            let nextFD = openat(currentFD, component, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
            guard nextFD >= 0 else { return nil }
            var info = stat()
            guard fstat(nextFD, &info) == 0,
                  (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR),
                  CacheSecurity.isOwnerAndModeSecure(st: info)
            else {
                close(nextFD)
                return nil
            }
            if currentFD != rootFD { close(currentFD) }
            currentFD = nextFD
        }

        let fileFD = openat(currentFD, filename, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK)
        guard fileFD >= 0 else { return nil }
        defer { close(fileFD) }
        var info = stat()
        guard fstat(fileFD, &info) == 0,
              (info.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              CacheSecurity.isOwnerAndModeSecure(st: info)
        else { return nil }
        return readDescriptor(fileFD, maximumBytes: maximumBytes)
    }

    static func verifyArtifact(
        cachePath: String,
        artifact: CachedOutputArtifact,
        index: [String: String]
    ) -> Bool {
        let root = normalize(cachePath)
        let relative = artifact.relativePath
        switch artifact.kind {
        case .file:
            return authenticatedFileData(cachePath: root, relativePath: relative, index: index) != nil
        case .directory:
            let directoryPath = root + "/" + relative
            guard let info = lstatInfo(directoryPath), info.isDirectory else {
                return false
            }
            var onDisk: Set<String> = []
            guard let enumerator = FileManager.default.enumerator(atPath: directoryPath) else {
                return false
            }
            for case let rawSubPath as String in enumerator {
                let sub = normalizeRelativePath(rawSubPath)
                let fullPath = directoryPath + "/" + sub
                guard let entryInfo = lstatInfo(fullPath) else {
                    return false
                }
                if entryInfo.isDirectory {
                    continue
                }
                guard entryInfo.isRegular else {
                    return false
                }
                onDisk.insert(relative + "/" + sub)
            }
            let indexed = Set(index.keys.filter { $0.hasPrefix(relative + "/") })
            guard !indexed.isEmpty, onDisk == indexed else {
                return false
            }
            return indexed.allSatisfy {
                authenticatedFileData(cachePath: root, relativePath: $0, index: index) != nil
            }
        }
    }


    static func integrityKey(createIfMissing: Bool) -> Data? {
        guard let keyPath = integrityKeyFilePath() else {
            return nil
        }
        if lstatInfo(keyPath) != nil {
            return readIntegrityKey(at: keyPath)
        }
        guard createIfMissing else {
            return nil
        }
        let root = parentPath(of: keyPath)
        guard ensureSecureLocation(cachePath: root, managedAncestorBase: root) else {
            return nil
        }
        var generator = SystemRandomNumberGenerator()
        let key = Data((0 ..< 32).map { _ in UInt8.random(in: .min ... .max, using: &generator) })
        // O_EXCL avoids clobbering a key created concurrently; the loser reads
        // the winner's key so every cache shares one MAC key.
        let descriptor = keyPath.withCString {
            open($0, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, keyFileMode)
        }
        if descriptor >= 0 {
            defer { close(descriptor) }
            let written = key.withUnsafeBytes { pointer in
                pointer.baseAddress.map { write(descriptor, $0, pointer.count) } ?? -1
            }
            guard written == key.count else {
                return nil
            }
            return key
        }
        if errno == EEXIST {
            return integrityKey(createIfMissing: false)
        }
        return nil
    }

    private static func isPrivateCacheRoot(_ descriptor: Int32) -> Bool {
        var root = stat()
        return fstat(descriptor, &root) == 0
            && (root.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR)
            && root.st_uid == geteuid() && root.st_mode & 0o077 == 0
    }

    private static func openPrivateCacheRoot(_ path: String) -> Int32? {
        guard !path.utf8.contains(0),
              let fd = openOwnedItem(at: normalize(path), flags: O_DIRECTORY, kind: mode_t(S_IFDIR))
        else { return nil }
        guard isPrivateCacheRoot(fd) else {
            close(fd)
            return nil
        }
        return fd
    }

    /// Open the exact owned object seen by lstat, never a final-component
    /// symlink. The descriptor remains the authority for all later operations.
    private static func openOwnedItem(at path: String, flags: Int32, kind: mode_t) -> Int32? {
        guard !path.utf8.contains(0) else { return nil }
        var expected = stat()
        guard lstat(path, &expected) == 0,
              (expected.st_mode & mode_t(S_IFMT)) == kind, expected.st_uid == geteuid()
        else { return nil }
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK | flags)
        guard descriptor >= 0 else { return nil }
        var actual = stat()
        guard fstat(descriptor, &actual) == 0,
              (actual.st_mode & mode_t(S_IFMT)) == kind, actual.st_uid == geteuid(),
              actual.st_dev == expected.st_dev, actual.st_ino == expected.st_ino
        else {
            close(descriptor)
            return nil
        }
        return descriptor
    }

    /// Isolated path parameter also allows regression tests to use a disposable
    /// owned key without touching the user's actual integrity key.
    static func readIntegrityKey(at path: String) -> Data? {
        guard let descriptor = openOwnedItem(at: path, flags: 0, kind: mode_t(S_IFREG)) else { return nil }
        defer { close(descriptor) }
        guard fchmod(descriptor, keyFileMode) == 0 else { return nil }
        var secured = stat()
        guard fstat(descriptor, &secured) == 0,
              (secured.st_mode & mode_t(S_IFMT)) == mode_t(S_IFREG),
              secured.st_uid == geteuid(), secured.st_mode & 0o077 == 0,
              let data = readDescriptor(descriptor, maximumBytes: maximumIntegrityKeyBytes), data.count >= 32
        else { return nil }
        return data
    }

    private static func readDescriptor(_ descriptor: Int32, maximumBytes: Int? = nil) -> Data? {
        if let maximumBytes {
            var info = stat()
            guard maximumBytes >= 0, fstat(descriptor, &info) == 0,
                  info.st_size >= 0, info.st_size <= off_t(maximumBytes)
            else { return nil }
        }
        var buffer = [UInt8](repeating: 0, count: 16 * 1024)
        var data = Data()
        while true {
            // A final one-byte read distinguishes exact-limit EOF from an
            // appended byte, including growth after the initial fstat.
            let remaining = maximumBytes.map { $0 - data.count }
            let request = remaining.map { max(1, min(buffer.count, $0)) } ?? buffer.count
            let (count, readError) = buffer.withUnsafeMutableBytes { bytes -> (Int, Int32) in
                let count = read(descriptor, bytes.baseAddress, request)
                return (count, errno)
            }
            if count == 0 { return data }
            if count < 0 {
                if readError == EINTR { continue }
                return nil
            }
            if let remaining, count > remaining { return nil }
            data.append(contentsOf: buffer.prefix(count))
        }
    }

    private static func integrityKeyFilePath() -> String? {
        IncrementalCompilationCache
            .userPrivateCacheBase(allowOverride: false)
            .map { normalize($0) + "/" + integrityKeyName }
    }


    private static func mac(for entries: [IntegrityIndex.Entry], key: Data) -> String {
        struct MACPayload: Codable {
            let version: Int
            let entries: [IntegrityIndex.Entry]
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let payload = (try? encoder.encode(
            MACPayload(version: supportedIndexVersion, entries: entries)
        )) ?? Data()
        return hmacSHA256Hex(key: key, message: payload)
    }

    private static func hmacSHA256Hex(key: Data, message: Data) -> String {
        let blockSize = 64
        var keyBytes = [UInt8](key)
        if keyBytes.count > blockSize {
            keyBytes = FileFingerprint.sha256Bytes(Data(keyBytes))
        }
        if keyBytes.count < blockSize {
            keyBytes.append(contentsOf: [UInt8](repeating: 0, count: blockSize - keyBytes.count))
        }
        var inner = [UInt8](repeating: 0x36, count: blockSize)
        var outer = [UInt8](repeating: 0x5C, count: blockSize)
        for i in 0 ..< blockSize {
            inner[i] ^= keyBytes[i]
            outer[i] ^= keyBytes[i]
        }
        inner.append(contentsOf: message)
        outer.append(contentsOf: FileFingerprint.sha256Bytes(Data(inner)))
        return FileFingerprint.sha256Bytes(Data(outer))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    private static func secureCompare(_ a: String, _ b: String) -> Bool {
        var difference = a.utf8.count ^ b.utf8.count
        for (x, y) in zip(a.utf8, b.utf8) {
            difference |= Int(x ^ y)
        }
        return difference == 0
    }


    static func normalize(_ path: String) -> String {
        var standardized = URL(fileURLWithPath: path).standardized.path
        while standardized.count > 1, standardized.hasSuffix("/") {
            standardized.removeLast()
        }
        return standardized
    }

    private static func normalizeRelativePath(_ path: String) -> String {
        var relative = path
        while relative.hasPrefix("./") {
            relative.removeFirst(2)
        }
        return relative
    }

    private static func parentPath(of path: String) -> String {
        URL(fileURLWithPath: normalize(path)).deletingLastPathComponent().path
    }

    private static func lstatInfo(
        _ path: String
    ) -> (isDirectory: Bool, isSymlink: Bool, isRegular: Bool, uid: uid_t, mode: mode_t)? {
        var info = stat()
        guard path.withCString({ lstat($0, &info) }) == 0 else {
            return nil
        }
        return (
            isDirectory: (info.st_mode & S_IFMT) == S_IFDIR,
            isSymlink: (info.st_mode & S_IFMT) == S_IFLNK,
            isRegular: (info.st_mode & S_IFMT) == S_IFREG,
            uid: info.st_uid,
            mode: info.st_mode
        )
    }
}
