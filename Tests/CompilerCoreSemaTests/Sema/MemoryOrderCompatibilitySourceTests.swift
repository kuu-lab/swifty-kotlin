@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct MemoryOrderCompatibilitySourceTests {
    private let entries = ["RELAXED", "ACQUIRE", "RELEASE", "ACQUIRE_RELEASE", "SEQUENTIALLY_CONSISTENT"]

    @Test func noStdlibDoesNotInventCompatibilityMemoryOrder() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "concurrent", "atomics", "MemoryOrder"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func compatibilitySourceOwnsLegacyEnumEntries() throws {
        let ctx = makeContextFromSource("""
        import kotlin.concurrent.atomics.MemoryOrder
        fun acquire(): MemoryOrder = MemoryOrder.ACQUIRE
        fun sequential(): MemoryOrder = MemoryOrder.SEQUENTIALLY_CONSISTENT
        """)
        let source = try #require(BundledStdlib.collectBundledStdlibSources().first {
            $0.path == "__bundled_kotlin/concurrent/atomics/MemoryOrder.kt"
        })
        _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "concurrent", "atomics", "MemoryOrder"].map(ctx.interner.intern)
        let symbols = sema.symbols.lookupAll(fqName: fqName)
        #expect(symbols.count == 1)
        let memoryOrder = try #require(symbols.first)
        #expect(sema.symbols.symbol(memoryOrder)?.kind == .enumClass)
        #expect(!sema.symbols.isSyntheticStubSymbol(memoryOrder))
        let file = try #require(sema.symbols.sourceFileID(for: memoryOrder))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        for name in entries {
            let entry = try #require(sema.symbols.lookup(fqName: fqName + [ctx.interner.intern(name)]))
            #expect(!sema.symbols.isSyntheticStubSymbol(entry))
        }
    }

    @Test func jvmCatalogOwnsCompatibilityDeclarationForConsumers() throws {
        let declaration = try #require(JVMStdlibCatalog.manifest().declarations.first {
            $0.path == "kotlin/concurrent/atomics/MemoryOrder.kt"
        })
        #expect(declaration.commonSource == true)
        #expect(declaration.excludeFromStdlibBuild)
        #expect(declaration.runtimeFacade == nil)
        #expect(declaration.consumerIdentifiers == ["MemoryOrder"])
    }
}
