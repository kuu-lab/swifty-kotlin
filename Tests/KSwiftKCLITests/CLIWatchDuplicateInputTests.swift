import Foundation
@testable import KSwiftKCLI
import Testing

@Suite("CLI.WatchDuplicateInput")
struct CLIWatchDuplicateInputTests {
    @Test
    func repeatedWatchedPathYieldsOneSignature() throws {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).kt")
        try Data("fun main() {}\n".utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let single = CLIWatchMode.fileSignatures(paths: [file.path])
        let repeated = CLIWatchMode.fileSignatures(paths: [file.path, file.path])

        #expect(single.count == 1)
        #expect(repeated == single)
    }
}
