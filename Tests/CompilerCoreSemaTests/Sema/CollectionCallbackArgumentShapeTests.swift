@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionCallbackArgumentShapeTests {
    @Test(arguments: [
        "listOf(1,2).count(1)", "listOf(1,2).count(1,2)",
        "listOf(1,2).forEach(1)", "listOf(1,2).forEach()",
        "listOf(1,2).forEach(1,2)",
        "setOf(1,2).count(1)", "setOf(1,2).count(1,2)",
        "setOf(1,2).forEach(1)", "setOf(1,2).forEach()",
        "setOf(1,2).forEach(1,2)",
    ])
    func rejectsInvalidCallbackShapes(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test(arguments: ["List", "Set"])
    func resolvesLexicalOverloadAndFunctionValues(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.count(a: Int, b: Int): String = "count:" + (a+b)
        fun \(receiver)<Int>.forEach(a: Int): String = "each:" + a
        fun ownCount(): String = \(factory)(1,2).count(1,2)
        fun ownEach(): String = \(factory)(1,2).forEach(3)
        fun makePredicate(): (Int)->Boolean = { it > 1 }
        fun functionValues(p: (Int)->Boolean, a: (Int)->Unit): Int {
            \(factory)(1,2).forEach(a)
            return \(factory)(1,2).count(p) + \(factory)(1,2).count(makePredicate())
        }
        fun contextual(): Int {
            \(factory)(1,2).forEach { println(it) }
            return \(factory)(1,2).count { it > 1 }
        }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["count", "forEach"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.count", "kotlin.collections.count", "kotlin.collections.count",
            "kotlin.collections.forEach", "kotlin.collections.forEach",
            "probe.count", "probe.forEach",
        ])
    }

    @Test(arguments: [
        "fun invalid(xs:Sequence<Int>, f:(String)->Unit) = xs.forEach(f)",
        "fun invalid(xs:Sequence<Int>, f:(Int,Int)->Unit) = xs.forEach(f)",
        "fun invalid(xs:Sequence<Int>) = xs.forEach(1)",
        "fun invalid(xs:Sequence<Int>) = xs.forEach()",
        "fun invalid(xs:Sequence<Int>) = xs.forEach(1,2)",
    ])
    func sequenceForEachRequiresApplicableSourceCallback(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func sequenceForEachPreservesCanonicalAndLexicalCalls() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Sequence<Int>.forEach(f:(String)->Unit):String { f("abc"); return "own" }
            fun Sequence<Int>.forEach(x:Int):String = "scalar:" + x
            fun a(xs:Sequence<Int>, f:(Int)->Unit):Unit = xs.forEach(f)
            fun b(xs:Sequence<Int>, f:(String)->Unit):String = xs.forEach(f)
            fun c(xs:Sequence<Int>):String = xs.forEach(1)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == "forEach"
        }
        var targets: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == ["kotlin.sequences.forEach", "probe.forEach", "probe.forEach"])
    }
}
