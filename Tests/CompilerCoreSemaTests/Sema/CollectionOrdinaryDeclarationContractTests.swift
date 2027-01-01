@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct IterableReversedDeclarationTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int>.reversed(label: String): String = label
            """,
            """
            package witness
            import alternate.reversed
            fun label(): String = "value"
            fun use(values: List<Int>): String = values.reversed(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("reversed")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "reversed"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}

@Suite
struct ListAsReversedDeclarationTests {
    @Test
    func mutableReceiverCanSelectTheMoreSpecificDeclaredReturnType() throws {
        _ = try semaContext(from: """
        private fun <T> List<T>.asReversed(): List<T> = this
        private fun <T> MutableList<T>.asReversed(): MutableList<T> = this

        fun readOnly(values: List<Int>): List<Int> = values.asReversed()
        fun mutable(values: MutableList<Int>): MutableList<Int> = values.asReversed()
        fun optional(values: MutableList<Int>?): MutableList<Int>? = values?.asReversed()
        """, includeStdlib: false)
    }
}

@Suite
struct FilterNotNullToDeclarationTests {
    @Test
    func scopedExtensionWithNestedArgumentUsesOrdinaryBinding() throws {
        let ctx = try semaContext(from: [
            """
            package alternate
            fun List<Int?>.filterNotNullTo(label: String): String = label
            """,
            """
            package witness
            import alternate.filterNotNullTo
            fun label(): String = "value"
            fun use(values: List<Int?>): String = values.filterNotNullTo(label = label())
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let name = ctx.interner.intern("filterNotNullTo")
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, member, _, args, _) = expression,
                  member == name, args.count == 1 else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["alternate", "filterNotNullTo"].map(ctx.interner.intern))
        #expect(binding.parameterMapping == [0: 0])
    }
}

@Suite
struct SequenceWindowDeclarationResolutionTests {
    @Test(arguments: ["windowed", "chunked"])
    func bareWindowingRequiresDeclaration(member: String) throws {
        let ctx = try semaContext(from: """
        fun scalar(xs: Sequence<Int>) = xs.\(member)(2)
        fun transform(xs: Sequence<Int>) = xs.\(member)(2) { "x" }
        fun typed(xs: Sequence<Int>, callback: (List<Int>) -> String) = xs.\(member)(size = 2, transform = callback)
        fun safe(xs: Sequence<Int>?) = xs?.\(member)(2)
        fun marker() = (1..4).toList().asSequence().\(member)(2)
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: false)
        #expect(ctx.errorDiagnostics.filter { $0.code == "KSWIFTK-SEMA-0024" }.count == 5)
    }

    @Test
    func visibleDeclarationsRemainOrdinaryWithoutBundledSource() throws {
        let ctx = try semaContext(from: """
        fun Sequence<Int>.windowed(label: String): String = label
        fun Sequence<Int>.chunked(label: String): String = label
        fun named(xs: Sequence<Int>): String = xs.windowed(label = "window")
        fun safe(xs: Sequence<Int>?): String? = xs?.chunked(label = "chunk")
        fun local(xs: Sequence<Int>): String {
            fun Sequence<Int>.windowed(label: Int): String = "local"
            return xs.windowed(label = 2)
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        for member in ["windowed", "chunked"] {
            let ids = ast.arena.exprs.indices.compactMap { index -> ExprID? in
                let id = ExprID(rawValue: Int32(index))
                switch ast.arena.expr(id) {
                case let .memberCall(_, callee, _, _, _)?, let .safeMemberCall(_, callee, _, _, _)?:
                    return ctx.interner.resolve(callee) == member ? id : nil
                default:
                    return nil
                }
            }
            #expect(ids.count == (member == "windowed" ? 2 : 1))
            for id in ids {
                let chosen = try #require(sema.bindings.callBinding(for: id)?.chosenCallee)
                #expect(sema.symbols.isSourceBackedSymbol(chosen))
                #expect(!sema.symbols.isSyntheticStubSymbol(chosen))
            }
        }
    }
}

@Suite
struct CollectionFlowOrdinaryGateContractTests {
    @Test
    func unannotatedReductionLambdaKeepsLexicalExtension() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.reduce(operation: (Int, Int) -> Int): String = "selected"
        fun unnamed(xs: List<Int>): String = xs.reduce { a, b -> a + b }
        fun named(xs: List<Int>): String = xs.reduce(operation = { a, b -> a + b })
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expected = try #require(ctx.symbol("probe.reduce"))
        var count = 0
        for (index, expr) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, args, _) = expr,
                  name == ctx.interner.intern("reduce")
            else { continue }
            let id = ExprID(rawValue: Int32(index))
            let binding = try #require(sema.bindings.callBinding(for: id))
            #expect(binding.chosenCallee == expected)
            #expect(binding.parameterMapping == [0: 0])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            let lambda = try #require(args.first?.expr)
            #expect(!sema.bindings.isCollectionHOFLambdaExpr(lambda))
            count += 1
        }
        #expect(count == 2)
    }
}
