@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct CancellationExceptionConstructorSourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func bothSourceAndBootstrapConstructorsKeepTheirRuntimeLinks(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import kotlin.coroutines.cancellation.CancellationException
            fun emptyCancellation(): CancellationException = CancellationException()
            fun textCancellation(): CancellationException = CancellationException("stopped")
            fun causeCancellation(cause: Throwable): CancellationException = CancellationException(cause)
            fun fullCancellation(cause: Throwable): CancellationException = CancellationException("stopped", cause)
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let fqName = ["kotlin", "coroutines", "cancellation", "CancellationException"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: fqName))
        let selected = sema.bindings.callBindings
            .filter { expression, _ in isUserSourceExpr(expression, in: ctx) }
            .map { $0.value.chosenCallee }
        #expect(selected.count == 4)
        guard selected.count == 4 else { return }
        var links: Set<String> = []
        for callee in selected {
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.kind == .constructor)
            #expect(sema.symbols.parentSymbol(for: callee) == owner)
            #expect(sema.symbols.isSourceBackedSymbol(callee) == (mode != .none))
            #expect(sema.symbols.isSyntheticStubSymbol(callee) == (mode == .none))
            links.insert(try #require(sema.symbols.externalLinkName(for: callee)))
        }
        #expect(links == [
            "__kk_cancellation_exception_new",
            "__kk_cancellation_exception_new_message",
            "__kk_cancellation_exception_new_cause",
            "__kk_cancellation_exception_new_message_cause",
        ])
    }
}
