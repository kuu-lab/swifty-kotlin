@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct MutableSelectorSortResolutionTests {
    @Test(arguments: [
        "mutableListOf(1,2).sortBy(1)",
        "mutableListOf(1,2).sortBy()",
        "mutableListOf(1,2).sortBy(1,2)",
        "mutableListOf(1,2).sortByDescending(1)",
        "mutableListOf(1,2).sortByDescending()",
        "mutableListOf(1,2).sortByDescending(1,2)",
    ])
    func invalidSelectorRequiresApplicableDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func selectsMutableSourceAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
        package probe
        fun MutableList<Int>.sortBy(a: Int, b: Int): String = "own:" + (a+b)
        fun MutableList<Int>.sortByDescending(a: Int): String = "desc:" + a
        fun own(): String = mutableListOf(1,2).sortBy(1,2)
        fun ownDescending(): String = mutableListOf(1,2).sortByDescending(3)
        fun ascending(values: MutableList<Int>) { values.sortBy { it } }
        fun descending(values: MutableList<Int>, key: (Int)->Int?) {
            values.sortByDescending(key)
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sortBy", "sortByDescending"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.sortBy", "kotlin.collections.sortByDescending",
            "probe.sortBy", "probe.sortByDescending",
        ])
    }
}
