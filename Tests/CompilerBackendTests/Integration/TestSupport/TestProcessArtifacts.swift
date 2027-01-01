import CompilerBackend
import CompilerCore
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

    // Build a new artifact for the caller's process-local fixture. The caller
    // owns any reuse policy; this only owns the newly created directory.
    func buildFreshStdlibArtifact(target: TargetTriple) throws -> String {
        let directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-test-fresh-stdlib-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        do {
            let path = try StdlibArtifactBuilder.build(
                outputBase: directory.appendingPathComponent("stdlib").path,
                target: target
            )
            removeAtExit(directory.path)
            return path
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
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
