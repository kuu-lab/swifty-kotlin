@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct SequenceFlatMapTransformReturnValidationTests {
    @Test(arguments: [
        "flatMap { Iterable(it) }", "flatMap { Box(it) }",
        "flatMap { it }", "flatMap { Sequence(it) }",
        "flatMap { arrayOf(it) }", "flatMap { (it.toDouble())..4.0 }",
        "flatMapIndexed { i, x -> Box(i+x) }",
    ])
    func incompatibleConcreteTransformRequiresOrdinaryResolution(call: String) throws {
        let returnAnnotation = call == "flatMap { Iterable(it) }" ? ": kotlin.sequences.Sequence<Int>" : ""
        _ = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        class Sequence<T>(val item: T)
        class Box<T>(val item: T)
        fun invalid(s: kotlin.sequences.Sequence<Int>)\(returnAnnotation) = s.\(call)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func userExtensionCanOwnAnOtherwiseIncompatibleTransform() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Box<T>(val item: T)
        fun Sequence<Int>.flatMap(transform: (Int) -> Box<Int>): String =
            "own:" + transform(3).item
        fun use(x: Sequence<Int>): String = x.flatMap { Box(it+1) }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let user = try #require(sema.symbols.lookup(
            fqName: ["shadows", "flatMap"].map(ctx.interner.intern)
        ))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == user })
    }

    @Test func iterableSequenceAndDiscreteRangeTransformsStillResolve() throws {
        let ctx = try semaContext(from: """
        class Custom<T>(val item: T): Iterable<T> {
            override fun iterator(): Iterator<T> = listOf(item).iterator()
        }
        fun a(s: Sequence<Int>) = s.flatMap { listOf(it, it+1) }
        fun b(s: Sequence<Int>) = s.flatMap { setOf(it, it+1) }
        fun c(s: Sequence<Int>) = s.flatMap { sequenceOf(it, it+1) }
        fun d(s: Sequence<Int>) = s.flatMap { it..it+1 }
        fun e(s: Sequence<Int>) = s.flatMap { Custom(it) }
        fun f(s: Sequence<Int>) = s.flatMapIndexed { i,x -> listOf(i+x) }
        fun g(s: Sequence<Int>) = s.flatMapIndexed { i,x -> sequenceOf(i+x) }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["flatMap", "flatMapIndexed"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "sequences", ctx.interner.resolve(name)]
                .map(ctx.interner.intern))
            count += 1
        }
        #expect(count == 7)
    }
}
