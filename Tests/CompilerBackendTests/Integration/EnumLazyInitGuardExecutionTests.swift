@testable import CompilerCore
@testable import CompilerBackend
@testable import CompilerTestSupport
import Foundation
import Testing

private func assertEnumProgramSucceeds(
    _ source: String,
    moduleName: String,
    optLevel: OptimizationLevel
) throws {
    let outputPath = FileManager.default.temporaryDirectory
        .appendingPathComponent(UUID().uuidString)
        .path
    defer { try? FileManager.default.removeItem(atPath: outputPath) }
    try withTemporaryFile(contents: source) { inputPath in
        let ctx = try runCodegenPipeline(
            inputPath: inputPath,
            moduleName: moduleName,
            outputPath: outputPath,
            optLevel: optLevel,
            allowDefaultStdlibLibrary: false,
            includeStdlib: false,
            prepareTestStdlibCache: false
        )
        try LinkPhase().run(ctx)
        let run = try CommandRunner.run(executable: outputPath, arguments: [], timeout: 10)
        #expect(run.exitCode == 0, "\(run.stderr)")
    }
}

@Suite
struct EnumLazyInitGuardExecutionTests {
    @Test(arguments: [0, 2])
    func entriesInitializeBeforeCompanion(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertEnumProgramSucceeds(
            """
            var trace = 0
            fun record(value: Int): Int {
                trace = trace * 10 + value
                return value
            }

            enum class Stored(val value: Int) {
                ENTRY(record(1));
                companion object { val companionValue = record(2) }
            }

            fun main() {
                if (Stored.values().size != 1 || trace != 12) {
                    while (true) {}
                }
            }
            """,
            moduleName: "EnumLazyInitGuardEntriesFirst",
            optLevel: optLevel
        )
    }

    @Test(arguments: [0, 2])
    func sourceForwardStorageFreeEnumStillInitializesCompanion(optimization: Int) throws {
        let optLevel = try #require(OptimizationLevel(rawValue: optimization))
        try assertEnumProgramSucceeds(
            """
            var trace = 0
            fun record(value: Int) { trace = trace * 10 + value }

            fun main() {
                if (Forward.entries.size != 2 || trace != 3) {
                    while (true) {}
                }
            }

            enum class Forward {
                FIRST, SECOND;
                companion object { init { record(3) } }
            }
            """,
            moduleName: "EnumLazyInitGuardForwardStorageFree",
            optLevel: optLevel
        )
    }

}
