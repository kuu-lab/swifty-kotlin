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
        fun List<Int>.flatmap(transform: (Int) -> Iterable<Int>): String =
            "near:" + transform(3).item
        fun use(x: List<Int>): String = x.flatMap { Iterable(it+1) }
        fun useNearName(x: List<Int>): String = x.flatmap { Iterable(it+1) }
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for name in ["flatMap", "flatmap"] {
            let user = try #require(sema.symbols.lookup(
                fqName: ["shadows", name].map(ctx.interner.intern)
            ))
            let calls = memberCallExprIDs(
                named: name, in: ast, path: ctx.inputPath(), ctx: ctx, interner: ctx.interner
            )
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.callBinding(for: call)?.chosenCallee == user)
            #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
        }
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
        fun h(s: Collection<Int>): List<Int> = s.flatMap { setOf(it, it + 1) }
        fun i(s: Collection<Int>): List<Int> = s.flatMapIndexed { index, value -> listOf(index + value) }
        fun j(s: List<Int>): List<Int> = s.flatMapIndexed { index, value -> sequenceOf(index + value) }
        fun k(s: Set<Int>): List<Int> = s.flatMapIndexed { index, value -> listOf(index + value) }
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        var indexedCount = 0
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, args, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["flatMap", "flatMapIndexed"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            let member = ctx.interner.resolve(name)
            #expect(symbol.fqName == ["kotlin", "collections", member].map(ctx.interner.intern))
            if member == "flatMapIndexed" {
                let lambda = try #require(args.first?.expr)
                let type = try #require(sema.bindings.exprType(for: lambda))
                guard case let .functionType(function) = sema.types.kind(of: type) else {
                    Issue.record("Expected indexed flatMap lambda function type")
                    continue
                }
                #expect(function.params == [sema.types.intType, sema.types.intType])
                #expect(binding.parameterMapping == [0: 0])
                indexedCount += 1
            } else {
                count += 1
            }
        }
        #expect(count == 8)
        #expect(indexedCount == 3)
    }
}
