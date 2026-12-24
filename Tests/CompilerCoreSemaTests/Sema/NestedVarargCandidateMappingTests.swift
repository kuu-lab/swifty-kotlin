#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct NestedVarargCandidateMappingTests {
    enum SelectedRecheck: CaseIterable {
        case success
        case repeatsError
        case emitsDifferentError
    }

    @Test(arguments: SelectedRecheck.allCases)
    func positionalNestedCallMapsAndOnlySelectedSuccessClearsItsError(recheck: SelectedRecheck) throws {
        let context = makeContextFromSource("""
        fun value(): String = "value"
        class Receiver {
            fun consume(vararg keys: Int, value: String, suffix: Boolean = false): String = value
        }
        fun read(keys: IntArray, receiver: Receiver?): String? =
            receiver?.consume(keys = keys, value())
        """, includeStdlib: false)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let outer = try #require(firstExprID(in: ast) { _, expr in
            if case .safeMemberCall = expr { return true }
            return false
        })
        guard case let .safeMemberCall(_, _, _, args, _) = ast.arena.expr(outer) else {
            Issue.record("Expected safe call"); return
        }
        let selected = try #require(sema.bindings.callBinding(for: outer))
        let chosen = selected.chosenCallee
        #expect(selected.parameterMapping == [0: 0, 1: 1])
        #expect(sema.bindings.exprType(for: outer) == sema.types.makeNullable(sema.types.stringType))
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: context.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: context.interner, diagnostics: context.diagnostics
        )
        let scope = PackageScope(parent: nil, symbols: sema.symbols)
        scope.insert(try #require(context.symbol("value")))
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
        let keyArrayType = try #require(sema.bindings.exprType(for: args[0].expr))
        let range = try #require(ast.arena.exprRange(outer))
        let argumentRange = try #require(ast.arena.exprRange(args[1].expr))
        let firstPass = Diagnostic(
            severity: .error, code: "KSWIFTK-SEMA-INFER", message: "First-pass inference failed",
            primaryRange: argumentRange, secondaryRanges: []
        )
        let duringCommit = Diagnostic(
            severity: .error, code: "KSWIFTK-TYPE-0001", message: "Selected argument constraint failed",
            primaryRange: argumentRange, secondaryRanges: []
        )
        let unaffected = Diagnostic(
            severity: .error, code: "KSWIFTK-TYPE-0001", message: "Outside nested argument",
            primaryRange: range, secondaryRanges: []
        )
        sema.diagnostics.emit(firstPass)
        sema.diagnostics.emit(unaffected)
        let probe = driver.callChecker.candidateSpecificNestedCallArgumentTypes(
            candidates: [chosen], args: args,
            originalArgumentTypes: [keyArrayType, sema.types.errorType],
            originalExpectedTypeOverrides: [1: sema.types.intType],
            explicitTypeArgs: [], implicitReceiverType: nil,
            callRange: range,
            lambdaLiteralIndices: [], ctx: inference, locals: LocalBindings()
        )
        let result = try #require(probe)
        #expect(result.expectedTypesByCandidate[chosen] == [1: sema.types.stringType])
        #expect(result.argumentTypesByCandidate[chosen] == [1: sema.types.stringType])
        #expect(result.inapplicableCandidates.isEmpty)
        #expect(sema.diagnostics.diagnostics.contains(firstPass), "A viable probe must not clear live diagnostics")

        driver.callChecker.recheckSelectedNestedArgumentDiagnostics(in: argumentRange, sema: sema) {
            switch recheck {
            case .success: break
            case .repeatsError: sema.diagnostics.emit(firstPass)
            case .emitsDifferentError: sema.diagnostics.emit(duringCommit)
            }
            return sema.types.stringType
        }
        #expect(sema.diagnostics.diagnostics.contains(unaffected))
        #expect(sema.diagnostics.diagnostics.contains(firstPass) == (recheck != .success))
        #expect(sema.diagnostics.diagnostics.contains(duringCommit) == (recheck == .emitsDifferentError))
    }
}
#endif
