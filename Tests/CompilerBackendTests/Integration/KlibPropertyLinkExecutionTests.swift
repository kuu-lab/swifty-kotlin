@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibPropertyLinkExecutionTests {
    @Test(arguments: [0, 2])
    func readsAndWritesImportedProperties(optimization: Int) throws {
        let fixtures = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/PropertyLink")
        let consumer = fixtures.appendingPathComponent("Consumer.kt").path
        let library = fixtures.appendingPathComponent("properties.klib").path
        try #require(FileManager.default.fileExists(atPath: library))

        let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: output) }
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "KlibPropertyLink",
            inputs: [consumer],
            outputPath: output.path,
            emit: .executable,
            searchPaths: [library],
            target: .hostDefault(),
            optLevel: optimization == 0 ? .O0 : .O2,
            allowDefaultStdlibLibrary: false
        ))
        try assertCompilationSucceeded(result, context: "KLIB property link at O\(optimization)")
        let importDiagnostics = result.diagnostics.filter {
            ["KSWIFTK-LIB-0027", "KSWIFTK-LIB-0028", "KSWIFTK-LIB-0029"].contains($0.code)
        }
        #expect(importDiagnostics.isEmpty, "\(importDiagnostics.map(\.message))")
        let run = try CommandRunner.run(executable: output.path, arguments: [])
        #expect(run.exitCode == 0, "\(run.stderr)")
        #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == """
        11
        22
        16
        15
        26
        20
        15
        9
        9
        14
        26

        """)
    }
}
