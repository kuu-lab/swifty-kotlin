@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CleanerSourceOwnershipTests {
    @Test func noStdlibDoesNotInventCleanerFactory() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "native", "ref", "createCleaner"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceFactoryPreservesGenericCallbackAndPrivateBridge() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.ref.Cleaner
        import kotlin.native.ref.createCleaner

        fun makeCleaner(resource: String?): Cleaner =
            createCleaner(resource = resource, cleanupAction = { _: String? -> })
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt", "native/ref/Cleaner.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let packageName = ["kotlin", "native", "ref"].map(ctx.interner.intern)
        let factories = sema.symbols.lookupAll(fqName: packageName + [ctx.interner.intern("createCleaner")])
        let factory = try #require(factories.first)
        #expect(factories.count == 1)
        let declaration = try #require(sema.symbols.symbol(factory))
        #expect(!declaration.flags.contains(.synthetic))
        #expect(declaration.visibility == .public)
        let signature = try #require(sema.symbols.functionSignature(for: factory))
        #expect(signature.typeParameterSymbols.count == 1)
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["resource", "cleanupAction"])
        #expect(sema.symbols.externalLinkName(for: factory) == nil)
        let bridge = try #require(sema.symbols.lookup(fqName: packageName + [ctx.interner.intern("createCleanerBridge")]))
        #expect(sema.symbols.symbol(bridge)?.visibility == .private)
        #expect(sema.symbols.externalLinkName(for: bridge) == "kk_cleaner_create")
    }
}
