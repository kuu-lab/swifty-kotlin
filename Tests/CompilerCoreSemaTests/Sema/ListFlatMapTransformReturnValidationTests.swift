@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ListFlatMapTransformReturnValidationTests {
    @Test(arguments: [
        "Iterable(it)", "Box(it)", "it", "(it.toDouble())..4.0", "arrayOf(it)",
    ])
    func incompatibleConcreteTransformRequiresOrdinaryResolution(transform: String) throws {
        let returnAnnotation = transform == "Iterable(it)" ? ": List<Int>" : ""
        _ = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        class Box<T>(val item: T)
        fun invalid(s: List<Int>)\(returnAnnotation) = s.flatMap { \(transform) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func userExtensionCanOwnAnOtherwiseIncompatibleTransform() throws {
        let ctx = try semaContext(from: """
        package shadows
        class Iterable<T>(val item: T)
        fun List<Int>.flatMap(transform: (Int) -> Iterable<Int>): String =
            "own:" + transform(3).item
        fun use(x: List<Int>): String = x.flatMap { Iterable(it+1) }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let user = try #require(sema.symbols.lookup(
            fqName: ["shadows", "flatMap"].map(ctx.interner.intern)
        ))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == user })
    }

    @Test func iterableSequenceAndDiscreteRangeTransformsStillResolve() throws {
        let ctx = try semaContext(from: """
        class Custom<T>(val inner: T) : Iterable<T> {
            override fun iterator(): Iterator<T> = listOf(inner).iterator()
        }
        fun a(s: List<Int>) = s.flatMap { listOf(it, it+1) }
        fun b(s: List<Int>) = s.flatMap { setOf(it, it+1) }
        fun c(s: List<Int>) = s.flatMap { sequenceOf(it, it+1) }
        fun d(s: List<Int>) = s.flatMap { it..(it+1) }
        fun e(s: List<Int>) = s.flatMap { Custom(it) }
        fun f(s: List<Int>) = s.flatMap { emptyList<Int>() }
        fun g(s: List<Int>) = s.flatMap { if (it < 0) error("bad") else listOf(it) }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ctx.interner.resolve(name) == "flatMap"
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName == ["kotlin", "collections", "flatMap"].map(ctx.interner.intern))
            count += 1
        }
        #expect(count == 7)
    }
}
