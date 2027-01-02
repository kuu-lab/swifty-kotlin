import Foundation

/// Provider-owned per-driver cache selection. First enable wins, as in the
/// original driver lifecycle. Phase construction takes a stable reference;
/// cache admission, single-flight decoding and invalidation remain unchanged.
package final class JVMClasspathArchiveCacheSession: @unchecked Sendable {
    private let lock = NSLock()
    private var selected: JVMClasspathArchiveCache?

    package init() {}

    package func enable(_ mode: JVMPhaseProvider.ClasspathCacheMode) {
        lock.lock()
        defer { lock.unlock() }
        guard selected == nil else { return }
        switch mode {
        case .perDriver: selected = JVMClasspathArchiveCache()
        case .sharedTesting: selected = .shared
        }
    }

    package func cacheForRun(allowed: Bool) -> JVMClasspathArchiveCache? {
        guard allowed else { return nil }
        lock.lock()
        defer { lock.unlock() }
        return selected
    }
}

package final class JVMClasspathArchiveCache: @unchecked Sendable {
    static let shared = JVMClasspathArchiveCache()

    private enum Key: Equatable {
        case archive(path: String, data: Data)
        case platform([JVMJDKClasspath.ClassFile])

        static func == (lhs: Key, rhs: Key) -> Bool {
            switch (lhs, rhs) {
            case let (.archive(leftPath, leftData), .archive(rightPath, rightData)):
                return leftPath.utf8.elementsEqual(rightPath.utf8) && leftData == rightData
            case let (.platform(left), .platform(right)):
                return left.count == right.count && zip(left, right).allSatisfy {
                    $0.path.utf8.elementsEqual($1.path.utf8) && $0.contents == $1.contents
                }
            default: return false
            }
        }

        func sharesSlot(with other: Key) -> Bool {
            if case let .archive(path, _) = self, case let .archive(otherPath, _) = other {
                return path.utf8.elementsEqual(otherPath.utf8)
            }
            return self == other
        }
    }

    private struct Entry {
        let key: Key
        let byteCount: Int
        let classes: [JVMClassInfo]
    }

    private static let maximumBytes = 64 * 1024 * 1024
    private static let maximumClasses = 32_768
    private static let maximumEntries = 8

    private final class Flight {
        let key: Key
        // Accessed only under condition.
        var completed = false
        var classes: [JVMClassInfo]?

        init(key: Key) { self.key = key }
    }

    private let condition = NSCondition()
    private var entries: [Entry] = []
    private var flights: [Flight] = []

    func load(path: String, data: Data, decode: () throws -> [JVMClassInfo]) rethrows -> [JVMClassInfo] {
        guard data.count <= Self.maximumBytes else { return try decode() }
        return try load(key: .archive(path: path, data: data), byteCount: data.count, decode: decode)
    }

    func loadPlatform(_ files: [JVMJDKClasspath.ClassFile], decode: () throws -> [JVMClassInfo]) rethrows -> [JVMClassInfo] {
        guard !files.isEmpty, files.count <= Self.maximumClasses else { return try decode() }
        var bytes = 0
        for file in files {
            guard file.contents.count <= Self.maximumBytes - bytes else { return try decode() }
            bytes += file.contents.count
            let pathBytes = file.path.utf8.count
            guard pathBytes <= Self.maximumBytes - bytes else { return try decode() }
            bytes += pathBytes
        }
        return try load(key: .platform(files), byteCount: bytes, decode: decode)
    }

    private func load(key: Key, byteCount: Int, decode: () throws -> [JVMClassInfo]) rethrows -> [JVMClassInfo] {
        condition.lock()
        let flight: Flight
        while true {
            if let index = entries.firstIndex(where: { $0.key == key }) {
                let entry = entries.remove(at: index)
                entries.append(entry)
                condition.unlock()
                return entry.classes
            }
            // Coalesce only exact immutable inputs. Archive paths and ordered
            // platform classfile paths/bytes remain distinct cache keys.
            if let active = flights.first(where: { $0.key == key }) {
                while !active.completed { condition.wait() }
                if let classes = active.classes {
                    condition.unlock()
                    return classes
                }
                // A failed decoder never supplies a cached error or partial result.
                // Retry the caller's own throwing decoder.
                continue
            }
            flight = Flight(key: key)
            flights.append(flight)
            condition.unlock()
            break
        }

        var decoded: [JVMClassInfo]?
        defer {
            condition.lock()
            flight.classes = decoded
            flight.completed = true
            flights.removeAll { $0 === flight }
            if let classes = decoded, classes.count <= Self.maximumClasses {
                entries.removeAll { $0.key.sharesSlot(with: key) }
                entries.append(Entry(key: key, byteCount: byteCount, classes: classes))
                var bytes = entries.reduce(0) { $0 + $1.byteCount }
                var classCount = entries.reduce(0) { $0 + $1.classes.count }
                while bytes > Self.maximumBytes || classCount > Self.maximumClasses || entries.count > Self.maximumEntries {
                    let removed = entries.removeFirst()
                    bytes -= removed.byteCount
                    classCount -= removed.classes.count
                }
            }
            condition.broadcast()
            condition.unlock()
        }
        // No cache-wide lock is held while classfiles are decoded.
        let classes = try decode()
        decoded = classes
        return classes
    }
}
