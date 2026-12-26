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

    @Test(arguments: [
        "fun invalid(xs:Sequence<Int>, f:(String)->Sequence<Int>) = xs.flatMap(f)",
        "fun invalid(xs:Sequence<Int>, f:(Int)->Sequence<Int>?) = xs.flatMap(f)",
        "fun invalid(xs:Sequence<Int>, f:(String,Int)->Sequence<Int>) = xs.flatMapIndexed(f)",
        "fun invalid(xs:Sequence<Int>, f:(Int,Int)->Sequence<Int>?) = xs.flatMapIndexed(f)",
    ])
    func namedSequenceTransformValueRequiresApplicableSignature(source: String) throws {
        _ = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func typedSequenceTransformValuesPreserveSourceAndLexicalSelection() throws {
        let ctx = try semaContext(from: """
            package probe
            fun Sequence<Int>.flatMap(f:(String)->Sequence<Int>):String = "own:" + f("abc").toList().size
            fun Sequence<Int>.flatMapIndexed(f:(String,Int)->Sequence<Int>):String = "idx:" + f("abc",3).toList().size
            fun a(xs:Sequence<Int>, f:(Int)->Sequence<Int>): Sequence<Int> = xs.flatMap(f)
            fun b(xs:Sequence<Int>, f:(Int,Int)->Sequence<Int>): Sequence<Int> = xs.flatMapIndexed(f)
            fun c(xs:Sequence<Int>, f:(String)->Sequence<Int>): String = xs.flatMap(f)
            fun d(xs:Sequence<Int>, f:(String,Int)->Sequence<Int>): String = xs.flatMapIndexed(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ["flatMap", "flatMapIndexed"].contains(ctx.interner.resolve(name))
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == [
            "kotlin.sequences.flatMap", "kotlin.sequences.flatMapIndexed",
            "probe.flatMap", "probe.flatMapIndexed",
        ])
    }

    @Test(arguments: ["Iterable", "List", "Collection", "Set", "Bag"], [false, true])
    func typedSequenceIterableTransformRejectsWrongSignature(returned: String, indexed: Bool) throws {
        let member = indexed ? "flatMapIndexed" : "flatMap"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
        let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
        for transform in ["(\(params))->\(resultType)?", "(\(wrongParams))->\(resultType)"] {
            _ = try semaContext(from: """
                \(declaration)
                fun invalid(xs: Sequence<Int>, f:\(transform)) = xs.\(member)(f)
                """, expecting: [.error(atLeast: true)], includeStdlib: true)
        }
    }

    @Test(arguments: ["Iterable", "List", "Collection", "Set", "Bag"], [false, true])
    func typedSequenceIterableTransformResolvesCanonicalAndLexicalOverloads(returned: String, indexed: Bool) throws {
        let member = indexed ? "flatMapIndexed" : "flatMap"
        let params = indexed ? "Int,Int" : "Int"
        let wrongParams = indexed ? "String,Int" : "String"
        let invoke = indexed ? #"f("abc",3)"# : #"f("abc")"#
        let resultType = returned == "Bag" ? "Bag" : "\(returned)<Int>"
        let declaration = returned == "Bag" ? "interface Bag : Iterable<Int>" : ""
        let ctx = try semaContext(from: """
            package probe
            \(declaration)
            fun Sequence<Int>.\(member)(f:(\(wrongParams))->\(resultType)): String = "own:" + \(invoke).toList().size
            fun a(xs:Sequence<Int>, f:(\(params))->\(resultType)): Sequence<Int> = xs.\(member)(f)
            fun b(xs:Sequence<Int>, f:(\(wrongParams))->\(resultType)): String = xs.\(member)(f)
            """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return ctx.interner.resolve(name) == member
        }
        var names: [String] = []
        for call in calls {
            let binding = try #require(sema.bindings.callBinding(for: call))
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            names.append(callee.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(names.sorted() == ["kotlin.sequences.\(member)", "probe.\(member)"])
    }
}
