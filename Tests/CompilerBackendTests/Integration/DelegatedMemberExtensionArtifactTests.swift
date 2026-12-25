import Foundation
@testable import CompilerCore
import Testing

@Suite(.serialized)
struct DelegatedMemberExtensionArtifactTests {
    private let expectedOutput = "OK\nOK\nbase\ndirect:OK\nString:OK\nInt:42\nInherited:OK\nplain\n"

    @Test
    func delegatedMemberExtensionsPreserveBothReceiversFromFreshArtifact() throws {
        try compileAndRun(fromSource: false, optimization: 0)
    }

    @Test
    func delegatedMemberExtensionsPreserveBothReceiversFromSourceO0() throws {
        try compileAndRun(fromSource: true, optimization: 0)
    }

    private func compileAndRun(fromSource: Bool, optimization: Int) throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let input = directory.appendingPathComponent("delegated-member-extension.kt").path
        try diffCaseSource("kuu_2373_delegated_member_extension.kt")
            .write(toFile: input, atomically: true, encoding: .utf8)
        let output = directory.appendingPathComponent("delegated-member-extension").path
        let stdlib = fromSource ? nil : try testStdlibArtifactPath()
        try assertCompilationSucceeded(makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "DelegatedMemberExtension",
            inputs: [input],
            outputPath: output,
            emit: .executable,
            target: defaultTargetTriple(),
            optLevel: try #require(OptimizationLevel(rawValue: optimization)),
            stdlibLibraryPath: stdlib,
            allowDefaultStdlibLibrary: !fromSource
        )))
        let result = try CommandRunner.run(executable: output, arguments: [])
        #expect(result.exitCode == 0, "\(result.stderr)")
        #expect(result.stdout == expectedOutput)
    }
}
