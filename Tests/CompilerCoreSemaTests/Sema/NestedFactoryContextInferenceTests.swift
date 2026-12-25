@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CovariantFactoryCallbackInferenceTests {
    private static let factories = """
        class Holder<out T>(val value: T)
        class Invariant<T>(val value: T)

        fun <T : Any> make(seed: T, next: (T) -> T?): Holder<T> =
            Holder(next(seed) ?: seed)
        fun make(seed: Int, offset: Int): Holder<Int> = Holder(seed + offset)
        fun <T : Any> fixed(seed: T, next: (T) -> T?): Invariant<T> =
            Invariant(next(seed) ?: seed)
        fun <T : Any> nullable(seed: T?, next: (T) -> T?): Holder<T?> = Holder(seed)
        """

    @Test
    func covariantResultDoesNotWidenCallbackInput() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun body(seed: Int) {
                val literal: Holder<Any> = make(1) { it + 1 }
                val local: Holder<Any> = make(seed) { it + 1 }
                val longLiteral: Holder<Any> = make(1L) { it + 1 }
                val number: Holder<Number> = make(1) { it + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func incompatibleProducerOverloadDoesNotWidenSeededCallback() throws {
        _ = try semaContext(from: """
            class Holder<out T>(val value: T)

            fun <T : Any> build(seed: T?, next: (T) -> T?): Holder<T> =
                Holder(next(seed!!) ?: seed)
            fun <T : Any> build(seedFunction: () -> T?, next: (T) -> T?): Holder<T> =
                build(seedFunction(), next)

            fun body(seed: Int) {
                val literal: Holder<Any> = build(1) { it + 1 }
                val local: Holder<Any> = build(seed) { it + 1 }
                val long: Holder<Any> = build(1L) { it + 1 }
                val explicit: Holder<Any> = build<Int>(1) { it + 1 }
                val contextual: Holder<Long> = build(1) { it + 1 }
                val producer: Holder<Int> = build(seedFunction = { 1 }) { it + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func contextualResultStillInformsOtherArguments() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun body(nullableSeed: Int?) {
                val invariant: Invariant<Any> = fixed(1) { value: Any -> value }
                val contextualLong: Holder<Long> = make(1) { it + 1 }
                val explicitLong: Holder<Any> = make<Long>(1) { it + 1 }
                val otherOverload: Holder<Any> = make(1, 2)
                val nullableResult: Holder<Int?> = nullable(nullableSeed) { it + 1 }
                val nullSeed: Holder<Int?> = nullable(null) { value: Int -> value + 1 }
            }
            """, includeStdlib: false)
    }

    @Test
    func incompatibleExpectedResultStillReportsError() throws {
        _ = try semaContext(from: """
            \(Self.factories)

            fun impossible(): Holder<String> = make(1) { it + 1 }
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
    }
}

#if canImport(Testing)
@Suite
struct NestedCandidateContextTests {
    @Test
    func explicitCandidateArgumentSuppliesContextToNestedGenericLambda() throws {
        let context = makeContextFromSource("""
        fun <T> transform(value: T, f: (T) -> T): T = f(value)
        fun <T> consume(value: T): T = value
        fun read() { transform("value") { it } }
        """, includeStdlib: false)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let nested = try #require(nameRefCallExprID(named: "transform", in: ast, interner: context.interner))
        let chosen = try #require(context.symbol("consume"))
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: context.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: context.interner, diagnostics: context.diagnostics
        )
        let scope = PackageScope(parent: nil, symbols: sema.symbols)
        scope.insert(try #require(context.symbol("transform")))
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: flow,
            interner: context.interner, scope: scope,
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [],
            exportBlockLocalsForExpr: nil, flowState: DataFlowState(),
            currentFileID: try #require(ast.files.first?.fileID), enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, interner: context.interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false,
            useUnrestrictedBuilderInference: false, useProperTypeInferenceConstraintsProcessing: false,
            globalOptInMarkerNames: []
        )
        let range = try #require(ast.arena.exprRange(nested))
        let result = try #require(driver.callChecker.candidateSpecificNestedCallArgumentTypes(
            candidates: [chosen], args: [CallArgument(label: nil, expr: nested)],
            originalArgumentTypes: [sema.types.errorType], originalExpectedTypeOverrides: [:],
            explicitTypeArgs: [sema.types.stringType], implicitReceiverType: nil,
            callRange: range, lambdaLiteralIndices: [], ctx: inference, locals: LocalBindings()
        ))
        #expect(result.expectedTypesByCandidate[chosen] == [0: sema.types.stringType])
        #expect(result.argumentTypesByCandidate[chosen] == [0: sema.types.stringType])
        #expect(result.inapplicableCandidates.isEmpty)
    }
}
#endif
