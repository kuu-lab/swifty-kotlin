@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct ArraySortByUserExtensionTests {
    @Test
    func userArraySortByExtensionTakesPrecedence() throws {
        let ctx = try semaContext(from: """
        fun Array<out Int>.sortBy(selector: (Int) -> Int?) {}
        fun probe(values: Array<out Int>) { values.sortBy { it } }
        """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.interner.resolve(name) == "sortBy",
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["sortBy"])
            count += 1
        }
        #expect(count == 1)
    }
}
