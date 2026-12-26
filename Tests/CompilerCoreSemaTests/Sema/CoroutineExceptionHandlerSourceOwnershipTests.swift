@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct CoroutineExceptionHandlerSourceOwnershipTests {
    @Test func noStdlibDoesNotInventInternalExceptionHandler() throws {
        let ctx = makeContextFromSource("class Ordinary")
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        #expect(sema.symbols.lookupAll(fqName: fqName).isEmpty)
    }

    @Test func sourceHandlerPreservesNamedArgumentsAndRuntimeABI() throws {
        let ctx = makeContextFromSource("""
        import kotlin.coroutines.CoroutineContext
        import kotlinx.coroutines.InternalCoroutinesApi
        import kotlinx.coroutines.handleCoroutineException

        @OptIn(InternalCoroutinesApi::class)
        fun report(ctx: CoroutineContext, error: Throwable) {
            handleCoroutineException(context = ctx, exception = error)
        }
        """)
        let sources = try BundledStdlib.collectBundledStdlibSources()
        for path in ["__bundled_kotlinx/coroutines/Annotations.kt",
                     "__bundled_kotlin/internal/Annotations.kt",
                     "__bundled_kotlinx/coroutines/CoroutineExceptionHandlerApi.kt"] {
            let source = try #require(sources.first { $0.path == path })
            _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let fqName = ["kotlinx", "coroutines", "handleCoroutineException"].map(ctx.interner.intern)
        let declarations = sema.symbols.lookupAll(fqName: fqName)
        #expect(declarations.count == 1)
        let symbol = try #require(declarations.first)
        #expect(!sema.symbols.isSyntheticStubSymbol(symbol))
        let file = try #require(sema.symbols.sourceFileID(for: symbol))
        #expect(ctx.sourceManager.origin(of: file) == .bundledStdlib)
        let signature = try #require(sema.symbols.functionSignature(for: symbol))
        #expect(signature.valueParameterSymbols.compactMap { sema.symbols.symbol($0)?.name }.map(ctx.interner.resolve)
                == ["context", "exception"])
        #expect(signature.returnType == sema.types.unitType)
        #expect(sema.symbols.externalLinkName(for: symbol) == "kk_handle_coroutine_exception")
    }
}
