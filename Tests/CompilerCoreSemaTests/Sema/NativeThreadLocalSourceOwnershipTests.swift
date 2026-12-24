@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeThreadLocalSourceOwnershipTests {
    @Test func noStdlibDoesNotInventThreadLocalAnnotation() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "ThreadLocal"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceAnnotationStillMarksKIRThreadLocalStorage() throws {
        let ctx = makeContextFromSource("""
        package fixture
        import kotlin.native.concurrent.ThreadLocal

        @ThreadLocal
        var isolated: Any? = null
        var ordinary: Any? = null
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/native/concurrent/Annotations.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "concurrent", "ThreadLocal"].map(ctx.interner.intern)
        let annotations = sema.symbols.lookupAll(fqName: fqName)
        #expect(annotations.count == 1)
        let annotation = try #require(annotations.first)
        let declaration = try #require(sema.symbols.symbol(annotation))
        #expect(declaration.kind == .annotationClass)
        #expect(!declaration.flags.contains(.synthetic))
        let file = try #require(sema.symbols.sourceFileID(for: annotation))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)

        let isolated = try #require(sema.symbols.lookup(fqName: ["fixture", "isolated"].map(ctx.interner.intern)))
        let ordinary = try #require(sema.symbols.lookup(fqName: ["fixture", "ordinary"].map(ctx.interner.intern)))
        let kir = try #require(ctx.kir)
        let globals = kir.arena.declarations.compactMap { declaration -> KIRGlobal? in
            guard case let .global(global) = declaration else { return nil }
            return global
        }
        #expect(globals.first { $0.symbol == isolated }?.isThreadLocal == true)
        #expect(globals.first { $0.symbol == ordinary }?.isThreadLocal == false)
    }
}
