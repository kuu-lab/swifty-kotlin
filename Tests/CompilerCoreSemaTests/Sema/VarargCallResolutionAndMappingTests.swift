@testable import CompilerCore
@testable import CompilerTestSupport
import TestStdlibCache
import Testing

@Suite
struct BottomVarargParameterTypeTests {
    @Test(arguments: [
        "fun probe(vararg x: Nothing) {}",
        "fun probe(vararg x: Nothing?) {}",
        "typealias N = Nothing; fun probe(vararg x: N) {}",
        "fun <T : Nothing?> probe(vararg x: T) {}",
        "fun <U : Nothing?, T : U> probe(vararg x: T) {}",
        "fun <T : Nothing?> probe(vararg x: T & Any) {}",
        "class C(vararg val x: Nothing)",
        "class C { constructor(vararg x: Nothing) {} }",
        "class C { fun probe(vararg x: Nothing?) {} }",
        "interface C { fun probe(vararg x: Nothing) }",
        "fun outer() { fun probe(vararg x: Nothing) {} }",
    ])
    func bottomBoundVarargParametersAreRejected(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-FORBIDDEN-VARARG-TYPE", atLeast: true)],
                                  includeStdlib: false)
        let diagnostics = ctx.diagnosticsWithCode("KSWIFTK-SEMA-FORBIDDEN-VARARG-TYPE")
        #expect(diagnostics.count == 1)
        let range = try #require(diagnostics.first?.primaryRange)
        #expect(ctx.sourceManager.slice(range) == "vararg")
    }

    @Test
    func ordinaryVarargsAndExplicitSuppressionStayAccepted() throws {
        let ctx = try semaContext(from: """
        fun unit(vararg x: Unit) {}
        fun nullableUnit(vararg x: Unit?) {}
        fun <T> generic(vararg x: T) {}
        fun <T : Any> bounded(vararg x: T) {}
        fun array(vararg x: Array<Nothing>) {}
        fun direct(x: Nothing) {}
        fun directNullable(x: Nothing?) {}
        class Good(vararg val x: String)
        @Suppress("FORBIDDEN_VARARG_PARAMETER_TYPE")
        fun suppressed(vararg x: Nothing) {}
        """, includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty)
        #expect(ctx.diagnosticsWithCode("KSWIFTK-SEMA-FORBIDDEN-VARARG-TYPE").isEmpty)
    }
}

@Suite
struct VarargTrailingLambdaResolutionTests {
    @Test(arguments: [
        "build { value = 17 }", "build(1) { value = 23 }",
        "build(1, 2, 3) { value = 31 }", "build(action = { value = 37 })",
        "build(1, action = { value = 41 })",
    ])
    func omittedAndMultipleVarargsContextualizeReceiver(call: String) throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        fun build(vararg values: Int, action: Builder.() -> Unit = {}): Int {
            val builder = Builder()
            builder.action()
            return builder.value
        }
        fun use() = \(call)
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func namedRequiredParameterAndDefaultsDoNotBlockTrailingLambda() throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        fun build(vararg values: Int, tag: String, option: Int = 0, action: Builder.() -> Unit = {}): Int = 0
        fun prefix(tag: String = "default", vararg values: Int, action: Builder.() -> Unit = {}): Int = 0
        fun use() {
            build(1, tag = "x") { value = 17 }
            build(tag = "x") { value = 23 }
            prefix { value = 31 }
            prefix("x", 1, 2, 3) { value = 37 }
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func memberAndSafeMemberUseTrailingParameter() throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        class Host {
            fun build(vararg values: Int, action: Builder.() -> Unit = {}): Int = 0
        }
        fun use(host: Host, nullable: Host?) {
            host.build { value = 17 }
            host.build(1, 2, 3) { value = 23 }
            nullable?.build { value = 31 }
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func multipleVarargsNarrowOverloadedTypedLambda() throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        fun pick(vararg values: Int, action: Builder.(Int) -> Unit = {}): Int = 0
        fun pick(vararg values: String, action: Builder.(String) -> Unit = {}): Int = 0
        fun use() = pick(1, 2, 3) { n: Int -> value = n }
        fun spread(xs: IntArray) = pick(*xs) { n: Int -> value = n }
        fun named(xs: IntArray) = pick(values = xs, action = { n: Int -> value = n })
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expression in
            guard case let .call(callee, _, _, _) = expression,
                  case let .nameRef(name, _) = ast.arena.expr(callee) else { return false }
            return ctx.interner.resolve(name) == "pick"
        }
        #expect(calls.count == 3)
        let chosen = try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)).chosenCallee
        }
        #expect(Set(chosen).count == 1)
        let selected = try #require(chosen.first)
        let signature = try #require(sema.symbols.functionSignature(for: selected))
        let callback = try #require(signature.parameterTypes.last)
        guard case let .functionType(function) = sema.types.kind(of: callback) else {
            Issue.record("Expected pick callback function")
            return
        }
        #expect(function.params == [sema.types.intType])
    }

    @Test
    func genericLastParameterStillAcceptsTrailingLambda() throws {
        let ctx = try semaContext(from: """
        fun <T> identity(value: T): T = value
        fun use() { identity { 17 } }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func trailingSAMLambdaUsesSyntaxAfterNominalConversion() throws {
        let ctx = try semaContext(from: """
        fun interface Action { fun run() }
        fun apply(action: Action) = action.run()
        fun varargs(vararg values: Int, action: Action) = action.run()
        class Host { fun apply(action: Action) = action.run() }
        fun use(host: Host, nullable: Host?) {
            apply {}
            varargs {}
            varargs(1, 2, 3) {}
            host.apply {}
            nullable?.apply {}
        }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("actions({}); actions {}", [[0: 0], [0: 1]]),
        ("actions {}; actions({})", [[0: 1], [0: 0]]),
    ])
    func sourceFunctionVarargAndTrailingLambdaHaveDifferentMappings(calls: String, expectedMappings: [[Int: Int]]) throws {
        let ctx = try semaContext(from: """
        fun actions(vararg items: () -> Unit, action: () -> Unit = {}) {}
        fun use() { \(calls) }
        """, includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var mappings: [[Int: Int]] = []
        for index in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "actions" else { continue }
            mappings.append(try #require(sema.bindings.callBinding(for: id)).parameterMapping)
        }
        #expect(mappings == expectedMappings)
    }

    @Test(arguments: ["build({ value = 17 })", "build(1, { value = 17 })",
                      "build(1, 2, 3, { value = 17 })"])
    func parenthesizedLambdaRemainsVarargElement(call: String) throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        fun build(vararg values: Int, action: Builder.() -> Unit = {}): Int = 0
        fun use() = \(call)
        """, expecting: [.error(atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(ctx.diagnostics.hasError, "Expected \(call) to be rejected")
    }

    @Test(arguments: [
        "fun invalid(vararg xs: Int, action: Builder.() -> Unit = {}, suffix: Int = 0) = 0",
        "fun invalid(vararg actions: Builder.() -> Unit) = 0",
        "fun invalid(vararg xs: Int, tag: String, action: Builder.() -> Unit = {}) = 0",
    ])
    func trailingLambdaCannotSkipLastParameterOrRequiredArgument(declaration: String) throws {
        let ctx = try semaContext(from: """
        class Builder { var value: Int = 0 }
        \(declaration)
        fun use() = invalid { value = 17 }
        """, expecting: [.error(atLeast: true)], includeStdlib: false, allowDefaultStdlibLibrary: false)
        #expect(ctx.diagnostics.hasError, "Expected invalid trailing lambda to be rejected")
    }
}

extension SemaCacheContextTests {
    @Test(arguments: [
        [
            (isTrailing: false, expectedMapping: [0: 0]),
            (isTrailing: true, expectedMapping: [0: 1]),
            (isTrailing: false, expectedMapping: [0: 0]),
            (isTrailing: true, expectedMapping: [0: 1]),
        ],
        [
            (isTrailing: true, expectedMapping: [0: 1]),
            (isTrailing: false, expectedMapping: [0: 0]),
            (isTrailing: true, expectedMapping: [0: 1]),
            (isTrailing: false, expectedMapping: [0: 0]),
        ],
    ])
    func trailingLambdaPositionSeparatesCacheEntries(probes: [(isTrailing: Bool, expectedMapping: [Int: Int])]) {
        let setup = makeSemaModule()
        let name = setup.interner.intern("actions")
        let functionType = setup.types.make(.functionType(FunctionType(
            params: [], returnType: setup.types.unitType
        )))
        let function = setup.symbols.define(
            kind: .function, name: name, fqName: [name], declSite: nil,
            visibility: .public, flags: []
        )
        setup.symbols.setFunctionSignature(FunctionSignature(
            parameterTypes: [functionType, functionType], returnType: setup.types.unitType,
            valueParameterHasDefaultValues: [false, true], valueParameterIsVararg: [true, false]
        ), for: function)
        let cache = SemaCacheContext()
        let resolver = OverloadResolver()
        resolver.cacheContext = cache
        for probe in probes {
            let resolved = resolver.resolveCall(
                candidates: [function],
                call: CallExpr(range: makeRange(start: 0, end: 10), calleeName: name,
                               args: [CallArg(type: functionType, isTrailingLambda: probe.isTrailing)]),
                expectedType: nil, ctx: setup.ctx
            )
            #expect(resolved.diagnostic == nil)
            #expect(resolved.parameterMapping == probe.expectedMapping)
        }
        #expect(cache.callResolutionMisses == 2)
        #expect(cache.callResolutionHits == 2)
        // Candidate-specific lambda typing replaces Any with the function type;
        // it must retain the argument's syntactic position too.
        for (trailing, expectedMapping) in [(false, [0: 0]), (true, [0: 1])] {
            let resolved = resolver.resolveCall(
                candidates: [function],
                call: CallExpr(range: makeRange(start: 20, end: 30), calleeName: name,
                               args: [CallArg(type: setup.types.anyType, isTrailingLambda: trailing)]),
                expectedType: nil, candidateArgumentTypes: [function: [0: functionType]], ctx: setup.ctx
            )
            #expect(resolved.diagnostic == nil)
            #expect(resolved.parameterMapping == expectedMapping)
        }
    }
}

@Suite
struct VarargCallArgumentResolutionTests {
    @Test
    func expressionSpreadAndNamedArrayWithTrailingArgumentsResolve() throws {
        let ctx = try semaContext(from: """
        fun ints(): IntArray = intArrayOf(2)
        fun strings(): Array<String> = arrayOf("a", "b")
        fun g(vararg xs: Int) = xs.size
        fun v(vararg xs: String) = xs.size
        fun h(s: String, vararg xs: Int, t: Int = 0) = xs.size + t
        fun calls() {
            g(*intArrayOf(1, 2))
            g(1, *intArrayOf(2), 3)
            g(*ints())
            v(*arrayOf("a", "b"))
            v(*strings())
            h("s", t = 5)
            h("s", 1, 2, t = 5)
            h("s", xs = intArrayOf(7), t = 1)
        }
        """, includeStdlib: true)

        let hasError = ctx.diagnostics.hasError
        #expect(!hasError, "Expected compatible vararg array arguments to resolve")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(namedCall(
            "h",
            labels: [nil, "xs", "t"],
            in: ast,
            interner: ctx.interner
        ))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.parameterMapping == [0: 0, 1: 1, 2: 2])
    }

    @Test
    func annotationVarargAcceptsNamedArrayLiteral() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        annotation class A(vararg val v: Int)
        @A(1, 2, 3) fun positional() = 1
        @A(v = [4, 5]) fun named() = 2
        fun main() { println(positional() + named()) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let namedFunction = try #require(ctx.symbol("named"))
        #expect(sema.symbols.annotations(for: namedFunction).contains { $0.factorySymbol != nil })
    }

    @Test
    func primitiveVarargAcceptsIntArraySpreadExpressions() throws {
        let ctx = try semaContext(from: """
        fun vi(vararg xs: Int) = xs.size
        fun mkIA(): IntArray = intArrayOf(9)
        fun main() {
            println(vi(*intArrayOf(1, 2)))
            println(vi(*mkIA()))
            println(vi(*intArrayOf(1).copyOf()))
            println(vi(*IntArray(2) { it }))
            val ia = intArrayOf(1)
            println(vi(*ia))
            println(vi(*listOf(1).toIntArray()))
        }
        """, includeStdlib: true)

        let hasError = ctx.diagnostics.hasError
        #expect(!hasError, "Expected primitive IntArray spreads to be accepted")
    }

    @Test
    func referenceArrayVariableCannotSpreadIntoPrimitiveVararg() throws {
        let ctx = try semaContext(from: """
        fun vi(vararg xs: Int) = xs.size
        fun invalid() {
            val ai: Array<Int> = arrayOf(1)
            vi(*ai)
            vi(*arrayOf(1))
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)

        let hasError = ctx.diagnostics.hasError
        #expect(hasError, "Expected Array<Int> to be rejected for vararg Int")
    }

    @Test
    func spreadAndNamedVarargRejectMismatchedArrayTypes() throws {
        for argument in [
            "*arrayOf(\"wrong\")",
            "xs = arrayOf(\"wrong\")",
            "xs = 7",
        ] {
            let ctx = try semaContext(from: """
            fun g(vararg xs: Int) = xs.size
            fun invalid() = g(\(argument))
            """, expecting: [.error(atLeast: true)], includeStdlib: true)
            #expect(ctx.diagnostics.hasError, "Expected \(argument) to be rejected")
        }
    }

    private func namedCall(
        _ name: String,
        labels: [String?],
        in ast: ASTModule,
        interner: StringInterner
    ) -> ExprID? {
        for index in ast.arena.exprs.indices {
            let exprID = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, args, _) = ast.arena.expr(exprID),
                  args.map({ $0.label.map(interner.resolve) }) == labels,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                  interner.resolve(calleeName) == name
            else {
                continue
            }
            return exprID
        }
        return nil
    }
}

@Suite
struct VarargSpreadTypeCheckingTests {
    @Test
    func acceptsPrimitiveArraySpreadArgument() throws {
        let ctx = try semaContext(from: """
        fun f(vararg v: Int) = v.size
        fun use(values: IntArray) { f(*values) }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(!ctx.diagnostics.hasError, "Expected IntArray spread to be accepted, got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func rejectsSpreadOfNonArrayArgument() throws {
        let ctx = try semaContext(from: """
        fun f(vararg v: Int) = v.size
        fun use() { f(*5) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true, allowDefaultStdlibLibrary: true)

        #expect(ctx.diagnostics.hasError, "Expected `f(*5)` to be rejected")
    }
}

#if canImport(Testing)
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
