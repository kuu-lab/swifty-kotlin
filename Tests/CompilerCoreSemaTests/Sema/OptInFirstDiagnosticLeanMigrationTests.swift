#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct OptInFirstDiagnosticLeanMigrationTests {
    @Test
    func duplicateMarkerPathsReportOnlyFirstDiagnostic() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ExperimentalApi

        @ExperimentalApi
        class Api {
            @ExperimentalApi
            fun unstable(): Int = 1
        }

        fun caller() {
            val api = Api()
            api.unstable()
        }
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let memberOffset = source.utf8.distance(
            from: source.startIndex,
            to: try #require(source.range(of: "api.unstable()")).lowerBound
        )
        let memberDiagnostics = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && ($0.primaryRange?.start.offset ?? -1) >= memberOffset
        }
        #expect(memberDiagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(memberDiagnostics.first?.severity == .error)
    }

    @Test
    func warningAndErrorRequirementsKeepInputOrderAndConsentFiltersMarker() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING, message = "warning path")
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR, message = "error path")
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        fun restricted(): Int = 1

        fun unconsented() { restricted() }

        @OptIn(WarningMarker::class)
        fun warningConsented() { restricted() }
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(diagnostics.count == 3, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error], "\(diagnostics)")
        #expect(diagnostics[0].message.contains("WarningMarker"))
        #expect(diagnostics[0].message.contains("warning path"))
        #expect(diagnostics[1].message.contains("ErrorMarker"))
        #expect(diagnostics[1].message.contains("error path"))
        #expect(!diagnostics[2].message.contains("WarningMarker"))
    }

    @Test
    func getterLimitedOptInSuppressesOnlyCoveredDiagnostic() throws {
        let source = """
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ExperimentalApi

        @ExperimentalApi
        fun unstable(): Int = 1

        val accepted: Int
            @OptIn(ExperimentalApi::class)
            get() = unstable()
        val rejected: Int
            get() = unstable()
        """
        let ctx = makeNoStdlibContext(source)
        try runSema(ctx)
        let diagnostics = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-OPT-IN" }
        #expect(diagnostics.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(diagnostics.first?.severity == .error)
    }

    private func makeNoStdlibContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}
#endif
