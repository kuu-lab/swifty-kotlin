#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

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
