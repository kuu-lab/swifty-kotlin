@testable import CompilerCore
import Foundation
import Testing

@Suite
struct KlibDefaultInheritanceExecutionTests {
    @Test(arguments: [0, 2])
    func callsDiamondOverrideFromSeparateKlib(optimization: Int) throws {
        let fixture = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/OverrideDiamond")
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: directory) }

        let output = directory.appendingPathComponent("main").path
        let result = makeTestDriver().runForTesting(options: CompilerOptions(
            moduleName: "KlibDiamondConsumer",
            inputs: [fixture.appendingPathComponent("Consumer.kt").path],
            outputPath: output, emit: .executable,
            searchPaths: [fixture.appendingPathComponent("diamond.klib").path],
            target: defaultTargetTriple(), optLevel: optimization == 0 ? .O0 : .O2
        ))
        try assertCompilationSucceeded(result, context: "KLIB diamond override at O\(optimization)")
        let run = try CommandRunner.run(executable: output, arguments: [])
        #expect(run.exitCode == 0, "\(run.stderr)")
        #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "73\n75\n23\n46\n")
    }
}
