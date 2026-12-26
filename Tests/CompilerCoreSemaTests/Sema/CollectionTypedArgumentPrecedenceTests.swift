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
    ])
    func listSelectorAggregateRequiresApplicableDeclaration(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func listSelectorAggregatePreservesLexicalAndCallableValueSelections() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.sumOf(a: Int, b: Int): String = "own:" + (a+b)
        fun List<Int>.sumBy(a: Int): String = "by:" + a
        fun List<Int>.sumByDouble(a: Int): String = "double:" + a
        fun ownSumOf(): String = listOf(1,2).sumOf(1,2)
        fun ownSumBy(): String = listOf(1,2).sumBy(3)
        fun ownDouble(): String = listOf(1,2).sumByDouble(4)
        fun sumOfValue(p: (Int)->Int): Int = listOf(1,2).sumOf(p)
        fun sumByValue(p: (Int)->Int): Int = listOf(1,2).sumBy(p)
        fun sumByDoubleValue(q: (Int)->Double): Double = listOf(1,2).sumByDouble(q)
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
