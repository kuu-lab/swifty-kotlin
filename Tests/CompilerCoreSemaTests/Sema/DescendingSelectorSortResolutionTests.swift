@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct DescendingSelectorSortResolutionTests {
    @Test(arguments: [
        "listOf(1,2).sortedByDescending(1)",
        "listOf(1,2).sortedByDescending()",
        "listOf(1,2).sortedByDescending(1,2)",
    ])
    func invalidSelectorShapeRequiresOrdinaryResolution(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func selectsDeclaredAndLexicalDescendingSorts() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.sortedByDescending(a: Int, b: Int): String = "own:" + (a+b)
        fun own(): String = listOf(1,2).sortedByDescending(1,2)
        fun lambda(): List<Int> = listOf(1,3,2).sortedByDescending { it }
        fun nullable(): List<Int> =
            listOf(1,2,3).sortedByDescending { if (it == 2) null else it }
        fun functionValue(key: (Int)->Int): List<Int> =
            listOf(1,2,3).sortedByDescending(key)
        fun setSort(values: Set<Int>, key: (Int)->Int?): List<Int> =
            values.sortedByDescending(key)
        fun iterableSort(values: Iterable<Int>, key: (Int)->Int?): List<Int> =
            values.sortedByDescending(key)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "sortedByDescending"
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == Array(repeating: "kotlin.collections.sortedByDescending", count: 5)
            + ["probe.sortedByDescending"])
    }
}
