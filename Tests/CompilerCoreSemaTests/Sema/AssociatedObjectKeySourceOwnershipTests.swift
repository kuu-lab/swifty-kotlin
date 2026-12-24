@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct AssociatedObjectKeySourceOwnershipTests {
    @Test func noStdlibDoesNotInventAssociatedObjectKey() throws {
        let ctx = makeContextFromSource("annotation class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "AssociatedObjectKey"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceMarkerRetainsOptInAndAnnotationClassTarget() throws {
        let ctx = makeContextFromSource("""
        import kotlin.reflect.AssociatedObjectKey
        import kotlin.reflect.ExperimentalAssociatedObjects

        @OptIn(ExperimentalAssociatedObjects::class)
        @AssociatedObjectKey
        annotation class Key

        @OptIn(ExperimentalAssociatedObjects::class)
        @AssociatedObjectKey
        class WrongTarget
        """)
        let input = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/reflect/AssociatedObjects.kt"
        })
        _ = ctx.sourceManager.addFile(path: input.path, contents: input.contents, origin: .bundledStdlib)
        try runSema(ctx)
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "reflect", "AssociatedObjectKey"].map(ctx.interner.intern)
        let markers = sema.symbols.lookupAll(fqName: fqName)
        #expect(markers.count == 1)
        let marker = try #require(markers.first)
        let declaration = try #require(sema.symbols.symbol(marker))
        #expect(declaration.kind == .annotationClass)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: marker))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let annotations = sema.symbols.annotations(for: marker)
        #expect(annotations.contains { $0.annotationFQName == "kotlin.reflect.ExperimentalAssociatedObjects" })
        #expect(ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-ANNOTATION-TARGET" }.count == 1)
    }
}
