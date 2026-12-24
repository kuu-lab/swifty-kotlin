@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionFlatMapArgumentShapeTests {
    @Test(arguments: [
        "listOf(1,2).flatMap(1)",
        "listOf(1,2).flatMap()",
        "listOf(1,2).flatMap(1,2)",
        "setOf(1,2).flatMap(1)",
        "setOf(1,2).flatMap()",
        "setOf(1,2).flatMap(1,2)",
    ])
    func rejectsNonTransformAndIncorrectArity(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func resolvesLexicalShapesAndPreservesCallableValues(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.flatMap(a: Int, b: Int): String = "own:" + (a+b)
        fun \(receiver)<Int>.flatMap(a: Int): String = "scalar:" + a
        fun ownMulti(): String = \(factory)(1,2).flatMap(1,2)
        fun ownScalar(): String = \(factory)(1,2).flatMap(3)
        fun lists(f: (Int)->List<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        fun sequences(f: (Int)->Sequence<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        fun iterables(f: (Int)->Iterable<Int>): List<Int> = \(factory)(1,2).flatMap(f)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "flatMap"
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == Array(repeating: "kotlin.collections.flatMap", count: 3)
            + ["probe.flatMap", "probe.flatMap"])
    }
}
