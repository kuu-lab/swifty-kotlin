import CompilerCore
import Foundation
@testable import KSwiftKCLI
import Testing

@Suite
struct BatchModeTests {

    @Test
    func batchCapturesEachJobAndContinuesAfterFailure() throws {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kswiftk-batch-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let source = root.appendingPathComponent("program.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("program").path
        let missing = root.appendingPathComponent("missing.kt").path
        let manifest = root.appendingPathComponent("manifest.tsv")
        let channels = ["stdout", "stderr", "exit"]
        func paths(_ job: String) -> [String] {
            channels.map { root.appendingPathComponent("\(job).\($0)").path }
        }

        let compile = ["--emit", "kir", "--no-stdlib", "--no-incremental", "-o", output]
        let rows = [
            paths("help") + ["--help"],
            paths("incomplete"),
            paths("failure") + compile + [missing],
            paths("success") + compile + [source.path]
        ]
        try rows.map { $0.joined(separator: "\t") }.joined(separator: "\n\n")
            .write(to: manifest, atomically: true, encoding: .utf8)

        #if os(macOS)
        let products = Bundle(for: BatchModeTestBundle.self).bundleURL.deletingLastPathComponent()
        #else
        let products = try #require(Bundle.main.executableURL).deletingLastPathComponent()
        #endif
        let compiler = products.appendingPathComponent("kswiftc").path
        try #require(FileManager.default.isExecutableFile(atPath: compiler), "Expected SwiftPM's compiler at \(compiler)")
        let result = try CommandRunner.run(executable: compiler, arguments: ["--batch", manifest.path], timeout: 30)
        #expect(result.exitCode == 0)
        #expect(result.stdout.isEmpty)
        #expect(result.stderr.isEmpty)

        let help = try paths("help").map { try String(contentsOfFile: $0, encoding: .utf8) }
        #expect(help == [CLIParser.usageText + "\n", "", "0\n"])
        let failure = try paths("failure").map { try String(contentsOfFile: $0, encoding: .utf8) }
        #expect(failure[0].isEmpty)
        #expect(failure[1].contains("missing.kt"))
        #expect(failure[2] == "1\n")
        let success = try paths("success").map { try String(contentsOfFile: $0, encoding: .utf8) }
        #expect(success == ["", "", "0\n"])
        #expect(FileManager.default.fileExists(atPath: output + ".kir"))
        #expect(paths("incomplete").allSatisfy { !FileManager.default.fileExists(atPath: $0) })
    }

}

#if os(macOS)
private final class BatchModeTestBundle: NSObject {}
#endif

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
