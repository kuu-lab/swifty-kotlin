@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct BufferedReaderQuerySourceTests {
    enum StdlibMode: CaseIterable {
        case none
        case source
        case artifact
    }

    @Test(arguments: StdlibMode.allCases)
    func lineAndReadinessQueriesResolveInEachMode(mode: StdlibMode) throws {
        if mode == .artifact {
            TestStdlibCache.shared.prepare()
            _ = try #require(CompilerOptions.defaultStdlibLibraryPath)
        }
        let ctx = makeContextFromSource(
            """
            import java.io.BufferedReader
            fun line(reader: BufferedReader): String? = reader.readLine()
            fun ready(reader: BufferedReader): Boolean = reader.ready()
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
        let reader = try #require(ctx.symbol("java.io.BufferedReader"))
        let cases = [
            ("readLine", "__kk_buffered_reader_readLine", sema.types.makeNullable(sema.types.stringType)),
            ("ready", "__kk_buffered_reader_ready", sema.types.booleanType),
        ]
        for (member, linkName, resultType) in cases {
            let calls = memberCallExprIDs(named: member, in: ast, interner: ctx.interner)
                .filter { isUserSourceExpr($0, in: ctx) }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = binding.chosenCallee
            let declaration = try #require(symbols.symbol(callee))
            let signature = try #require(symbols.functionSignature(for: callee))
            #expect(declaration.fqName == ["java", "io", "BufferedReader", member].map(ctx.interner.intern))
            #expect(symbols.parentSymbol(for: callee) == reader)
            #expect(symbols.externalLinkName(for: callee) == linkName)
            #expect(signature.parameterTypes.isEmpty)
            #expect(signature.returnType == resultType)
            #expect(symbols.isSourceBackedSymbol(callee) == (mode != .none))
            #expect(symbols.isSyntheticStubSymbol(callee) == (mode == .none))
            #expect(!declaration.flags.contains(.openType))
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("BufferedReader.\(member)")
            })
        }
    }
}
