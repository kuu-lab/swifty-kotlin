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
        fun listReduction(values: List<Int>, operation: (Int, Int) -> Int): Int =
            values.reduce(operation = operation)
        fun collectionReduction(values: Collection<Int>): Int? =
            values.reduceOrNull(operation = { acc, x -> acc + x })
        fun iterableReduction(values: Iterable<Int>): Int =
            values.reduceIndexed(operation = { i, acc, x -> i + acc + x })
        fun setReduction(values: Set<Int>): Int? =
            values.reduceIndexedOrNull(operation = { i, acc, x -> i + acc + x })
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var reductionTargets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average", "reduce", "reduceOrNull", "reduceIndexed", "reduceIndexedOrNull"]
                    .contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let target = symbol.fqName.map(ctx.interner.resolve).joined(separator: ".")
            if ["sum", "average"].contains(ctx.interner.resolve(name)) {
                targets.append(target)
            } else {
                reductionTargets.append(target)
                #expect(binding.parameterMapping == [0: 0])
                let argument = try #require(args.first?.expr)
                #expect(!sema.bindings.isCollectionHOFLambdaExpr(argument))
                let nullable = ctx.interner.resolve(name).hasSuffix("OrNull")
                let expectedType = nullable ? sema.types.makeNullable(sema.types.intType) : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == expectedType)
            }
        }
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.sum",
            "kotlin.collections.sum", "kotlin.collections.sum",
            "probe.average", "probe.sum",
        ])
        #expect(reductionTargets.sorted() == [
            "kotlin.collections.reduce", "kotlin.collections.reduceIndexed",
            "kotlin.collections.reduceIndexedOrNull", "kotlin.collections.reduceOrNull",
        ])
    }
}
