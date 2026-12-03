import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct ManagedIncrementalCache {
    static let defaultByteLimit: UInt64 = 4 * 1024 * 1024 * 1024
    private static let namespaceMaxAge: TimeInterval = 30 * 24 * 3600

    let basePath: String
    let byteLimit: UInt64

    private struct Namespace {
        let name: String
        let lastUse: Date
        let allocatedBytes: UInt64
    }

    @discardableResult
    func withLock<Result>(repairPermissions: Bool = false, _ body: (Int32) -> Result) -> Result? {
        let rootPath = basePath + "/incremental"
        let location = IncrementalCacheTrust.validateLocation(cachePath: rootPath, managedAncestorBase: basePath)
        switch location {
        case .trusted:
            break
        case .untrusted where !repairPermissions:
            return nil
        case .missing, .untrusted:
            guard IncrementalCacheTrust.ensureSecureLocation(cachePath: rootPath, managedAncestorBase: basePath) else {
                return nil
            }
        }
        guard let rootFD = CacheSecurity.openSafeDirectory(at: rootPath, allowCreate: false)
        else {
            return nil
        }
        defer { close(rootFD) }
        while flock(rootFD, LOCK_EX) != 0 {
            guard errno == EINTR else { return nil }
        }
        return body(rootFD)
    }

    func prune(in rootFD: Int32) {
        var rootInfo = stat()
        guard fstat(rootFD, &rootInfo) == 0,
              let names = Self.directoryEntryNames(in: rootFD)
        else {
            return
        }
        let cutoff = Date().addingTimeInterval(-Self.namespaceMaxAge)
        var retained: [Namespace] = []
        var totalBytes: UInt64 = 0

        for name in names {
            guard let namespace = Self.inspectNamespace(in: rootFD, name: name, device: rootInfo.st_dev) else { continue }
            if (namespace.lastUse < cutoff || namespace.allocatedBytes > byteLimit),
               CacheSecurity.removeEntryIfPresent(in: rootFD, name: name)
            {
                continue
            }
            retained.append(namespace)
            totalBytes += namespace.allocatedBytes
        }

        guard totalBytes > byteLimit else { return }
        retained.sort {
            ($0.lastUse, $0.name) < ($1.lastUse, $1.name)
        }
        for namespace in retained {
            if totalBytes <= byteLimit { break }
            if CacheSecurity.removeEntryIfPresent(in: rootFD, name: namespace.name) {
                totalBytes -= namespace.allocatedBytes
            }
        }
    }

    private static func inspectNamespace(in rootFD: Int32, name: String, device: dev_t) -> Namespace? {
        let nameBytes = name.utf8
        guard nameBytes.count == 64,
              nameBytes.allSatisfy({ (48 ... 57).contains($0) || (97 ... 102).contains($0) }),
              let fd = CacheSecurity.openSubdirectory(in: rootFD, name: name, allowCreate: false)
        else {
            return nil
        }
        defer { close(fd) }
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_dev == device, info.st_mode & 0o077 == 0,
              let size = allocatedBytes(in: fd, info: info)
        else {
            return nil
        }

        let lastUse = ["manifest.json", "stats.json"].compactMap { file -> Date? in
            var info = stat()
            guard fstatat(fd, file, &info, AT_SYMLINK_NOFOLLOW) == 0,
                  info.st_mode & mode_t(S_IFMT) == mode_t(S_IFREG)
            else {
                return nil
            }
            return modificationDate(info)
        }.max() ?? modificationDate(info)
        return Namespace(name: name, lastUse: lastUse, allocatedBytes: size)
    }

    private static func modificationDate(_ info: stat) -> Date {
        #if canImport(Darwin)
        let time = info.st_mtimespec
        #else
        let time = info.st_mtim
        #endif
        return Date(timeIntervalSince1970: Double(time.tv_sec) + Double(time.tv_nsec) / 1_000_000_000)
    }

    private static func allocatedBytes(in fd: Int32, info: stat) -> UInt64? {
        guard let names = directoryEntryNames(in: fd) else { return nil }
        var bytes = UInt64(info.st_blocks) * 512
        for name in names {
            var entry = stat()
            guard fstatat(fd, name, &entry, AT_SYMLINK_NOFOLLOW) == 0,
                  entry.st_dev == info.st_dev
            else {
                return nil
            }
            if entry.st_mode & mode_t(S_IFMT) == mode_t(S_IFDIR) {
                let childFD = openat(fd, name, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
                guard childFD >= 0 else { return nil }
                defer { close(childFD) }
                var child = stat()
                guard fstat(childFD, &child) == 0,
                      child.st_dev == entry.st_dev, child.st_ino == entry.st_ino,
                      let childBytes = allocatedBytes(in: childFD, info: child)
                else {
                    return nil
                }
                bytes += childBytes
            } else {
                bytes += UInt64(entry.st_blocks) * 512
            }
        }
        return bytes
    }

    private static func directoryEntryNames(in fd: Int32) -> [String]? {
        let scanFD = openat(fd, ".", O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard scanFD >= 0 else { return nil }
        guard let directory = fdopendir(scanFD) else {
            close(scanFD)
            return nil
        }
        defer { closedir(directory) }

        var names: [String] = []
        while true {
            errno = 0
            guard let entry = readdir(directory) else { return errno == 0 ? names : nil }
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: 1) { String(cString: $0) }
            }
            if name != ".", name != ".." {
                names.append(name)
            }
        }
    }
}
