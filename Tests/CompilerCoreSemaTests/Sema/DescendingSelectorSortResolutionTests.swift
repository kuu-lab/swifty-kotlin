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

    @Test func bareSortArityRequiresApplicableDeclaration() throws {
        _ = try semaContext(from: """
            fun listEmpty(xs: List<Int>): Any? = xs.sortedBy()
            fun listMany(xs: List<Int>): Any? = xs.sortedBy(1, 2)
            fun safeEmpty(xs: List<Int>?): Any? = xs?.sortedByDescending()
            fun sequenceEmpty(xs: Sequence<Int>): Any? = xs.sortedBy()
            fun sequenceMany(xs: Sequence<Int>): Any? = xs.sortedByDescending(1, 2)
            fun inPlaceEmpty(xs: MutableList<Int>) = xs.sortBy()
            fun inPlaceMany(xs: MutableList<Int>) = xs.sortByDescending(1, 2)
            fun naturalMany(xs: List<Int>): Any? = xs.sorted(1)
            """, expecting: [.error("KSWIFTK-SEMA-0024", count: 8)])

        let ctx = try semaContext(from: """
            package probe
            fun List<Int>.sortedBy(): Int = 7
            fun List<Int>.sortedBy(a: Int, b: Int): Int = a + b
            fun List<Int>.sortedByDescending(): Int = 8
            fun Sequence<Int>.sortedBy(): Int = 9
            fun Sequence<Int>.sortedByDescending(a: Int, b: Int): Int = a + b
            fun MutableList<Int>.sortBy(): Int = 10
            fun MutableList<Int>.sortByDescending(a: Int, b: Int): Int = a + b
            fun List<Int>.sorted(a: Int): Int = a
            fun listEmpty(xs: List<Int>): Int = xs.sortedBy()
            fun listMany(xs: List<Int>): Int = xs.sortedBy(1, 2)
            fun safeEmpty(xs: List<Int>?): Int? = xs?.sortedByDescending()
            fun sequenceEmpty(xs: Sequence<Int>): Int = xs.sortedBy()
            fun sequenceMany(xs: Sequence<Int>): Int = xs.sortedByDescending(1, 2)
            fun inPlaceEmpty(xs: MutableList<Int>): Int = xs.sortBy()
            fun inPlaceMany(xs: MutableList<Int>): Int = xs.sortByDescending(1, 2)
            fun naturalMany(xs: List<Int>): Int = xs.sorted(1)
            """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var count = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let name: InternedString
            let args: [CallArgument]
            switch expression {
            case let .memberCall(_, callee, _, arguments, _),
                 let .safeMemberCall(_, callee, _, arguments, _):
                (name, args) = (callee, arguments)
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", ctx.interner.resolve(name)])
            #expect(binding.parameterMapping.count == args.count)
            count += 1
        }
        #expect(count == 8)

        _ = try semaContext(from: """
            fun listUnary(xs: List<Int>): List<Int> = xs.sortedBy { it }
            fun listNatural(xs: List<Int>): List<Int> = xs.sorted()
            fun listSafeUnary(xs: List<Int>?): List<Int>? = xs?.sortedByDescending { it }
            fun sequenceUnary(xs: Sequence<Int>): Sequence<Int> = xs.sortedBy { it }
            fun sequenceNatural(xs: Sequence<Int>): Sequence<Int> = xs.sorted()
            fun inPlaceUnary(xs: MutableList<Int>) = xs.sortBy { it }
            """)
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
