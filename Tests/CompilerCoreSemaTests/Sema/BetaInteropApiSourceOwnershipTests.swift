@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct BetaInteropApiSourceOwnershipTests {
    @Test func noStdlibDoesNotInventBetaMarker() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "BetaInteropApi"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func explicitSourceMarkerCarriesWarningOptIn() throws {
        let ctx = makeContextFromSource("""
        import kotlinx.cinterop.BetaInteropApi
        @BetaInteropApi
        fun api() {}
        fun caller() { api() }
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlinx/cinterop/BetaInteropApi.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "cinterop", "BetaInteropApi"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(marker))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let warnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-OPT-IN" && $0.severity == .warning
        }
        #expect(warnings.count == 1, "\(ctx.diagnostics.diagnostics)")
        #expect(!ctx.diagnostics.hasError)
    }
}
