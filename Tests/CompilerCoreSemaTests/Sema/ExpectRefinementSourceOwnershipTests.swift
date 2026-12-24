@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExpectRefinementSourceOwnershipTests {
    @Test func noStdlibDoesNotInventExpectRefinement() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "experimental", "ExpectRefinement"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func declaredMarkerPreservesExpectOnlyValidation() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(ExperimentalMultiplatform::class)
        import kotlin.experimental.ExpectRefinement

        @ExpectRefinement
        class Ordinary
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["annotations/Multiplatform.kt", "experimental/ExpectRefinement.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "experimental", "ExpectRefinement"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let decl = try #require(sema.symbols.symbol(marker))
        #expect(decl.kind == .annotationClass)
        #expect(!decl.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let errors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-EXPECT-REFINEMENT" }
        #expect(errors.count == 1, "\(ctx.diagnostics.diagnostics)")
    }
}
