@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct BufferedReaderCloseSourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func directCloseUsesTheKotlinOverrideOrTheNoStdlibFallback(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import java.io.BufferedReader
            fun closeDirectly(reader: BufferedReader): Unit = reader.close()
            """,
            emit: mode == .artifact ? .executable : .kirDump,
            includeStdlib: mode != .none,
            allowDefaultStdlibLibrary: mode == .artifact
        )
        try runSema(ctx)
        #expect((ctx.options.stdlibLibraryPath != nil) == (mode == .artifact))
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let calls = memberCallExprIDs(named: "close", in: ast, interner: ctx.interner)
            .filter { isUserSourceExpr($0, in: ctx) }
        #expect(calls.count == 1)
        let call = try #require(calls.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let reader = try #require(ctx.symbol("java.io.BufferedReader"))
        let callee = binding.chosenCallee
        let declaration = try #require(symbols.symbol(callee))
        let signature = try #require(symbols.functionSignature(for: callee))
        #expect(declaration.fqName == ["java", "io", "BufferedReader", "close"].map(ctx.interner.intern))
        #expect(symbols.parentSymbol(for: callee) == reader)
        #expect(symbols.externalLinkName(for: callee) == "__kk_buffered_reader_close")
        #expect(signature.parameterTypes.isEmpty)
        #expect(signature.returnType == sema.types.unitType)
        #expect(symbols.isSourceBackedSymbol(callee) == (mode != .none))
        #expect(symbols.isSyntheticStubSymbol(callee) == (mode == .none))
        #expect(!ctx.diagnostics.diagnostics.contains {
            $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("BufferedReader.close")
        })
    }
}
