#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct ContextualLambdaInputTests {
    enum Evidence: CaseIterable {
        case contextual, explicit, upperBoundConflict, nullableResult, droppedResult
        case sibling, receiver, annotation, overloaded
    }

    @Test(arguments: Evidence.allCases)
    func candidateResultTypesOnlyUnconstrainedLambdaInput(evidence: Evidence) throws {
        let baselineDecl = "fun <T> transform(f: (T) -> T): T = \"value\" as T"
        let declarations: String = switch evidence {
        case .upperBoundConflict:
            "fun <T : Int> transform(f: (T) -> T): T = 1 as T"
        case .sibling:
            "fun <T> transform(value: T, f: (T) -> T): T = f(value)"
        case .receiver:
            """
            class Box<T>(val value: T)
            fun <T> Box<T>.transform(f: (T) -> T): T = f(value)
            """
        case .overloaded:
            baselineDecl + "\nfun transform(f: (Int) -> Int, extra: Boolean = true): Int = f(1)"
        default:
            baselineDecl
        }
        let invocation: String = switch evidence {
        case .explicit: "transform<Int> { it }"
        case .sibling: "transform(1) { it }"
        case .receiver: "Box(1).transform { it }"
        case .annotation: "transform { x: Int -> x }"
        default: "transform { it }"
        }
        // Keep the detached overload trial independent of any first-pass
        // ambiguity in the source call.
        let context = makeContextFromSource(
            "\(declarations)\nfun read() { \(invocation) }", includeStdlib: false
        )
        try runSema(context)
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern("transform")
        let candidates = sema.symbols.lookupAll(fqName: [name])
        #expect(candidates.count == (evidence == .overloaded ? 2 : 1))
        let nested = try #require(firstExprID(in: ast) { _, expression in
            switch expression {
            case let .memberCall(_, callee, _, _, _): return callee == name
            case let .call(callee, _, _, _):
                if case let .nameRef(calleeName, _) = ast.arena.expr(callee) { return calleeName == name }
                return false
            default: return false
            }
        })
        let args: [CallArgument]
        let receiverType: TypeID?
        switch ast.arena.expr(nested) {
        case let .call(_, _, callArgs, _):
            args = callArgs
            receiverType = nil
        case let .memberCall(receiver, _, _, callArgs, _):
            args = callArgs
            receiverType = sema.bindings.exprType(for: receiver)
        default: Issue.record("Expected transform call"); return
        }
        let range = try #require(ast.arena.exprRange(nested))
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: context.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: context.interner, diagnostics: context.diagnostics
        )
        let scope = PackageScope(parent: nil, symbols: sema.symbols)
        for candidate in candidates { scope.insert(candidate) }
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
        func prepare(_ result: TypeID?) -> [TypeID] {
            var locals: LocalBindings = [:]
            return driver.callChecker.prepareCallArguments(
                args: args, callRange: range, candidates: candidates,
                contextualCallResultType: result,
                explicitTypeArgs: evidence == .explicit ? [sema.types.intType] : [],
                receiverType: receiverType, ctx: inference, locals: &locals
            ).argTypes
        }
        let resultType: TypeID = switch evidence {
        case .nullableResult: sema.types.makeNullable(sema.types.stringType)
        case .droppedResult: sema.types.unitType
        default: sema.types.stringType
        }
        if evidence != .contextual {
            let withoutResult = prepare(nil)
            #expect(prepare(resultType) == withoutResult)
            return
        }
        let chosen = try #require(candidates.first)
        let lambdaType = try #require(prepare(resultType).first)
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected contextual lambda type"); return
        }
        #expect(function.params == [sema.types.stringType])
        #expect(function.returnType == sema.types.stringType)
        let resolved = resolver.resolveCall(
            candidates: [chosen],
            call: CallExpr(
                range: range, calleeName: context.interner.intern("transform"),
                args: [CallArg(type: lambdaType)]
            ),
            expectedType: sema.types.stringType, ctx: sema
        )
        #expect(resolved.chosenCallee == chosen)
        #expect(resolved.diagnostic == nil)
        #expect(Array(resolved.substitutedTypeArguments.values) == [sema.types.stringType])
    }

    @Test
    func nestedExpectedResultInfersLambdaInputAndResult() throws {
        let context = makeContextFromSource("""
        fun <T> transform(f: (T) -> T): T = "value" as T
        fun <T> consume(value: T): T = value
        fun read(): String = consume<String>(transform { it })
        """, includeStdlib: false)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let nested = try #require(nameRefCallExprID(named: "transform", in: ast, interner: context.interner))
        #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
        #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
    }
}
#endif
