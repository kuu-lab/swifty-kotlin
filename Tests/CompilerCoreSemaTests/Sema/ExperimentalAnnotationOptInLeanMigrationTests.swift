#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ExperimentalAnnotationOptInLeanMigrationTests {
    @Test
    func multipleMarkersKeepRequiredOrderAndFilterCurrentOptIn() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun unconsented() {}

        @OptIn(WarningMarker::class)
        @JsExport
        fun currentWarningOptIn() {}

        @OptIn(ErrorMarker::class)
        @JsExport
        fun currentErrorOptIn() {}
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error, .error, .warning], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false, false, true])
        #expect(diagnostics.map(\.message).map { $0.contains("ErrorMarker") } == [false, true, true, false])
    }

    @Test
    func fileAndGlobalOptInsSuppressOnlyTheirMarkers() {
        let fileOptIn = makeContext("""
        @file:OptIn(kotlin.js.WarningMarker::class)
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun fileOpted() {}
        """)
        let fileDiagnostics = optInDiagnostics(in: fileOptIn)
        #expect(fileDiagnostics.count == 1, "\(fileDiagnostics)")
        #expect(fileDiagnostics.first?.severity == .error)
        #expect(fileDiagnostics.first?.message.contains("ErrorMarker") == true)

        let globalOptIn = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @JsExport
        fun globallyOpted() {}
        """, frontendFlags: ["opt-in=kotlin.js.WarningMarker"])
        let globalDiagnostics = optInDiagnostics(in: globalOptIn)
        #expect(globalDiagnostics.count == 1, "\(globalDiagnostics)")
        #expect(globalDiagnostics.first?.severity == .error)
        #expect(globalDiagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func enclosingScopeOptInAppliesToNestedJsExport() {
        let ctx = makeContext("""
        package kotlin.js

        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        @WarningMarker
        @ErrorMarker
        annotation class JsExport

        @OptIn(WarningMarker::class)
        class Enclosing {
            @JsExport
            fun nested() {}
        }
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.count == 1, "\(diagnostics)")
        #expect(diagnostics.first?.severity == .error)
        #expect(diagnostics.first?.message.contains("ErrorMarker") == true)
    }

    @Test
    func moreThan4096RequiredMarkerEntriesKeepFirstOccurrenceOrder() {
        let markerEntries = Array(repeating: "@WarningMarker @ErrorMarker", count: 2_049).joined(separator: "\n")
        let ctx = makeContext("""
        package kotlin

        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.WARNING)
        annotation class WarningMarker
        @Repeatable
        @RequiresOptIn(level = RequiresOptIn.Level.ERROR)
        annotation class ErrorMarker

        object js {
            \(markerEntries)
            annotation class JsExport
        }

        @js.JsExport
        fun unconsented() {}
        """)

        let diagnostics = optInDiagnostics(in: ctx)
        #expect(diagnostics.map(\.severity) == [.warning, .error], "\(diagnostics)")
        #expect(diagnostics.map(\.message).map { $0.contains("WarningMarker") } == [true, false])
        #expect(diagnostics.allSatisfy { $0.message.hasSuffix("::class).'") }, "\(diagnostics)")
    }

    private func makeContext(
        _ source: String,
        frontendFlags: [String] = []
    ) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(
            inputs: [path],
            frontendFlags: frontendFlags,
            includeStdlib: false
        )
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
        }
        return ctx
    }

    private func optInDiagnostics(in ctx: CompilationContext) -> [Diagnostic] {
        ctx.diagnosticsWithCode("KSWIFTK-SEMA-OPT-IN")
    }
}
#endif
