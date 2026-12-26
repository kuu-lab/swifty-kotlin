import Foundation

/// Serial planning submits immutable payloads; only the filesystem writes
/// overlap. The caller publishes the library manifest after finish succeeds.
struct InlineKIRPayloadWriter {
    private struct Payload: Sendable {
        let name: String
        let content: String

        func write(in directory: URL) throws {
            try content.write(to: directory.appendingPathComponent(name), atomically: false, encoding: .utf8)
        }
    }

    private final class BatchFailure: @unchecked Sendable {
        private let lock = NSLock()
        private var failure: (index: Int, error: any Error)?

        func record(_ error: any Error, index: Int) {
            lock.lock()
            defer { lock.unlock() }
            if let previous = failure, previous.index <= index { return }
            failure = (index, error)
        }

        func rethrowFirst() throws {
            lock.lock()
            let first = failure?.error
            lock.unlock()
            if let first { throw first }
        }
    }

    private let directory: URL
    private let maxWorkers: Int
    private let maxBytes: Int
    private var batch: [Payload] = []
    private var pendingNames: Set<String> = []
    private var pendingBytes = 0

    init(directory: URL, maxWorkers: Int = 2, maxBytes: Int = 1_048_576) {
        precondition(maxWorkers > 0 && maxBytes > 0)
        self.directory = directory
        self.maxWorkers = maxWorkers
        self.maxBytes = maxBytes
    }

    mutating func append(name: String, content: String) throws {
        let payload = Payload(name: name, content: content)
        let size = content.utf8.count
        // MetadataEncoder emits only ASCII filenames. Treat case-folded names
        // as potentially identical on case-insensitive filesystems as well.
        let collisionKey = name.lowercased()
        if pendingNames.contains(collisionKey) || batch.count >= maxWorkers || size > maxBytes - pendingBytes {
            try finish()
        }
        // An individually large payload cannot be split. Do not retain it in a
        // queued batch; write directly, after all prior writes finish.
        if size > maxBytes {
            try payload.write(in: directory)
            return
        }
        batch.append(payload)
        pendingNames.insert(collisionKey)
        pendingBytes += size
    }

    mutating func finish() throws {
        guard !batch.isEmpty else { return }
        if batch.count == 1 {
            try batch[0].write(in: directory)
        } else {
            let payloads = batch
            let target = directory
            let failures = BatchFailure()
            DispatchQueue.concurrentPerform(iterations: payloads.count) { index in
                do {
                    try payloads[index].write(in: target)
                } catch {
                    failures.record(error, index: index)
                }
            }
            // The earliest planned failure wins, irrespective of completion
            // order. Later partial files are not published without a manifest.
            try failures.rethrowFirst()
        }
        batch.removeAll(keepingCapacity: true)
        pendingNames.removeAll(keepingCapacity: true)
        pendingBytes = 0
    }
}
