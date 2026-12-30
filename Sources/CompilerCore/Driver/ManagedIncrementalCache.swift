import Foundation

#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#endif

struct ManagedIncrementalCache {
    static let defaultByteLimit: UInt64 = 4 * 1024 * 1024 * 1024

    let basePath: String
    let byteLimit: UInt64

    private struct Namespace {
        let name: String
        let lastUse: Date
        let allocatedBytes: UInt64
    }

    @discardableResult
    func withLock<Result>(repairPermissions: Bool = false, _ body: (Int32) -> Result) -> Result? {
        let rootPath = basePath + "/\(IncrementalCacheTrust.managedDirectoryName)"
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

    func prune(
        in rootFD: Int32,
        remove: (Int32, String) -> Bool = CacheSecurity.removeEntryIfPresent
    ) {
        var rootInfo = stat()
        guard fstat(rootFD, &rootInfo) == 0,
              let names = Self.directoryEntryNames(in: rootFD)
        else {
            return
        }
        let now = Date()
        let namespaces = names.compactMap { Self.inspectNamespace(in: rootFD, name: $0, device: rootInfo.st_dev) }
        guard !namespaces.isEmpty else { return }

        var rows: [UInt8] = []
        rows.reserveCapacity(80 * namespaces.count)
        for namespace in namespaces {
            rows.append(contentsOf: namespace.name.utf8)
            withUnsafeBytes(of: namespace.lastUse.timeIntervalSinceReferenceDate.bitPattern.littleEndian) {
                rows.append(contentsOf: $0)
            }
            withUnsafeBytes(of: namespace.allocatedBytes.littleEndian) {
                rows.append(contentsOf: $0)
            }
        }
        let plan = requireLeanResult(LeanParser.runScan(ManagedCachePruneInput(
            rows: rows, now: now.timeIntervalSinceReferenceDate.bitPattern, byteLimit: byteLimit
        )))
        let mandatory = plan.indices.prefix(Int(plan.mandatoryCount))
        let lru = plan.indices.dropFirst(mandatory.count)
        var reclaim = ReclaimTarget(low: plan.reclaimLow, high: plan.reclaimHigh)
        var removed: Set<UInt64> = []

        for index in mandatory {
            let namespace = namespaces[Int(index)]
            if remove(rootFD, namespace.name) {
                removed.insert(index)
                reclaim.recordRemoval(bytes: namespace.allocatedBytes)
            }
        }
        for index in lru {
            if reclaim.isMet { break }
            guard !removed.contains(index) else { continue }
            let namespace = namespaces[Int(index)]
            if remove(rootFD, namespace.name) {
                reclaim.recordRemoval(bytes: namespace.allocatedBytes)
            }
        }
    }

    private struct ReclaimTarget {
        var low: UInt64
        var high: UInt64

        var isMet: Bool { high == 0 && low == 0 }

        mutating func recordRemoval(bytes: UInt64) {
            if high == 0 {
                low -= min(low, bytes)
            } else {
                let (remaining, borrow) = low.subtractingReportingOverflow(bytes)
                low = remaining
                if borrow { high -= 1 }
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
