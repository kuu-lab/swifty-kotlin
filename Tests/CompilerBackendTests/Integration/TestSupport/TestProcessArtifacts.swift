import Foundation

final class TestProcessArtifacts: @unchecked Sendable {
    static let shared: TestProcessArtifacts = {
        atexit { TestProcessArtifacts.shared.removeAll() }
        return TestProcessArtifacts()
    }()

    private let lock = NSLock()
    private var paths: [String] = []

    func removeAtExit(_ path: String) {
        lock.withLock { paths.append(path) }
    }

    func removeAll() {
        let registered = lock.withLock {
            defer { paths.removeAll() }
            return paths
        }
        for path in registered {
            try? FileManager.default.removeItem(atPath: path)
        }
    }
}
