@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

@Suite
struct CollectionLexicalZeroParameterTests {
    enum Scenario: CaseIterable {
        case packageOverride, explicitImport, localOverride, safeCall
    }

    @Test(arguments: Scenario.allCases)
    func applicableDeclarationOwnsReceiverOnlyCall(_ scenario: Scenario) throws {
        let specificImport = scenario == .explicitImport ? "import foreign.requireNoNulls" : ""
        let nullable = scenario == .safeCall ? "?" : ""
        let localExtension = scenario == .localOverride
            ? "fun Collection<Int?>.requireNoNulls(): String = \"local\"" : ""
        let ctx = try semaContext(from: [
            """
            package foreign
            fun Collection<Int?>.requireNoNulls(): String = "imported"
            """,
            """
            package witness
            \(specificImport)
            private fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>\(nullable)): String\(nullable) {
                \(localExtension)
                return values\(nullable).requireNoNulls()
            }
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            switch expression {
            case let .memberCall(_, name, _, _, _), let .safeMemberCall(_, name, _, _, _):
                guard name == ctx.interner.intern("requireNoNulls") else { return nil }
                return ExprID(rawValue: Int32(index))
            default:
                return nil
            }
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        switch scenario {
        case .packageOverride, .safeCall:
            #expect(callee.fqName == ["witness", "requireNoNulls"].map(ctx.interner.intern))
        case .explicitImport:
            #expect(callee.fqName == ["foreign", "requireNoNulls"].map(ctx.interner.intern))
        case .localOverride:
            #expect(callee.flags.contains(.localFunction))
        }
    }

    @Test(arguments: [
        "marker: String = \"default\"",
        "vararg markers: String",
    ])
    func emptyCallUsesAnApplicableDeclarationWithOmittableParameters(_ parameters: String) throws {
        let ctx = try semaContext(from: [
            "package imported; fun Collection<Int?>.requireNoNulls(\(parameters)): String = \"imported\"",
            """
            package witness
            import imported.requireNoNulls
            private fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>): String = values.requireNoNulls()
            """,
        ], includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(ast.arena.exprs.enumerated().compactMap { index, expression -> ExprID? in
            guard case let .memberCall(_, name, _, args, _) = expression,
                  name == ctx.interner.intern("requireNoNulls"), args.isEmpty
            else { return nil }
            return ExprID(rawValue: Int32(index))
        }.first)
        let binding = try #require(sema.bindings.callBinding(for: call))
        let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(callee.fqName == ["imported", "requireNoNulls"].map(ctx.interner.intern))
        #expect(binding.parameterMapping.isEmpty)
    }

    @Test
    func competingExplicitImportsDoNotChoosePackageOrBootstrap() throws {
        _ = try semaContext(from: [
            "package first; fun Collection<Int?>.requireNoNulls(): String = \"first\"",
            "package second; fun Collection<Int?>.requireNoNulls(): String = \"second\"",
            """
            package witness
            import first.requireNoNulls
            import second.requireNoNulls
            fun Collection<Int?>.requireNoNulls(): String = "package"
            fun use(values: Collection<Int?>): String = values.requireNoNulls()
            """,
        ], expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

#if canImport(Testing)
@Suite
struct CollectionDeclarationPrecedenceTests {
    enum Scenario: CaseIterable {
        case visibleDeclaration, emptyTier, bootstrapStub, importedCallable, trailingTransform, unlistedName, retiredNominalListMember

        var callName: String {
            switch self {
            case .visibleDeclaration, .emptyTier, .bootstrapStub, .importedCallable: "take"
            case .trailingTransform: "chunked"
            case .unlistedName: "custom"
            case .retiredNominalListMember: "subList"
            }
        }

        var fixture: String {
            if self == .retiredNominalListMember {
                return """
                fun List<Int>.subList(fromIndex: Int, toIndex: Int): Int = fromIndex
                fun read(xs: List<Int>): Int = xs.subList(0, 1)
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
        ) == ordinaryPrecedence)
        if scenario == .retiredNominalListMember {
            // subList is no longer admitted by the compatibility predicate.
            // The visible lexical declaration must still own the ordinary call.
            let binding = try #require(sema.bindings.callBinding(for: call))
            #expect(binding.chosenCallee == declaration)
            #expect(binding.parameterMapping == [0: 0, 1: 1])
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        }
    }

    @Test
    func retiredSubListCompatibilityRequiresAnActualDeclaration() throws {
        _ = try semaContext(from: """
        fun direct(xs: List<Int>) = xs.subList(0, 1)
        fun safe(xs: List<Int>?) = xs?.subList(0, 1)
        """, expecting: [.error("KSWIFTK-SEMA-0024", containing: "subList", count: 2)],
            includeStdlib: false)
    }

    @Test(arguments: [
        "listOf(1,2).sum(1)", "listOf(1,2).sum(1,2)",
        "listOf(1,2).average(1)", "listOf(1,2).average(1,2)",
        "listOf(1,2).sum { it }", "listOf(1,2).average { it }",
    ])
    func listNumericAggregatesRejectValueArguments(call: String) throws {
        _ = try semaContext(from: "fun invalid() = \(call)",
            expecting: [.error(atLeast: true)], includeStdlib: true)
    }

    @Test func listNumericAggregateLexicalOverloadsRemainAvailable() throws {
        let ctx = try semaContext(from: """
        package probe
        fun List<Int>.sum(a: Int): String = "sum:" + a
        fun List<Int>.average(a: Int, b: Int): String = "avg:" + (a+b)
        fun List<Int>.sum(f: (Int)->Int): String = "lambda:" + f(2)
        fun ownSum(): String = listOf(1,2).sum(3)
        fun ownAverage(): String = listOf(1,2).average(2,3)
        fun ownLambda(): String = listOf(1,2).sum { it*2 }
        fun standardSum(): Int = listOf(1,2).sum()
        fun standardAverage(): Double = listOf(1,2).average()
        fun Sequence<Int>.sum(f: (Int)->Int): String = "sum:" + f(2)
        fun Sequence<Int>.average(f: (Int)->Int): String = "avg:" + f(2)
        fun ownSequenceSum(values: Sequence<Int>): String = values.sum { it*2 }
        fun ownSequenceAverage(values: Sequence<Int>): String = values.average { it*2 }
        fun standardSequenceSum(values: Sequence<Int>): Int = values.sum()
        fun standardSequenceAverage(values: Sequence<Int>): Double = values.average()
        fun badSequenceSum(badValues: Sequence<Int>) = badValues.sum(1)
        fun badSequenceAverage(badValues: Sequence<Int>) = badValues.average(1)
        fun Sequence<Int>.sumOf(marker: Int, selector: (Int)->Int): String = "sumOf:" + selector(marker)
        fun ownSequenceSumOf(values: Sequence<Int>): String = values.sumOf(2) { it*2 }
        fun standardSequenceSumOf(values: Sequence<Int>): Int = values.sumOf { it*2 }
        fun badSequenceSumOfEmpty(badValues: Sequence<Int>) = badValues.sumOf()
        fun badSequenceSumOfMany(badValues: Sequence<Int>) = badValues.sumOf(1, 2)
        fun Sequence<Int>.sumOf(marker: Int): String = marker.toString()
        fun ownScalarSequenceSumOf(scalarValues: Sequence<Int>): String = scalarValues.sumOf(7)
        fun standardNamedSequenceSumOf(values: Sequence<Int>, selector: (Int) -> Int): Int = values.sumOf(selector)
        fun badScalarSequenceSumOf(badValues: Sequence<Int>) = badValues.sumOf(true)
        fun Sequence<Int>.sumOf(operation: (Int, Int) -> Int): String = operation(1, 2).toString()
        fun namedSequenceSumOf(namedValues: Sequence<Int>, operation: (Int, Int) -> Int): String = namedValues.sumOf(operation)
        fun badNamedSequenceSumOf(badValues: Sequence<Int>, operation: () -> Int) = badValues.sumOf(operation)
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var targets: [String] = []
        var invalidRanges: [SourceRange] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .memberCall(receiver, name, _, arguments, range) = ast.arena.expr(id),
                  ctx.sourceManager.origin(of: range.start.file) == .user,
                  ["sum", "average", "sumOf"].contains(ctx.interner.resolve(name))
            else { continue }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "badValues" {
                invalidRanges.append(range)
                #expect(sema.bindings.callBinding(for: id) == nil)
                let expectedCode = ctx.interner.resolve(name) != "sumOf" || arguments.count == 2
                    ? "KSWIFTK-SEMA-0473" : "KSWIFTK-SEMA-0480"
                #expect(ctx.errorDiagnostics.contains { error in
                    error.code == expectedCode
                        && error.primaryRange.map { range.contains(SourceRange(start: $0.start, end: $0.start)) } == true
                })
                continue
            }
            let binding = try #require(sema.bindings.callBinding(for: id))
            let symbol = try #require(sema.symbols.symbol(binding.chosenCallee))
            targets.append(symbol.fqName.map(ctx.interner.resolve).joined(separator: "."))
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ["scalarValues", "namedValues"].contains(ctx.interner.resolve(receiverName)) {
                #expect(binding.parameterMapping == [0: 0])
                #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["probe", "sumOf"])
                let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
                let receiverType = try #require(signature.receiverType)
                guard case let .classType(classType) = sema.types.kind(of: receiverType) else {
                    Issue.record("Expected nominal Sequence receiver")
                    continue
                }
                let owner = try #require(sema.symbols.symbol(classType.classSymbol))
                #expect(owner.fqName.map(ctx.interner.resolve) == ["kotlin", "sequences", "Sequence"])
            }
            if case let .nameRef(receiverName, _) = ast.arena.expr(receiver),
               ctx.interner.resolve(receiverName) == "values", !arguments.isEmpty {
                if ctx.interner.resolve(name) == "sumOf" {
                    if arguments.count == 1 {
                        #expect(binding.parameterMapping == [0: 0])
                        #expect(sema.bindings.exprType(for: id) == sema.types.intType)
                    } else {
                        #expect(binding.parameterMapping == [0: 0, 1: 1])
                        #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                    }
                } else {
                    #expect(binding.parameterMapping == [0: 0])
                    #expect(sema.bindings.exprType(for: id) == sema.types.stringType)
                }
            }
        }
        #expect(invalidRanges.count == 6)
        #expect(ctx.errorDiagnostics.allSatisfy { error in
            guard let range = error.primaryRange else { return false }
            return invalidRanges.contains { $0.contains(SourceRange(start: range.start, end: range.start)) }
        })
        #expect(targets.sorted() == [
            "kotlin.collections.average", "kotlin.collections.sum",
            "kotlin.sequences.average", "kotlin.sequences.sum", "kotlin.sequences.sumOf", "kotlin.sequences.sumOf",
            "probe.average", "probe.average", "probe.sum", "probe.sum", "probe.sum", "probe.sumOf", "probe.sumOf", "probe.sumOf",
        ])
    }
}
#endif
