@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

extension KlibBodyExecutionTests {
    @Test(arguments: [OptimizationLevel.O0, .O2])
    func initializesImportedKlibDependenciesOnceBeforeDependents(optimization: OptimizationLevel) throws {
        let fixture = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("CompilerCoreTests/Klib/Fixtures/Kotlin2_4_21/DependencyOrder")

        try withTemporaryFile(contents: """
        import kliborder.top.topValue
        fun main() {
            println(topValue)
        }
        """) { source in
            let output = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
            defer { try? FileManager.default.removeItem(atPath: output) }
            let result = makeTestDriver().runForTesting(options: CompilerOptions(
                moduleName: "KlibDependencyOrder",
                inputs: [source],
                outputPath: output,
                emit: .executable,
                searchPaths: ["top", "base", "middle"].map { fixture.appendingPathComponent("\($0).klib").path },
                target: CompilerTestSupport.defaultTargetTriple(),
                optLevel: optimization,
                allowDefaultStdlibLibrary: false
            ))
            try assertCompilationSucceeded(result, context: "KLIB dependency initialization")
            #expect(result.diagnostics.allSatisfy { $0.code != "KSWIFTK-LIB-0030" })

            let run = try CommandRunner.run(executable: output, arguments: [], timeout: 30)
            #expect(run.exitCode == 0, "\(run.stderr)")
            #expect(run.stdout.replacingOccurrences(of: "\r\n", with: "\n") == "base\nmiddle\ntop\n81\n")
        }
    }
}
