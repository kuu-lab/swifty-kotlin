import CompilerCore
import Foundation
import Testing

@Suite
struct RunModeTests {
    @Test
    func minimalSourceStdlibRunProducesExpectedOutput() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-run-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("program.kt")
        try "fun main() { println(6 * 7) }\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("program").path

        #if os(macOS)
        let products = Bundle(for: RunModeTestBundle.self).bundleURL.deletingLastPathComponent()
        #else
        let products = try #require(Bundle.main.executableURL).deletingLastPathComponent()
        #endif
        let compiler = products.appendingPathComponent("kswiftc").path
        try #require(FileManager.default.isExecutableFile(atPath: compiler), "Expected SwiftPM's compiler at \(compiler)")
        let result = try CommandRunner.run(
            executable: compiler,
            arguments: [
                "--stdlib-from-source", "--profile", "minimal", "--run",
                "--no-incremental", "-o", output, source.path,
            ],
            environmentOverrides: ["KSWIFTK_DAEMON_SOCKET": root.appendingPathComponent("direct.sock").path],
            timeout: 900
        )
        #expect(result.exitCode == 0)
        #expect(result.stdout == "42\n")
    }
}

#if os(macOS)
private final class RunModeTestBundle: NSObject {}
#endif
