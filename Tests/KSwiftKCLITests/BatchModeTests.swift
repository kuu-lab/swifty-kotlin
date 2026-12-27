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

        // Also cover an existing world-readable output; successful capture
        // must replace old content and reduce its permissions.
        for path in paths("failure") {
            try Data("old\n".utf8).write(to: URL(fileURLWithPath: path))
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: path)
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
        for job in ["help", "failure", "success"] {
            for path in paths(job) {
                let attributes = try FileManager.default.attributesOfItem(atPath: path)
                let mode = try #require(attributes[.posixPermissions] as? NSNumber)
                #expect(mode.intValue == 0o600)
            }
        }
    }

    @Test(arguments: 0 ... 2)
    func batchRejectsSymlinkOutputWithoutRunningJob(channel: Int) throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("kswiftk-batch-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: root) }

        let target = root.appendingPathComponent("untouched.txt")
        let witness = Data("original\n".utf8)
        try witness.write(to: target)
        let paths = ["stdout", "stderr", "exit"].map { root.appendingPathComponent($0) }
        for path in paths { try witness.write(to: path) }
        try fm.removeItem(at: paths[channel])
        try fm.createSymbolicLink(at: paths[channel], withDestinationURL: target)

        let source = root.appendingPathComponent("program.kt")
        try "fun main() {}\n".write(to: source, atomically: true, encoding: .utf8)
        let output = root.appendingPathComponent("program").path
        let manifest = root.appendingPathComponent("manifest.tsv")
        let args = ["--emit", "kir", "--no-stdlib", "--no-incremental", "-o", output, source.path]
        try (paths.map(\.path) + args).joined(separator: "\t")
            .write(to: manifest, atomically: true, encoding: .utf8)
        #if os(macOS)
        let products = Bundle(for: BatchModeTestBundle.self).bundleURL.deletingLastPathComponent()
        #else
        let products = try #require(Bundle.main.executableURL).deletingLastPathComponent()
        #endif
        let compiler = products.appendingPathComponent("kswiftc").path
        do {
            _ = try CommandRunner.run(executable: compiler, arguments: ["--batch", manifest.path], timeout: 30)
            Issue.record("Batch unexpectedly accepted a symlink output")
        } catch CommandRunnerError.nonZeroExit(let result) {
            #expect(result.exitCode == 1)
        }
        #expect(try Data(contentsOf: target) == witness)
        for path in paths { #expect(try Data(contentsOf: path) == witness) }
        #expect(!fm.fileExists(atPath: output + ".kir"))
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
