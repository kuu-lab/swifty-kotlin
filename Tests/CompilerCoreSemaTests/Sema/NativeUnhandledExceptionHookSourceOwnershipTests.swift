@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct NativeUnhandledExceptionHookSourceOwnershipTests {
    private let links = [
        "getUnhandledExceptionHook": "kk_native_getUnhandledExceptionHook",
        "setUnhandledExceptionHook": "kk_native_setUnhandledExceptionHook",
        "processUnhandledException": "kk_native_processUnhandledException",
        "terminateWithUnhandledException": "kk_native_terminateWithUnhandledException",
    ]

    @Test func noStdlibDoesNotInventHookAPI() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        for name in Array(links.keys) + ["ReportUnhandledExceptionHook"] {
            let fqName = ["kotlin", "native", name].map(ctx.interner.intern)
            #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
        }
    }

    @Test func sourceHooksPreserveAbiAndThrowingContract() throws {
        let ctx = makeContextFromSource("""
        @file:OptIn(kotlin.experimental.ExperimentalNativeApi::class)
        import kotlin.native.ReportUnhandledExceptionHook
        import kotlin.native.getUnhandledExceptionHook
        import kotlin.native.setUnhandledExceptionHook
        import kotlin.native.processUnhandledException
        import kotlin.native.terminateWithUnhandledException

        fun read(): ReportUnhandledExceptionHook? = getUnhandledExceptionHook()
        fun install(hook: ReportUnhandledExceptionHook?): ReportUnhandledExceptionHook? =
            setUnhandledExceptionHook(hook = hook)
        fun process(error: Throwable) { processUnhandledException(throwable = error) }
        fun terminate(error: Throwable): Nothing = terminateWithUnhandledException(throwable = error)
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["experimental/ExperimentalNativeApi.kt", "internal/Annotations.kt",
                     "IgnorableReturnValue.kt", "native/Runtime.kt"] {
            let source = try #require(sources.first { $0.path == "__bundled_kotlin/\(path)" })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let native = ["kotlin", "native"].map(ctx.interner.intern)
        let alias = try #require(sema.symbols.lookup(fqName: native + [ctx.interner.intern("ReportUnhandledExceptionHook")]))
        #expect(sema.symbols.symbol(alias)?.kind == .typeAlias)
        #expect(sema.symbols.symbol(alias)?.flags.contains(.synthetic) == false)
        for (name, link) in links {
            let candidates = sema.symbols.lookupAll(fqName: native + [ctx.interner.intern(name)])
            #expect(candidates.count == 1)
            let symbol = try #require(candidates.first)
            let declaration = try #require(sema.symbols.symbol(symbol))
            #expect(!declaration.flags.contains(.synthetic))
            #expect(sema.symbols.externalLinkName(for: symbol) == link)
            let signature = try #require(sema.symbols.functionSignature(for: symbol))
            if name == "processUnhandledException" {
                #expect(signature.canThrow)
                #expect(declaration.flags.contains(.throwingFunction))
            }
        }
    }
}
