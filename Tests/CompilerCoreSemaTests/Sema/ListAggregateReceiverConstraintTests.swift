@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListAggregateReceiverConstraintTests {
    @Test(arguments: [
        "listOf(\"a\", \"b\").sum()",
        "listOf(true, false).sum()",
        "listOf(1, null).sum()",
        "listOf(\"a\", \"b\").average()",
        "listOf(true, false).average()",
        "listOf(1, null).average()",
    ])
    func requiresApplicableNumericDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func preservesNumericAndLexicalOverloads() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<String>.sum(): String = "sum:" + size
        fun List<Boolean>.average(): String = "avg:" + size
        fun ownSum(): String = listOf("a", "b").sum()
        fun ownAverage(): String = listOf(true, false).average()
        fun intSum(): Int = listOf(1, 2).sum()
        fun longSum(): Long = listOf(1L, 2L).sum()
        fun doubleAverage(): Double = listOf(1.0, 2.0).average()
        fun unsignedSum(): UInt = listOf(1u, 2u).sum()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.sum",
            "kotlin.collections.sum", "kotlin.collections.sum",
            "probe.average", "probe.sum",
        ])
    }
}
