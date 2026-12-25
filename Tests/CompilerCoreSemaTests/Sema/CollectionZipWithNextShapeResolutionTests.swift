@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionZipWithNextShapeResolutionTests {
    @Test(arguments: [
        "listOf(1, 2).zipWithNext<String>()",
        "sequenceOf(1, 2).zipWithNext<String>()",
        "listOf(1, 2).zipWithNext(1, 2)",
        "sequenceOf(1, 2).zipWithNext(1, 2)",
    ])
    func rejectsInapplicableDeclaredOverloads(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func resolvesExplicitPairAndLexicalOverloadShapes() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.zipWithNext(a: Int, b: Int): String = "list:" + (a+b)
        fun Sequence<Int>.zipWithNext(a: Int, b: Int): String = "seq:" + (a+b)
        fun listOwn(): String = listOf(1,2).zipWithNext(1,2)
        fun sequenceOwn(): String = sequenceOf(1,2).zipWithNext(2,3)
        fun listPair(): List<Pair<Int,Int>> = listOf(1,2).zipWithNext<Int>()
        fun sequencePair(): Sequence<Pair<Int,Int>> = sequenceOf(1,2).zipWithNext<Int>()
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "zipWithNext"
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.zipWithNext",
            "kotlin.sequences.zipWithNext",
            "probe.zipWithNext", "probe.zipWithNext",
        ])
    }
}
