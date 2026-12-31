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

@Suite
struct NestedCallTypeContainmentLeanTests {

    @Test
    func nestedFactoryBindsTheTypeInferredFromTheEarlierArgument() throws {
        let context = try semaContext(from: """
        class Box<T>(val value: T)
        fun <T> makeBox(): Box<T> = Box("factory" as T)
        fun <T> consume(first: Box<T>, second: Box<T>): T = second.value
        fun inferred() {
            val result = consume(Box("first"), makeBox())
        }
        """, includeStdlib: false)
        let sema = try #require(context.sema)
        let ast = try #require(context.ast)
        let factory = try #require(nameRefCallExprID(named: "makeBox", in: ast, interner: context.interner))
        let outer = try #require(nameRefCallExprID(named: "consume", in: ast, interner: context.interner))
        #expect(sema.bindings.callBinding(for: factory)?.substitutedTypeArguments == [sema.types.stringType])
        #expect(sema.bindings.exprType(for: outer) == sema.types.stringType)
    }
}

@Suite struct ReceiverConstraintFeasibilityLeanTests {

    @Test(arguments: ["", "?"])
    func genericReceiversUseAllBoundsDuringLambdaContextualTyping(nullable: String) throws {
        let ctx = try semaContext(from: """
        interface Common
        interface SelfBound<T>
        interface Other
        class Good : Common, SelfBound<Good>
        class Alternate : Common, Other
        class TextInput(val text: String)
        class CountInput(val count: Int)

        fun <T> T\(nullable).selectWithBounds(block: (TextInput) -> String): String
            where T : Common, T : SelfBound<T> = block(TextInput("ok"))
        fun <T> T\(nullable).selectWithBounds(block: (CountInput) -> Int): Int
            where T : Common, T : Other = block(CountInput(1))

        fun useGood(receiver: Good\(nullable)) {
            val result = receiver.selectWithBounds { it.text }
        }
        fun useAlternate(receiver: Alternate\(nullable)) {
            val result = receiver.selectWithBounds { it.count }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(named: "selectWithBounds", in: ast, interner: ctx.interner)
        #expect(calls.count == 2)
        let returnTypes = try calls.map { call in
            let binding = try #require(sema.bindings.callBinding(for: call))
            return try #require(sema.symbols.functionSignature(for: binding.chosenCallee)).returnType
        }
        #expect(Set(returnTypes) == [sema.types.stringType, sema.types.intType])
    }

    @Test func structuralReceiversUseFunctionSubtypingDuringLambdaContextualTyping() throws {
        let ctx = try semaContext(from: """
        class TextInput(val text: String)
        class CountInput(val count: Int)

        fun (() -> String).selectWithFunction(block: (TextInput) -> String): String = block(TextInput(this()))
        fun (() -> Int).selectWithFunction(block: (CountInput) -> Int): Int = block(CountInput(this()))

        fun useString(receiver: () -> String) {
            val result = receiver.selectWithFunction { it.text }
        }
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(named: "selectWithFunction", in: ast, interner: ctx.interner).first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        #expect(signature.returnType == sema.types.stringType)
    }
}

@Suite
struct GenericConstructorLambdaResultInferenceTests {
    @Test
    func infersGenericConstructorResultFromGeneratedTupleLambdaReturns() throws {
        let ctx = try makeTestContext(Self.generatedSources)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test
    func rejectsAnInputOnlyConstructorTypeParameterWithoutEvidence() throws {
        let ctx = try makeTestContext([
            """
            package kuu2318.uninferred
            class Holder<T>(val action: (T) -> Unit)
            fun sample() { val holder = Holder { value -> Unit } }
            """,
        ], expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)])
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" })
    }

    private static let generatedSources = [generatedSource(arity: 3)]

    private static func generatedSource(arity: Int) -> String {
        let typeParameters = (0..<arity).map { "T\($0)" }
        let tuple2Parameters = Array(typeParameters.prefix(2))
        let tupleArguments = typeParameters.joined(separator: ", ")
        let tupleProperties = typeParameters.enumerated().map { index, type in
            "val value\(index): \(type)"
        }.joined(separator: ", ")
        let reifiedParameters = typeParameters.map { "reified \($0)" }.joined(separator: ", ")
        let casts = typeParameters.enumerated().map { index, type in
            "it[\(index)] as \(type)"
        }.joined(separator: ", ")
        let lastTypeParameter = typeParameters[arity - 1]

        return """
        package kuu2318.arity\(arity)

        data class Tuple2<\(tuple2Parameters.joined(separator: ", "))>(\(tuple2Parameters.enumerated().map { "val value\($0.offset): \($0.element)" }.joined(separator: ", ")))
        data class Tuple\(arity)<\(tupleArguments)>(\(tupleProperties))
        interface Parser<T>
        interface Items<T> {
            operator fun <U> plus(element: U): Items<T>
            operator fun get(index: Int): T
        }
        class AndCombinator<out R>(
            val consumersImpl: Items<Any?>,
            val transform: (Items<Any?>) -> R
        )

        inline fun <\(reifiedParameters)>
            AndCombinator<Tuple2<\(tuple2Parameters.joined(separator: ", "))>>.and\(arity)(p\(arity): Parser<\(lastTypeParameter)>) =
            AndCombinator(consumersImpl + p\(arity), {
                Tuple\(arity)(\(casts))
            })
        """
    }

    private func makeTestContext(
        _ sources: [String],
        expecting: [ExpectedDiagnostic] = []
    ) throws -> CompilationContext {
        return try semaContext(from: sources + ["package kotlin\nobject Unit"], expecting: expecting, includeStdlib: false)
    }
}
