@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangePredicateExtremumResolutionTests {
    private let declarations = """
    package kotlin.ranges
    open class IntProgression { val first: Int = 1; val last: Int = 5 }
    class IntRange : IntProgression()
    fun IntProgression.first(): Int = this.first
    fun IntProgression.last(): Int = this.last
    fun IntRange.first(predicate: (Int) -> Boolean): Int = this.first
    fun IntRange.last(predicate: (Int) -> Boolean): Int = this.last
    fun IntRange.firstOrNull(predicate: (Int) -> Boolean): Int? = this.first
    fun IntRange.lastOrNull(predicate: (Int) -> Boolean): Int? = this.last
    """

    @Test
    func preservesPropertiesAndNoArgumentCallsAndResolvesUserOverload() throws {
        let ctx = try semaContext(from: [
            declarations,
            """
            private fun IntRange.first(marker: String): String = marker
            fun readFirst(range: IntProgression): Int = range.first
            fun callFirst(range: IntProgression): Int = range.first()
            fun readLast(range: IntProgression): Int = range.last
            fun callLast(range: IntProgression): Int = range.last()
            fun scoped(): String = (1..5).first(marker = "local")
            fun filter(range: IntRange): Int = range.last(predicate = { it < 5 })
            fun safe(range: IntRange?): Int? = range?.firstOrNull(predicate = { it > 1 })
            """,
        ])
        #expect(ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func rejectsUnknownPredicateLabels() throws {
        _ = try semaContext(from: [
            declarations,
            """
            fun first(range: IntRange) = range.first(other = { x: Int -> x > 1 })
            fun last(range: IntRange) = range.last(other = { x: Int -> x > 1 })
            fun nullable() = (1..5).firstOrNull(other = { x: Int -> x > 1 })
            fun safe(range: IntRange?) = range?.lastOrNull(other = { x: Int -> x > 1 })
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 4)])
    }
}

@Suite
struct RangeFunctionScopeTests {
    private static let range = "package kotlin.ranges; class IntRange"
    private static let extensionSource = """
    package other

    fun IntRange.take(n: Int): String = "user"
    """

    @Test
    func doesNotSelectUnimportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        fun check(range: IntRange): String = range.take(1)
        """], expecting: [.error("KSWIFTK-SEMA-0024", containing: "Unresolved member function 'take'.", count: 1)])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(!sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
        let ast = try #require(ctx.ast)
        let call = try #require(firstExprID(in: ast) { _, expression in
            guard case let .memberCall(_, name, _, _, _) = expression else { return false }
            return name == ctx.interner.intern("take")
        })
        let diagnostic = try #require(ctx.errorDiagnostics.first)
        #expect(diagnostic.primaryRange == ast.arena.exprRange(call))
        #expect(sema.bindings.exprType(for: call) == sema.types.errorType)
        #expect(sema.bindings.callBinding(for: call) == nil)
    }

    @Test
    func selectsExplicitlyImportedRangeFunction() throws {
        let ctx = try semaContext(from: [Self.range, Self.extensionSource, """
        import other.take
        fun check(range: IntRange): String = range.take(1)
        """])
        let sema = try #require(ctx.sema)
        let extensionSymbol = try #require(sema.symbols.lookup(fqName: ["other", "take"].map(ctx.interner.intern)))
        #expect(sema.symbols.functionSignature(for: extensionSymbol)?.returnType == sema.types.stringType)
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == extensionSymbol })
    }
}

@Suite
struct RangeFoldOverloadResolutionTests {
    @Test
    func bindsOutOfOrderNamedFoldByDeclaredSlots() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.fold(initial: String, operation: (String, Int) -> String): String = initial
            """,
            """
            fun foldRange(range: IntRange): String =
                range.fold(operation = { acc: String, item: Int -> acc }, initial = "start")
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let fold = ctx.interner.intern("fold")
        let call = try #require(ast.arena.exprs.indices.first {
            if case let .memberCall(_, name, _, _, _) = ast.arena.exprs[$0] { return name == fold }
            return false
        })
        let id = ExprID(rawValue: Int32(call))
        let binding = try #require(sema.bindings.callBinding(for: id))
        #expect(sema.symbols.isSourceBackedSymbol(binding.chosenCallee))
        #expect(binding.parameterMapping == [0: 1, 1: 0])
        #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
    }
}

@Suite
struct RangeDeclaredTierOverloadResolutionTests {
    private let declarations = """
    package kotlin.ranges
    class IntRange
    fun IntRange.map(transform: (Int) -> Int): Int = transform(0)
    fun IntRange.map(marker: (String) -> String): String = marker("x")
    """

    @Test
    func contextualizesEachVisibleDeclaredOverloadWithoutLeakingDiagnostics() throws {
        let ctx = try semaContext(from: [
            declarations,
            """
            private fun IntRange.map(own: (Boolean) -> Boolean): Boolean = own(true)
            fun numeric(range: IntRange): Int = range.map(transform = { it + 2 })
            fun lexical(range: IntRange?): Boolean? = range?.map(own = { !it })
            fun text(range: IntRange?): String? = range?.map(marker = { it + "y" })
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("map")
        var labels: Set<String> = []
        for (index, expression) in ast.arena.exprs.enumerated() {
            let callee: InternedString
            switch expression {
            case let .memberCall(_, candidate, _, _, _), let .safeMemberCall(_, candidate, _, _, _):
                callee = candidate
            default:
                continue
            }
            guard callee == name else { continue }
            let call = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: call))
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            let parameter = try #require(signature.valueParameterSymbols.first.flatMap(sema.symbols.symbol))
            #expect(binding.parameterMapping == [0: 0])
            labels.insert(ctx.interner.resolve(parameter.name))
        }
        #expect(labels == ["transform", "own", "marker"])
    }

    @Test
    func rejectsWrongLabelsWithOnlyOneDeclaredRangeOverload() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(value: Int): Int = value
            """,
            """
            fun typed(range: IntRange): Int = range.random(other = 1)
            fun literal(): Int = (1..3).random(other = 1)
            fun safe(range: IntRange?): Int? = range?.random(other = 1)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 3)])
    }

    @Test
    func rejectsWrongTypesAfterMappingTheDeclaredRangeArgument() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(value: Int): Int = value
            """,
            """
            fun typed(range: IntRange): Int = range.random(value = "invalid")
            fun literal(): Int = (1..3).random(value = "invalid")
            fun safe(range: IntRange?): Int? = range?.random(value = "invalid")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0473", count: 3)])
    }

    @Test
    func preservesCanonicalRangeSourceBindingForScalarArguments() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.random(seed: Int): Int = seed
            """,
            """
            fun typed(range: IntRange): Int = range.random(seed = 1)
            fun literal(): Int = (1..3).random(seed = 1)
            fun safe(range: IntRange?): Int? = range?.random(seed = 1)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let callee = ctx.interner.intern("random")
        var calls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == callee else { continue }
            default:
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: ExprID(rawValue: Int32(index))))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(declaration.fqName.map(ctx.interner.resolve) == ["kotlin", "ranges", "random"])
            #expect(binding.parameterMapping == [0: 0])
            calls += 1
        }
        #expect(calls == 3)
    }
}
