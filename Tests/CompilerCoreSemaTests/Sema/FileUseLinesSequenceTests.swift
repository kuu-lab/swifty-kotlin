@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct FileUseLinesSequenceTests {
    @Test func infersSequenceInputAndPreservesGenericResultAndNullability() throws {
        let ctx = try semaContext(from: """
        import java.io.File

        fun collect(file: File): List<String> = file.useLines { it.toList() }
        fun count(file: File): Int = file.useLines { lines: Sequence<String> -> lines.count() }
        fun first(file: File?): String? = file?.useLines(charset = Charsets.UTF_8) { it.first() }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            let callee: InternedString
            let range: SourceRange
            switch ast.arena.expr(id) {
            case let .memberCall(_, name, _, _, callRange), let .safeMemberCall(_, name, _, _, callRange):
                (callee, range) = (name, callRange)
            default:
                continue
            }
            guard ctx.interner.resolve(callee) == "useLines",
                  !ctx.sourceManager.path(of: range.start.file).contains("__bundled_")
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(chosen.fqName.map(ctx.interner.resolve) == ["kotlin", "io", "useLines"])
            #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let block = try #require(signature.parameterTypes.last)
            guard case let .functionType(callback) = sema.types.kind(of: block),
                  let element = callback.params.first,
                  case let .classType(sequence) = sema.types.kind(of: element)
            else {
                Issue.record("Expected a Sequence callback on the declared File.useLines overload")
                continue
            }
            let sequenceSymbol = try #require(sema.symbols.symbol(sequence.classSymbol))
            #expect(sequenceSymbol.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            count += 1
        }
        #expect(count == 3)
    }
}
