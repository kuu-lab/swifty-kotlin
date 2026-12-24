@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineStartPropertyOwnershipTests {
    @Test(arguments: [false, true])
    func propertyUsesOrdinaryDeclarationWhenBundled(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.CoroutineStart
        fun check(start: CoroutineStart): Boolean = start.isLazy
        """)
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            let source = try #require(sources.first {
                $0.path == "__bundled_kotlinx/coroutines/CoroutineStart.kt"
            })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "CoroutineStart", "isLazy"].map(ctx.interner.intern)
        let properties = sema.symbols.lookupAll(fqName: fqName).filter { sema.symbols.symbol($0)?.kind == .property }
        #expect(properties.count == 1)
        let property = try #require(properties.first)
        let declaration = try #require(sema.symbols.symbol(property))
        #expect(sema.symbols.propertyType(for: property) == sema.types.booleanType)
        #expect(declaration.flags.contains(.synthetic) != bundled)
        #expect((declaration.declSite != nil) == bundled)
        // The declaration-free property still has the folding marker; the
        // ordinary source getter has no external runtime marker.
        #expect((sema.symbols.externalLinkName(for: property) == nil) == bundled)
    }
}
