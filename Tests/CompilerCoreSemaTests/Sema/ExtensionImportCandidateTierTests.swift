@testable import CompilerCore
@testable import CompilerTestSupport
import Foundation
import Testing

@Suite
struct ExtensionImportCandidateTierTests {
    @Test
    func aliasesLeaveTheOriginalNameToTheVisibleWildcardCandidate() throws {
        let ctx = makeContextFromSources([
            """
            package left
            fun String.pick(): Int = 1
            private fun String.hidden(): Int = 2
            """,
            """
            package right
            fun String.pick(): Int = 3
            fun String.hidden(): Int = 4
            """,
            """
            package consumer
            import left.pick as chosen
            import right.*
            fun explicitAlias(): Int = "text".chosen()
            fun originalName(): Int = "text".pick()
            fun visibleName(): Int = "text".hidden()
            """,
        ], includeStdlib: false)
        try runSema(ctx)

        #expect(ctx.diagnostics.diagnostics.isEmpty)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for (callName, expected) in [
            ("chosen", "left.pick"), ("pick", "right.pick"), ("hidden", "right.hidden"),
        ] {
            let call = try #require(memberCallExprIDs(named: callName, in: ast, interner: ctx.interner).first)
            let binding = try #require(sema.bindings.callBinding(for: call))
            let declaration = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(declaration.fqName.map(ctx.interner.resolve).joined(separator: ".") == expected)
        }
    }

    @Test func shortNameRecoveryKeepsWildcardAndDoesNotLeakAliases() throws {
        let ctx = makeContextFromSource("""
        package consumer
        import left.pick as chosen
        import right.*
        fun host() {}
        """, includeStdlib: false)
        for file in ["left", "right", "kotlin.reflect.full"] {
            _ = ctx.sourceManager.addFile(path: "__bundled_\(file).kt", contents: Data("""
            package \(file)
            fun String.pick(): Int = 1
            """.utf8), origin: .bundledStdlib)
        }
        try runSema(ctx)
        try #require(!ctx.diagnostics.hasError)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let interner = ctx.interner
        let resolver = OverloadResolver()
        let flow = DataFlowAnalyzer()
        let consumer = try #require(ast.files.first { $0.packageFQName == [interner.intern("consumer")] })
        let driver = TypeCheckDriver(
            ast: ast, sema: sema, compilationContext: ctx, sourceManager: ctx.sourceManager,
            solver: ConstraintSolver(), resolver: resolver, dataFlow: flow, interner: interner,
            diagnostics: ctx.diagnostics
        )
        // Call the short-name recovery path with no populated lexical import scope.
        let deliberatelyEmptyScope = PackageScope(parent: nil, symbols: sema.symbols)
        let inference = TypeInferenceContext(
            ast: ast, sema: sema, resolver: resolver, dataFlow: flow, interner: interner, scope: deliberatelyEmptyScope,
            implicitReceiverType: nil, loopDepth: 0, loopLabelStack: [], lambdaLabelStack: [], exportBlockLocalsForExpr: nil,
            flowState: DataFlowState(), currentFileID: consumer.fileID, enclosingClassSymbol: nil,
            visibilityChecker: VisibilityChecker(symbols: sema.symbols, sourceManager: ctx.sourceManager, interner: interner),
            outerReceiverTypes: [], semaCacheContext: nil, useNewInference: false, useUnrestrictedBuilderInference: false,
            useProperTypeInferenceConstraintsProcessing: false, globalOptInMarkerNames: []
        )
        let members = driver.callChecker.collectExtensionCallCandidates(
            named: interner.intern("pick"),
            memberLookupType: sema.types.stringType, isSuperCall: false, supertypeSymbols: [], ctx: inference,
            locals: [:], sema: sema, interner: interner
        )
        #expect(members == [try #require(ctx.symbol("right.pick"))])
    }
}
