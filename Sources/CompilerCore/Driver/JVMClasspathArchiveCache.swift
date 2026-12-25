import Foundation

final class JVMClasspathArchiveCache: @unchecked Sendable {
    static let shared = JVMClasspathArchiveCache()

    private struct Entry {
        let path: String
        let data: Data
        let classes: [JVMClassInfo]
    }

    private static let maximumBytes = 64 * 1024 * 1024
    private static let maximumClasses = 32_768
    private static let maximumEntries = 8

    private final class Flight {
        let path: String
        let data: Data
        // Accessed only under condition.
        var completed = false
        var classes: [JVMClassInfo]?

        init(path: String, data: Data) {
            self.path = path
            self.data = data
        }
    }

    private let condition = NSCondition()
    private var entries: [Entry] = []
    private var flights: [Flight] = []

    func load(path: String, data: Data, decode: () throws -> [JVMClassInfo]) rethrows -> [JVMClassInfo] {
        guard data.count <= Self.maximumBytes else { return try decode() }

        condition.lock()
        let flight: Flight
        while true {
            if let index = entries.firstIndex(where: { $0.path == path && $0.data == data }) {
                let entry = entries.remove(at: index)
                entries.append(entry)
                condition.unlock()
                return entry.classes
            }
            // Coalesce only the exact immutable archive bytes at this path.
            // Different archives never wait for this decoder.
            if let active = flights.first(where: { $0.path == path && $0.data == data }) {
                while !active.completed { condition.wait() }
                if let classes = active.classes {
                    condition.unlock()
                    return classes
                }
                // A failed decoder never supplies a cached error or partial result.
                // Retry the caller's own throwing decoder.
                continue
            }
            flight = Flight(path: path, data: data)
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
                entries.removeAll { $0.path == path }
                entries.append(Entry(path: path, data: data, classes: classes))
                var bytes = entries.reduce(0) { $0 + $1.data.count }
                var classCount = entries.reduce(0) { $0 + $1.classes.count }
                while bytes > Self.maximumBytes || classCount > Self.maximumClasses || entries.count > Self.maximumEntries {
                    let removed = entries.removeFirst()
                    bytes -= removed.data.count
                    classCount -= removed.classes.count
                }
            }
            condition.broadcast()
            condition.unlock()
        }
        // No cache-wide lock is held while ZIP entries are decoded.
        let classes = try decode()
        decoded = classes
        return classes
    }
}
