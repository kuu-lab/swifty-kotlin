@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct BufferedReaderSourceOwnershipTests {
    @Test(arguments: NativeStdlibOwnershipMode.allCases)
    func closeAndQueriesKeepTheirContracts(mode: NativeStdlibOwnershipMode) throws {
        let ctx = try mode.context(for: """
        import java.io.BufferedReader
        fun closeDirectly(reader: BufferedReader): Unit = reader.close()
        fun line(reader: BufferedReader): String? = reader.readLine()
        fun ready(reader: BufferedReader): Boolean = reader.ready()
        """)

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let symbols = sema.symbols
        let reader = try #require(ctx.symbol("java.io.BufferedReader"))
        let cases = [
            ("close", "__kk_buffered_reader_close", sema.types.unitType),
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
            #expect(mode.matchesOrigin(of: callee, in: ctx))
            if mode != .none {
                #expect(symbols.annotations(for: callee).contains {
                    $0.annotationFQName == "kotlin.internal.KsSymbolName"
                })
            }
            if member != "close" {
                #expect(!declaration.flags.contains(.openType))
            }
            #expect(!ctx.diagnostics.diagnostics.contains {
                $0.code == "KSWIFTK-SEMA-0102" && $0.message.contains("BufferedReader.\(member)")
            })
        }
    }
}
