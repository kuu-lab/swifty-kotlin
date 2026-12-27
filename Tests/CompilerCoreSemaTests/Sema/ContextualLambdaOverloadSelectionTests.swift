@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

struct OrdinarySAMLambdaPriorityTests {
    @Test
    func directFunctionOverloadWinsOverSamAdaptation() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        fun pick(body: Action): String = "sam"
        fun pick(body: (Int) -> Int): Int = body(1)
        fun check(): Int = pick { it + 1 }
        """, includeStdlib: false)
    }

    @Test
    func directExtensionOverloadWinsOverSamAdaptation() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        class Receiver
        fun Receiver.pick(body: Action): String = "sam"
        fun Receiver.pick(body: (Int) -> Int): Int = body(1)
        fun Receiver.checkImplicit(): Int = pick { it + 1 }
        fun checkExplicit(receiver: Receiver): Int = receiver.pick { it + 1 }
        """, includeStdlib: false)
    }
}

extension OrdinarySAMLambdaPriorityTests {
    @Test
    func applicableMemberWithSamWinsOverDirectExtension() throws {
        _ = try semaContext(from: """
        fun interface Action { fun call(value: Int): Int }
        class Receiver {
            fun pick(body: Action): String = "member"
            fun checkImplicit(): String = pick { it + 1 }
        }
        fun Receiver.pick(body: (Int) -> Int): Int = body(1)
        fun checkExplicit(receiver: Receiver): String = receiver.pick { it + 1 }
        """, includeStdlib: false)
    }
}

@Suite
struct BoundedExtensionLambdaResolutionTests {
    @Test
    func selectsNarrowerImportedExtensionWithInputOnlyLambda() throws {
        let context = try semaContext(from: ["""
        package extensionapi

        interface Parent
        interface Child : Parent
        class Concrete : Child

        @JvmName("renderParent")
        fun <T : Parent?, R> T.render(block: (T) -> R): String = "parent"

        @JvmName("renderChild")
        fun <T : Child?, R> T.render(block: (T) -> R): String = "child"
        """, """
        package client

        import extensionapi.Concrete
        import extensionapi.Parent
        import extensionapi.render

        fun direct(value: Concrete): String = value.render { it }
        fun nullable(value: Concrete?): String = value.render { it }
        fun explicit(value: Concrete): String = value.render<Concrete, Concrete> { it }
        fun broad(value: Parent): String = value.render { it }
        """], includeStdlib: false)
        let sema = try #require(context.sema)
        let interner = context.interner
        let rendered = sema.bindings.callBindings.values.compactMap { binding -> SymbolID? in
            guard sema.symbols.symbol(binding.chosenCallee)?.name == interner.intern("render") else { return nil }
            return binding.chosenCallee
        }
        #expect(rendered.count == 4)
        var counts: [String: Int] = [:]
        for selected in rendered {
            let signature = try #require(sema.symbols.functionSignature(for: selected))
            let parameter = try #require(signature.typeParameterSymbols.first)
            let bound = try #require(sema.symbols.typeParameterUpperBounds(for: parameter).first)
            guard case let .classType(receiver) = sema.types.kind(of: bound) else {
                Issue.record("Expected a nominal upper bound")
                continue
            }
            let symbol = try #require(sema.symbols.symbol(receiver.classSymbol))
            counts[interner.resolve(symbol.name), default: 0] += 1
        }
        #expect(counts == ["Child": 3, "Parent": 1])
    }

    @Test
    func unrelatedReceiverBoundsRemainAmbiguous() throws {
        _ = try semaContext(from: """
        interface West
        interface East
        class Both : West, East

        @JvmName("renderWest")
        fun <T : West?, R> T.render(block: (T) -> R): String = "west"

        @JvmName("renderEast")
        fun <T : East?, R> T.render(block: (T) -> R): String = "east"

        fun ambiguous(value: Both): String = value.render { it }
        """, expecting: [.error("KSWIFTK-SEMA-0003")], includeStdlib: false)
    }
}

#if canImport(Testing)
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
        fun <T> combine(first: (T) -> T, second: (Int) -> String, seed: T): T = first(seed)
        fun mixed(): String = combine(
            second = { val copy: Int = it; "text" },
            seed = "seed",
            first = { val copy: String = it; copy }
        )
        """, includeStdlib: false)
        try runSema(context)
        #expect(!context.diagnostics.hasError, "Unexpected diagnostics: \(context.diagnostics.diagnostics)")
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let nested = try #require(nameRefCallExprID(named: "transform", in: ast, interner: context.interner))
        #expect(sema.bindings.exprType(for: nested) == sema.types.stringType)
        #expect(sema.bindings.callBinding(for: nested)?.substitutedTypeArguments == [sema.types.stringType])
        let mixed = try #require(nameRefCallExprID(named: "combine", in: ast, interner: context.interner))
        let binding = try #require(sema.bindings.callBinding(for: mixed))
        #expect(binding.substitutedTypeArguments == [sema.types.stringType])
        #expect(binding.parameterMapping == [0: 1, 1: 2, 2: 0])
        guard case let .call(_, _, arguments, _) = ast.arena.expr(mixed) else {
            Issue.record("Expected combine call")
            return
        }
        try #require(arguments.count == 3)
        let firstType = try #require(sema.bindings.exprType(for: arguments[2].expr))
        let secondType = try #require(sema.bindings.exprType(for: arguments[0].expr))
        guard case let .functionType(first) = sema.types.kind(of: firstType),
              case let .functionType(second) = sema.types.kind(of: secondType) else {
            Issue.record("Expected two inferred lambda types")
            return
        }
        #expect(first.params == [sema.types.stringType])
        #expect(first.returnType == sema.types.stringType)
        #expect(second.params == [sema.types.intType])
        #expect(second.returnType == sema.types.stringType)
    }
}
#endif
