@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ReaderUseLinesResolutionTests {
    @Test func readerAndBufferedReaderUseThePublicSequenceExtension() throws {
        let ctx = try semaContext(from: """
        import java.io.Reader
        import java.io.BufferedReader

        fun count(reader: Reader): Int = reader.useLines { lines: Sequence<String> -> lines.count() }
        fun first(reader: BufferedReader?): String? = reader?.useLines { it.first() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, callee, _, _, callRange), let .safeMemberCall(_, callee, _, _, callRange):
                (name, range) = (callee, callRange)
            default:
                continue
            }
            guard ctx.interner.resolve(name) == "useLines",
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "useLines"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let receiver = try #require(signature.receiverType)
            guard case let .classType(owner) = sema.types.kind(of: receiver) else {
                Issue.record("Expected the declared Reader receiver")
                continue
            }
            let ownerSymbol = try #require(sema.symbols.symbol(owner.classSymbol))
            #expect(ownerSymbol.fqName.map(ctx.interner.resolve) == ["java", "io", "Reader"])
            count += 1
        }
        #expect(count == 2)
    }
}
