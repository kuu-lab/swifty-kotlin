#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct DeprecationSeverityLeanMigrationTests {
    @Test
    func thresholdsExplicitLevelsAndConflictsSelectExpectedSeverity() throws {
        let source = """
        @Deprecated("warning")
        @DeprecatedSinceKotlin(warningSince = "2.4")
        fun warningAtThreshold(): Int = 1

        @Deprecated("future")
        @DeprecatedSinceKotlin(warningSince = "2.5")
        fun warningBeforeThreshold(): Int = 2

        @Deprecated("conflict")
        @DeprecatedSinceKotlin(warningSince = "2.4", errorSince = "2.4", hiddenSince = "2.4")
        fun conflictingThresholds(): Int = 3

        @Deprecated("explicit", level = DeprecationLevel.ERROR)
        @DeprecatedSinceKotlin(warningSince = "9.9")
        fun explicitError(): Int = 4

        fun caller(): Int = warningAtThreshold() + warningBeforeThreshold() + conflictingThresholds() + explicitError()
        """
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-DEPRECATED" }
        #expect(diagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error], "\(diagnostics)")
        #expect(diagnostics[0].message.contains("warning"))
        #expect(diagnostics[1].message.contains("conflict"))
        #expect(diagnostics[2].message.contains("explicit"))
        #expect(!diagnostics.contains { $0.message.contains("future") })
    }
}
#endif
