@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionTypedArgumentPrecedenceTests {
    @Test(arguments: [true, false])
    func typedArgumentUsesFirstApplicableExtensionScope(named: Bool) throws {
        let argument = named ? "marker = value" : "value"
        let ctx = try semaContext(from: [
            """
            package imported
            fun Collection<Int>.asSequence(marker: String, suffix: String = "imported"): String = suffix
            """,
            """
            package witness
            import imported.asSequence
            private fun Collection<Int>.asSequence(marker: String): String = "package"
            fun use(values: Collection<Int>, value: String): String = values.asSequence(\(argument))
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression, args.count == 1,
                  name == ctx.interner.intern("asSequence") else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["imported", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }

    enum FixedLiteral: CaseIterable {
        case string, boolean, character

        var fixture: (type: String, expression: String) {
            switch self {
            case .string: ("String", "\"typed\"")
            case .boolean: ("Boolean", "true")
            case .character: ("Char", "'c'")
            }
        }
    }

    @Test(arguments: FixedLiteral.allCases)
    func fixedLiteralUsesFirstApplicableExtensionScope(_ literal: FixedLiteral) throws {
        let (type, expression) = literal.fixture
        let ctx = try semaContext(from: [
            """
            package imported
            fun Collection<Int>.asSequence(marker: \(type), suffix: String = "imported"): String = suffix
            """,
            """
            package witness
            import imported.asSequence
            private fun Collection<Int>.asSequence(marker: \(type)): String = "package"
            fun use(values: Collection<Int>): String = values.asSequence(marker = \(expression))
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression, args.count == 1,
                  name == ctx.interner.intern("asSequence") else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["imported", "asSequence"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }

    @Test(arguments: [
        "listOf(1,2).sumOf()", "listOf(1,2).sumOf(1,2)",
        "listOf(1,2).sumBy(1)", "listOf(1,2).sumBy()",
        "listOf(1,2).sumByDouble(1)", "listOf(1,2).sumByDouble(1,2)",
        "setOf(1,2).sumOf()", "setOf(1,2).sumOf(1,2)",
        "setOf(1,2).sumBy(1)", "setOf(1,2).sumBy()",
        "setOf(1,2).sumByDouble(1)", "setOf(1,2).sumByDouble(1,2)",
    ])
    func collectionSelectorAggregateRequiresApplicableDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test
    func bareListAndSequenceSumOfArityRequiresApplicableDeclaration() throws {
        _ = try semaContext(from: """
        fun listEmpty(xs: List<Int>): Any? = xs.sumOf()
        fun listMany(xs: List<Int>): Any? = xs.sumOf(1, 2)
        fun listSafe(xs: List<Int>?): Any? = xs?.sumOf()
        fun sequenceEmpty(xs: Sequence<Int>): Any? = xs.sumOf()
        fun sequenceMany(xs: Sequence<Int>): Any? = xs.sumOf(1, 2)
        """, expecting: [.error("KSWIFTK-SEMA-0024", count: 5)])

        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.sumOf(): Int = 7
        fun List<Int>.sumOf(a: Int, b: Int): Int = a + b
        fun Sequence<Int>.sumOf(): Int = 8
        fun Sequence<Int>.sumOf(a: Int, b: Int): Int = a + b
        fun listEmpty(xs: List<Int>): Int = xs.sumOf()
        fun listMany(xs: List<Int>): Int = xs.sumOf(1, 2)
        fun listSafe(xs: List<Int>?): Int? = xs?.sumOf()
        fun sequenceEmpty(xs: Sequence<Int>): Int = xs.sumOf()
        fun sequenceMany(xs: Sequence<Int>): Int = xs.sumOf(1, 2)
        fun listSelector(xs: List<Int>): Int = xs.sumOf { it }
        """)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var lexicalCalls = 0
        var standardSelectorCalls = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let id = ExprID(rawValue: Int32(index))
            let args: [CallArgument]
            switch expression {
            case let .memberCall(_, name, _, arguments, _),
                 let .safeMemberCall(_, name, _, arguments, _):
                guard ctx.interner.resolve(name) == "sumOf" else { continue }
                args = arguments
            default: continue
            }
            if args.count == 1 {
                #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                standardSelectorCalls += 1
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", "sumOf"])
            #expect(binding.parameterMapping.count == args.count)
            lexicalCalls += 1
        }
        #expect(lexicalCalls == 5)
        #expect(standardSelectorCalls == 1)
    }

    @Test(arguments: ["List", "Set"])
    func collectionSelectorAggregatePreservesLexicalAndCallableValueSelections(receiver: String) throws {
        let factory = receiver == "List" ? "listOf" : "setOf"
        let ctx = try semaContext(from: """
        package probe
        fun \(receiver)<Int>.sumOf(a: Int, b: Int): String = "own:" + (a+b)
        fun \(receiver)<Int>.sumBy(a: Int): String = "by:" + a
        fun \(receiver)<Int>.sumByDouble(a: Int): String = "double:" + a
        fun ownSumOf(): String = \(factory)(1,2).sumOf(1,2)
        fun ownSumBy(): String = \(factory)(1,2).sumBy(3)
        fun ownDouble(): String = \(factory)(1,2).sumByDouble(4)
        fun sumOfValue(p: (Int)->Int): Int = \(factory)(1,2).sumOf(p)
        fun sumByValue(p: (Int)->Int): Int = \(factory)(1,2).sumBy(p)
        fun sumByDoubleValue(q: (Int)->Double): Double = \(factory)(1,2).sumByDouble(q)
        """, includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, name, _, _, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sumOf", "sumBy", "sumByDouble"].contains(ctx.interner.resolve(name))
            else { continue }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
        }
        #expect(targets.sorted() == [
            "kotlin.collections.sumBy", "kotlin.collections.sumByDouble", "kotlin.collections.sumOf",
            "probe.sumBy", "probe.sumByDouble", "probe.sumOf",
        ])
    }
}
