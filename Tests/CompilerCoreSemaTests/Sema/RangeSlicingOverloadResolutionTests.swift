@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct RangeDropOverloadResolutionTests {
    @Test
    func usesVisibleApplicableCountOverloadsIncludingSafeCalls() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.drop(n: Int): Int = n
            """,
            """
            private fun IntRange.drop(marker: String): String = marker
            fun numeric(range: IntRange): Int = range.drop(n = 2)
            fun literal(): Int = (1..4).drop(2)
            fun nullable(range: IntRange?): Int? = range?.drop(n = 2)
            fun scoped(range: IntRange): String = range.drop(marker = "user")
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("drop")
        let choices = ast.arena.exprs.enumerated().compactMap { index, expr -> TypeID? in
            switch expr {
            case let .memberCall(_, callee, _, _, _),
                 let .safeMemberCall(_, callee, _, _, _):
                guard callee == name,
                      let chosen = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
                else { return nil }
                return sema.symbols.functionSignature(for: chosen)?.parameterTypes.first
            default:
                return nil
            }
        }
        #expect(choices.count == 4)
        #expect(choices.filter { $0 == sema.types.intType }.count == 3)
        #expect(choices.filter { $0 == sema.types.stringType }.count == 1)
    }

    @Test
    func rejectsWrongCountTypeAndLabelOnTypedAndNullableReceivers() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.drop(n: Int): Int = n
            """,
            """
            fun badType(range: IntRange, n: String) = range.drop(n)
            fun badName(range: IntRange) = range.drop(notN = 1)
            fun badSafeName(range: IntRange?) = range?.drop(notN = 1)
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0473"),
            .error("KSWIFTK-SEMA-0002", count: 2),
        ])
    }
}

@Suite
struct RangeTakeOverloadResolutionTests {
    @Test
    func resolvesApplicableTakeOnTypedReceiverAndRangeExpression() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class IntRange
            fun IntRange.take(n: Int): Int = n
            fun IntRange.take(n: String): String = n
            """,
            """
            fun concrete(range: IntRange): String = range.take("user")
            fun literal(): String = (1..4).take(n = "user")
            fun numeric(): Int = (1..4).take(2)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let name = ctx.interner.intern("take")
        let choices = ast.arena.exprs.enumerated().compactMap { index, expr -> TypeID? in
            guard case let .memberCall(_, callee, _, _, _) = expr, callee == name,
                  let chosen = sema.bindings.callBinding(for: ExprID(rawValue: Int32(index)))?.chosenCallee
            else { return nil }
            return sema.symbols.functionSignature(for: chosen)?.parameterTypes.first
        }
        #expect(choices.count == 3)
        #expect(choices.filter { $0 == sema.types.stringType }.count == 2)
        #expect(choices.filter { $0 == sema.types.intType }.count == 1)
    }
}

@Suite
struct RangeWindowOverloadResolutionTests {
    private let declarations = """
    package kotlin.ranges
    class IntRange
    fun IntRange.chunked(size: Int): Int = size
    fun IntRange.windowed(size: Int, step: Int = 1, partialWindows: Boolean = false): Int = size
    """

    @Test
    func bindsDefaultAndReorderedArgumentsAndVisibleExtensions() throws {
        let ctx = try semaContext(from: [
            declarations,
            """
            private fun IntRange.chunked(marker: String): String = marker
            fun typed(range: IntRange): Int = range.chunked(size = 2)
            fun literal(): String = (1..4).chunked(marker = "local")
            fun safe(range: IntRange?): Int? = range?.windowed(partialWindows = true, size = 2)
            """,
        ])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let chunked = ctx.interner.intern("chunked")
        let windowed = ctx.interner.intern("windowed")
        var count = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            let name: InternedString
            switch expression {
            case let .memberCall(_, callee, _, _, _),
                 let .safeMemberCall(_, callee, _, _, _):
                name = callee
            default:
                continue
            }
            guard name == chunked || name == windowed else { continue }
            let id = ExprID(rawValue: Int32(index))
            let call = try #require(sema.bindings.callBinding(for: id))
            let chosen = try #require(sema.symbols.symbol(call.chosenCallee))
            let signature = try #require(sema.symbols.functionSignature(for: chosen.id))
            #expect(sema.symbols.isSourceBackedSymbol(chosen.id))
            if name == windowed {
                #expect(call.parameterMapping == [0: 2, 1: 0])
                #expect(signature.parameterTypes == [sema.types.intType, sema.types.intType, sema.types.booleanType])
                #expect(sema.bindings.exprType(for: id) == sema.types.makeNullable(sema.types.intType))
            } else {
                let isStringOverload = signature.parameterTypes == [sema.types.stringType]
                let resolvedType = isStringOverload ? sema.types.stringType : sema.types.intType
                #expect(sema.bindings.exprType(for: id) == resolvedType)
                #expect(signature.returnType == resolvedType)
            }
            count += 1
        }
        #expect(count == 3)
    }

    @Test
    func rejectsWrongLabelsAndCountsIncludingSafeCalls() throws {
        _ = try semaContext(from: [
            declarations,
            """
            fun badChunkType(range: IntRange, size: String) = range.chunked(size)
            fun badChunkLabel(range: IntRange) = range.chunked(other = 2)
            fun badWindowType(range: IntRange, size: String) = range.windowed(size)
            fun badWindowName(range: IntRange?) = range?.windowed(other = 2)
            fun badWindowStep(range: IntRange) = range.windowed(size = 2, step = true)
            """,
        ], expecting: [
            .error("KSWIFTK-SEMA-0473", count: 3),
            .error("KSWIFTK-SEMA-0002", count: 2),
        ])
    }

    @Test
    func usesGenericIterableCandidateForLongRangeExpressions() throws {
        _ = try semaContext(from: [
            """
            package kotlin.ranges
            class LongRange : Iterable<Long>
            """,
            """
            package kotlin.collections
            fun <T> Iterable<T>.windowed(size: Int): Int = size
            """,
            """
            fun valid(): Int = (1L..4L).windowed(size = 2)
            fun invalid() = (1L..4L).windowed(other = 2)
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002")])
    }

    @Test
    func ignoresForeignExtensionsAndUsesOuterRangeOverloadForWrongArity() throws {
        _ = try semaContext(from: [
            declarations,
            """
            package foreign
            private fun IntRange.windowed(marker: String): String = marker
            fun IntRange.chunked(marker: String): String = marker
            """,
            """
            fun scoped(range: IntRange): Int {
                fun IntRange.chunked(a: String, b: String): String = a + b
                return range.chunked(size = 2)
            }
            fun hidden(range: IntRange?) = range?.windowed(marker = "private")
            fun unimported(range: IntRange) = range.chunked(marker = "unimported")
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0002", count: 2)])
    }

    @Test(arguments: [
        ("bootstrapRangeSegmentationRequiresADeclarationWhenUnwired", """
        fun prefix() = (1..3).take(2)
        fun suffix() = (1..3).drop(2)
        fun chunks() = (1..3).chunked(2)
        fun windows() = (1..3).windowed(2)
        fun strideWindows() = (1..3).windowed(2, 1)
        fun partialWindows() = (1..3).windowed(2, 1, true)
        """, 6),
        ("bootstrapWindowedDoesNotTreatCallbacksAsScalarArguments", """
        fun windowSize(window: List<Long>): Int = 2
        fun literal() = (1L..4L).windowed(2, transform = { _: List<Long> -> 7 })
        fun reference() = (1L..4L).windowed(2, ::windowSize)
        fun value(transform: (List<Char>) -> Int) = ('a'..'d').windowed(2, transform)
        """, 3),
    ])
    func bootstrapRangeSegmentationAndWindowedRequireDeclarations(caseName: String, source: String, count: Int) throws {
        _ = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0024", count: count)], includeStdlib: false)
    }

    @Test
    func declaredWindowedTransformUsesOrdinaryResolution() throws {
        let ctx = try semaContext(from: [
            """
            package kotlin.ranges
            class LongRange : Iterable<Long>
            """,
            """
            private fun LongRange.windowed(size: Int, transform: (List<Long>) -> String): String = "declared"
            fun literal(): String = (1L..4L).windowed(2) { "lambda" }
            fun value(transform: (List<Long>) -> String): String = (1L..4L).windowed(2, transform)
            """,
        ], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let windowed = ctx.interner.intern("windowed")
        var bindings = 0
        for (index, expression) in ast.arena.exprs.enumerated() {
            guard case let .memberCall(_, name, _, _, _) = expression, name == windowed else { continue }
            let id = ExprID(rawValue: Int32(index))
            let call = try #require(sema.bindings.callBinding(for: id))
            #expect(sema.symbols.isSourceBackedSymbol(call.chosenCallee))
            #expect(call.parameterMapping == [0: 0, 1: 1])
            #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
            bindings += 1
        }
        #expect(bindings == 2)
    }

}
