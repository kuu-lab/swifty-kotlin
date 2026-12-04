import CompilerCore
import Foundation
@testable import KSwiftKCLI
import Testing

@Suite
struct BatchModeTests {
    @Test
    func manifestMatchesSwiftCharacterSplitting() {
        let fragments = ["", "\n", "\t", "\r\n", "\r", "\u{0085}", "\u{2028}", "\u{2029}",
                         "e\u{0301}", "👩‍💻", "\u{0600}\t", "\t\u{0301}", "\0"]
        let records = [
            "\n\t\t\t\n\nout\terr\tcode\t\n",
            "out\terr\tcode\t\t--help\t",
            "incomplete\nonly\ttwo\nonly\tthree\tfields\n",
            "out\terr\tcode\targ\r\nnext\terr2\tcode2\targ2\n"
        ]

        for record in records {
            expectLegacyManifest(record)
        }
        for first in fragments {
            for second in fragments {
                for third in fragments {
                    expectLegacyManifest("\(first)\tout\t\(second)\targ\(third)\n\t\t\t")
                }
            }
        }
    }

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

    private func expectLegacyManifest(_ text: String, sourceLocation: Testing.SourceLocation = #_sourceLocation) {
        let expected = text.split(separator: "\n", omittingEmptySubsequences: true).compactMap { line in
            let fields = line.split(separator: "\t", omittingEmptySubsequences: false)
            return fields.count >= 4 ? fields.map { Array($0.utf8) } : nil
        }
        let actual = LeanBatchManifestJob.parse(text).map {
            ([$0.stdout, $0.stderr, $0.exitCode] + $0.arguments).map { Array($0.utf8) }
        }
        #expect(actual == expected, "Manifest: \(text.debugDescription)", sourceLocation: sourceLocation)
    }
}

#if os(macOS)
private final class BatchModeTestBundle: NSObject {}
#endif
