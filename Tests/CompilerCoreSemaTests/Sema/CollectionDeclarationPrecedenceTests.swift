#if canImport(Testing)
@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionDeclarationPrecedenceTests {
    enum Scenario: CaseIterable {
        case visibleDeclaration, emptyTier, bootstrapStub, importedCallable, trailingTransform, unlistedName, nominalListOnly

        var callName: String {
            switch self {
            case .visibleDeclaration, .emptyTier, .bootstrapStub, .importedCallable: "take"
            case .trailingTransform: "chunked"
            case .unlistedName: "custom"
            case .nominalListOnly: "subList"
            }
        }

        var fixture: String {
            if self == .nominalListOnly {
                return """
                fun List<Int>.subList(fromIndex: Int, toIndex: Int): Int = fromIndex
                fun read(xs: List<Int>) { xs.subList(0, 1) }
                """
            }
            let declaration = self == .trailingTransform
                ? "fun Bag.chunked(count: Int, transform: (Int) -> Int): Int = transform(count)"
                : "fun Bag.\(callName)(count: Int): Int = count"
            let invocation = self == .trailingTransform ? "chunked(1) { it }" : "\(callName)(1)"
            return "class Bag\n\(declaration)\nfun read(bag: Bag) { bag.\(invocation) }"
        }
    }

    @Test(arguments: Scenario.allCases)
    func onlyVisibleMigratedDeclarationsSuppressLegacyRecovery(scenario: Scenario) throws {
        let context = makeContextFromSource(scenario.fixture, includeStdlib: false)
        try runSema(context)
        try #require(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.errorDiagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let name = context.interner.intern(scenario.callName)
        let call = try #require(firstExprID(in: ast) { _, expression in
            if case let .memberCall(_, callee, _, _, _) = expression { return callee == name }
            return false
        })
        guard case let .memberCall(receiver, _, _, args, _) = ast.arena.expr(call) else {
            Issue.record("Expected ordinary member call")
            return
        }
        let type = try #require(sema.bindings.exprType(for: receiver))
        let range = try #require(ast.arena.exprRange(call))
        let declaration = try #require(context.symbol(scenario.callName))
        #expect(sema.symbols.isSourceBackedSymbol(declaration))
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, sourceManager: context.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow,
            interner: context.interner, diagnostics: context.diagnostics
        )
        let scope = PackageScope(parent: nil, symbols: sema.symbols)
        scope.insert(declaration)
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
        let request = CallTypeChecker.MemberCallInferenceRequest(
            id: call, receiverID: receiver, calleeName: name, args: args,
            range: range, ctx: inference, expectedType: nil, explicitTypeArgs: [], safeCall: false
        )
        let candidates: [SymbolID]
        switch scenario {
        case .emptyTier:
            candidates = []
        case .bootstrapStub, .importedCallable:
            // Check the existing declaration-classification boundary without
            // opening or rebuilding a bundled artifact.
            let flags: SymbolFlags = scenario == .importedCallable
                ? [.synthetic, .importedLibrary] : [.synthetic]
            candidates = [sema.symbols.define(
                kind: .function, name: name, fqName: [context.interner.intern("fixture"), name],
                declSite: nil, visibility: .public, flags: flags
            )]
        default:
            candidates = [declaration]
        }
        let ordinaryPrecedence = scenario == .visibleDeclaration || scenario == .importedCallable
        #expect(driver.callChecker.collectionDeclarationPrecedesFallback(
            candidates: candidates, request: request, lookupReceiverType: type, memberLookupType: type
        ) == ordinaryPrecedence)
        #expect(driver.callChecker.collectionDeclarationPrecedesFallback(
            candidates: candidates, request: request, lookupReceiverType: type, memberLookupType: type,
            includesNominalListMembers: true
        ) == (ordinaryPrecedence || scenario == .nominalListOnly))
    }
}
#endif
