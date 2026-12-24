@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct LockNominalSourceOwnershipTests {
    @Test func bareModeDoesNotInventLock() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        #expect(sema.symbols.lookupNominal(fqName: ["kotlin", "concurrent", "Lock"].map(ctx.interner.intern)) == nil)
    }

    @Test func declaredHandleOwnsTheExistingGenericWithLockSurface() throws {
        let ctx = makeContextFromSource("""
        import kotlin.concurrent.Lock
        import kotlin.concurrent.withLock

        fun integer(lock: Lock): Int = lock.withLock { 7 }
        fun text(lock: Lock): String = lock.withLock { "ok" }
        fun generic(lock: Lock, action: () -> String): String = lock.withLock(action)
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["concurrent/LockHandle.kt", "concurrent/Lock.kt", "internal/Annotations.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let pkg = ["kotlin", "concurrent"].map(ctx.interner.intern)
        let owner = pkg + [ctx.interner.intern("Lock")]
        let nominal = try #require(sema.symbols.lookupNominal(fqName: owner))
        #expect(sema.symbols.symbol(nominal)?.kind == .class)
        #expect(!sema.symbols.isSyntheticStubSymbol(nominal))
        let constructors = sema.symbols.lookupAll(fqName: owner + [ctx.interner.intern("<init>")])
        #expect(constructors.count == 1)
        #expect(constructors.allSatisfy { sema.symbols.symbol($0)?.visibility == .private })
        let withLock = try #require(sema.symbols.lookup(fqName: pkg + [ctx.interner.intern("withLock")]))
        #expect(!sema.symbols.isSyntheticStubSymbol(withLock))
        let bridge = try #require(sema.symbols.lookup(fqName: pkg + [ctx.interner.intern("__kkLockWithLock")]))
        #expect(sema.symbols.externalLinkName(for: bridge) == "__kk_lock_withLock")
    }
}
