@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibCallArgumentExecutionTests {
    @Test(arguments: ["current", "kotlin-2.3.21"], [0, 2])
    func executesSerializedCalls(library: String, optimization: Int) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/CallArguments")
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let klib = fixtures.appendingPathComponent(library + ".klib").path
        try #require(fm.fileExists(atPath: klib))
        let output = directory.appendingPathComponent("consumer").path
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "KlibCallArguments",
            inputs: [fixtures.appendingPathComponent("Consumer.kt").path],
            outputPath: output,
            emit: .executable,
            searchPaths: [klib],
            target: defaultTargetTriple(),
            optLevel: optimization == 0 ? .O0 : .O2,
            frontendFlags: ["no-incremental"],
            stdlibLibraryPath: try testStdlibArtifactPath()
        ))
        try assertCompilationSucceeded(result, context: "KLIB call arguments (\(library), O\(optimization))")
        let importDiagnostics = result.diagnostics.filter {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        }
        try #require(importDiagnostics.isEmpty, "\(importDiagnostics.map(\.message))")
        let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
        #expect(run.exitCode == 0, "\(run.stderr)")
        #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "37\n48\n0\n3\n9636408\n50665\n")
    }
}
