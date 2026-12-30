#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct FunctionValueSamConversionTests {
    private func makeSamContext(_ source: String) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }

    @Test func issueReproducerSelectsMembersAndBindsConversions() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        interface S { fun choose(block: Action): Int }
        fun choose(block: (Int) -> Int): String = "outer"
        fun S.read(action: (Int) -> Int): Int = choose(action)
        fun explicit(s: S, action: (Int) -> Int): Int = s.choose(action)
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let sema = try #require(ctx.sema)
        let member = try #require(ctx.symbol("S.choose"))
        #expect(sema.bindings.callBindings.values.filter { $0.chosenCallee == member }.count == 2)
        #expect(sema.bindings.samConversionExprs.count == 2)
        for expr in sema.bindings.samConversionExprs {
            #expect(sema.bindings.samInterfaceType(for: expr) != nil)
            #expect(sema.bindings.samUnderlyingFunctionType(for: expr) != nil)
            guard let type = sema.bindings.exprType(for: expr) else { Issue.record("Missing source type"); continue }
            guard case .functionType = sema.types.kind(of: type) else { Issue.record("Lost source function type"); continue }
        }
    }

    @Test(arguments: [
        "fun test(action: (Int) -> Int): Int = use(action)",
        "fun test(action: (Int) -> Int): Int = use(block = action)",
        "fun test(action: (Int) -> Int): Int { val local = action; return use(local) }",
        "fun make(): (Int) -> Int = { it }\nfun test(action: (Int) -> Int): Int = use(make())",
    ])
    func ordinaryCallsAcceptFunctionValues(test: String) throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        fun use(block: Action): Int = block.run(3)
        \(test)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
        #expect(try #require(ctx.sema).bindings.samConversionExprs.count == 1)
    }

    @Test func nonSuspendFunctionValuesAdaptToSuspendSam() throws {
        let ctx = makeSamContext("""
        fun interface FunInterface {
            suspend operator fun invoke()
        }
        fun func(f: FunInterface) { }

        fun box(): String {
            val lambda: () -> Unit = { }
            func(f = lambda)
            func(lambda)
            func { }
            return "OK"
        }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        #expect(sema.bindings.samConversionExprs.count >= 2)
        for expr in sema.bindings.samConversionExprs {
            guard let underlyingType = sema.bindings.samUnderlyingFunctionType(for: expr),
                  case let .functionType(functionType) = sema.types.kind(of: underlyingType)
            else {
                Issue.record("Missing suspend SAM function type")
                continue
            }
            #expect(functionType.isSuspend)
        }
    }

    @Test func intersectionBoundFunctionValuesAdaptToMatchingSam() throws {
        let ctx = makeSamContext("""
        fun interface KRunnable { fun invoke() }
        fun interface KBoolean { fun invoke(b: Boolean) }
        fun useFunInterface(fn: KRunnable) { fn.invoke() }
        fun useFunInterfacePredicate(fn: KBoolean) { fn.invoke(true) }
        fun <T> testIntersection(x: T) where T : () -> Unit, T : (Boolean) -> Unit {
            useFunInterface(x)
            useFunInterfacePredicate(x)
        }
        object Test : () -> Unit, (Boolean) -> Unit {
            override fun invoke() {}
            override fun invoke(p1: Boolean) {}
        }
        fun main() { testIntersection(Test) }
        """)
        try runSema(ctx)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Each function-type bound must adapt to its matching SAM: \(errors)")
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.samConversionExprs.count == 2)
        for expr in sema.bindings.samConversionExprs {
            #expect(sema.bindings.samInterfaceType(for: expr) != nil)
            #expect(sema.bindings.samUnderlyingFunctionType(for: expr) != nil)
        }
    }

    @Test func suspendSamFunctionValuesPreserveReceiverAndContextShape() throws {
        let ctx = makeSamContext("""
        fun interface SuspendIntAction { suspend fun run(value: Int) }
        fun interface ContextSuspendAction { context(_: String) suspend fun run() }
        fun takeInt(action: SuspendIntAction) {}
        fun takeContext(action: ContextSuspendAction) {}

        fun acceptsReceiver(action: Int.() -> Unit) { takeInt(action) }
        fun acceptsMatchingContext(action: context(String) () -> Unit) { takeContext(action) }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        #expect(try #require(ctx.sema).bindings.samConversionExprs.count == 2)
    }

    @Test(arguments: [
        "fun invalid(action: suspend () -> Unit) { takePlain(action) }",
        "fun invalid(action: () -> Int) { takeSuspend(action) }",
        "fun invalid(action: () -> Unit) { takeInt(action) }",
        "fun invalid(action: (String) -> Unit) { takeInt(action) }",
        "fun invalid(action: context(Int) () -> Unit) { takeContext(action) }",
    ])
    func suspendSamFunctionValuesRejectIncompatibleShapes(declaration: String) throws {
        let ctx = makeSamContext("""
        fun interface PlainAction { fun run() }
        fun interface SuspendAction { suspend fun run() }
        fun interface SuspendIntAction { suspend fun run(value: Int) }
        fun interface ContextSuspendAction { context(_: String) suspend fun run() }
        fun takePlain(action: PlainAction) {}
        fun takeSuspend(action: SuspendAction) {}
        fun takeInt(action: SuspendIntAction) {}
        fun takeContext(action: ContextSuspendAction) {}
        \(declaration)
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.map(\.code) == ["KSWIFTK-SEMA-0473"])
        #expect(try #require(ctx.sema).bindings.samConversionExprs.isEmpty)
    }

    @Test func nullableFunctionValuesConvertToNullableSam() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run() }
        fun take(action: Action?) {}
        fun test(action: (() -> Unit)?): Unit = take(action)
        fun testNull(): Unit {
            val action: (() -> Unit)? = null
            take(action)
        }
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let sema = try #require(ctx.sema)
        #expect(sema.bindings.samConversionExprs.count == 2)
        for expr in sema.bindings.samConversionExprs {
            guard let sourceType = sema.bindings.exprType(for: expr) else {
                Issue.record("Missing source function type")
                continue
            }
            #expect(sema.types.nullability(of: sourceType) == .nullable)
            guard let interfaceType = sema.bindings.samInterfaceType(for: expr) else {
                Issue.record("Missing target SAM interface type")
                continue
            }
            #expect(sema.types.nullability(of: interfaceType) == .nullable)
            guard let underlyingType = sema.bindings.samUnderlyingFunctionType(for: expr) else {
                Issue.record("Missing underlying SAM function type")
                continue
            }
            #expect(sema.types.nullability(of: underlyingType) == .nonNull)
        }
    }

    @Test func nullableFunctionValuesRequireNullableCompatibleSamTarget() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run() }
        fun interface TypedAction { fun run(n: Int): Int }
        fun takeNonNull(action: Action) {}
        fun takeTyped(action: TypedAction?) {}
        fun invalidNullability(action: (() -> Unit)?) = takeNonNull(action)
        fun invalidSignature(action: (() -> Unit)?) = takeTyped(action)
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(try #require(ctx.sema).bindings.samConversionExprs.isEmpty)
    }

    @Test(arguments: ["(String) -> Int", "(Int) -> String", "() -> Int", "((Int) -> Int)?", "suspend (Int) -> Int"])
    func incompatibleFunctionValuesAreRejected(type: String) throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        interface S { fun choose(block: Action): Int }
        fun test(s: S, action: \(type)): Int = s.choose(action)
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(try #require(ctx.sema).bindings.samConversionExprs.isEmpty)
    }

    @Test func genericSamInfersTypeArgumentFromFunctionValue() throws {
        let ctx = makeSamContext("""
        fun interface Action<T> { fun run(n: T): T }
        fun <T> use(block: Action<T>): T = block.run(3 as T)
        fun test(action: (Int) -> Int): Int = use(action)
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        #expect(try #require(ctx.sema).bindings.samConversionExprs.count == 1)
    }

    @Test func ordinaryFunctionOverloadWinsWithoutConversion() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        fun use(block: Action): Int = 42
        fun use(block: (Int) -> Int): Int = block(3)
        fun test(action: (Int) -> Int): Int = use(action)
        """)
        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        #expect(try #require(ctx.sema).bindings.samConversionExprs.isEmpty)
    }

    @Test func samAdaptationDoesNotMakeAssignmentOrOrdinaryInterfaceValid() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        interface Ordinary { fun run(n: Int): Int }
        fun use(block: Ordinary): Int = block.run(3)
        fun test(action: (Int) -> Int) {
            val invalid: Action = action
            use(action)
        }
        """)
        try runSema(ctx)
        #expect(ctx.diagnostics.hasError)
        #expect(try #require(ctx.sema).bindings.samConversionExprs.isEmpty)
    }

    @Test func anonymousVarargParametersRemainOrdinaryFunctionValueParameters() throws {
        let ctx = makeSamContext("""
        val f = fun(vararg x: Int): Int = x
        val g = fun(vararg x: String) = x
        @Suppress("USELESS_VARARG_ON_PARAMETER")
        val quiet = fun(vararg x: Int): Int = x
        fun use(): Int {
            fun named(vararg x: Int): Int = 1
            return f(2) + quiet(3) + named(4, 5)
        }
        fun text(): String = g("ok")
        """)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let warnings = ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-USELESS-ANONYMOUS-VARARG"
        }
        #expect(warnings.count == 2)
        #expect(warnings.allSatisfy { $0.severity == .warning })
    }

    @Test func samOverloadWithCallableReferenceStillTypeChecks() throws {
        let ctx = makeSamContext("""
        fun interface Action { fun run(n: Int): Int }
        fun use(block: Action): Int = block.run(3)
        fun use(value: Int): Int = value
        fun double(value: Int): Int = value * 2
        fun test(): Int = use(::double)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError)
    }
}

/// KUU-3019: a function body's type-check result, once stored, must be
/// restorable into a different compilation of the same source with different
/// raw IDs — and must be identical to what that compilation computes itself.
@Suite
struct FunctionBodySemaSnapshotTests {
    private let program = """
    class Box<T>(val value: T) { fun get(): T = value }
    fun <T> identity(x: T): T = x
    fun helper(x: Int): Int = x + 1
    fun compute(n: Int): Int {
        val box = Box(n)
        var acc = helper(box.get())
        val f = { y: Int -> y + acc }
        if (acc > 3) acc = identity(acc) else acc = f(2)
        return acc
    }
    fun other(s: String, flag: Boolean): String = if (flag) s else "none"
    """

    private func analyze(_ source: String) throws -> CompilationContext {
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        return ctx
    }

    /// Function declarations by name, so snapshots can be matched across compilations.
    private func functionDecls(_ ctx: CompilationContext) throws -> [String: DeclID] {
        let ast = try #require(ctx.ast)
        var result: [String: DeclID] = [:]
        for (index, decl) in ast.arena.declarations().enumerated() {
            guard case let .funDecl(function) = decl else { continue }
            result[ctx.interner.resolve(function.name)] = DeclID(rawValue: Int32(index))
        }
        return result
    }

    private func capture(_ ctx: CompilationContext) throws -> [String: FunctionBodySemaSnapshot] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var result: [String: FunctionBodySemaSnapshot] = [:]
        for (name, declID) in try functionDecls(ctx) {
            if let snapshot = FunctionBodySemaSnapshot.capture(declID: declID, ast: ast, sema: sema, interner: ctx.interner) {
                result[name] = snapshot
            }
        }
        return result
    }

    private func firstExpr(_ ctx: CompilationContext, _ name: String) throws -> Int32? {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let declID = try #require(functionDecls(ctx)[name])
        return FunctionBodySemaScope(declID: declID, ast: ast, sema: sema)?.firstExpr
    }

    /// Restores `snapshots` into `ctx` and returns every mismatch against
    /// what that compilation's own type checker produced.
    private func mismatches(of snapshots: [String: FunctionBodySemaSnapshot], in ctx: CompilationContext) throws -> [String] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let decls = try functionDecls(ctx)
        var problems: [String] = []
        for (name, snapshot) in snapshots {
            guard let declID = decls[name] else { problems.append("\(name): missing"); continue }
            guard let restored = snapshot.restore(declID: declID, ast: ast, sema: sema, interner: ctx.interner) else {
                problems.append("\(name): restore failed")
                continue
            }
            problems += FunctionBodySemaSnapshot.differences(restored: restored, declID: declID, ast: ast, sema: sema)
                .map { "\(name): \($0)" }
        }
        return problems
    }

    @Test
    func capturesTheFunctionsOfARealProgram() throws {
        let snapshots = try capture(analyze(program))
        for name in ["identity", "helper", "compute", "other"] {
            let snapshot = try #require(snapshots[name], "\(name) should be representable")
            #expect(!snapshot.exprTypes.isEmpty)
        }
        let compute = try #require(snapshots["compute"])
        #expect(compute.localSymbolCount > 0, "compute declares locals")
        #expect(!compute.callBindings.isEmpty)
        #expect(!compute.identifierSymbols.isEmpty)
        let refs = compute.identifierSymbols.map(\.value)
        #expect(refs.contains { if case .local = $0 { true } else { false } }, "locals are positional")
        #expect(refs.contains { if case .lambdaParameter = $0 { true } else { false } }, "lambda parameters are lambda-relative")
        #expect(
            compute.callBindings.contains { if case .global = $0.value.chosenCallee { true } else { false } },
            "callees are referenced by name"
        )
    }

    @Test
    func snapshotSurvivesJSONRoundTrip() throws {
        let snapshots = try capture(analyze(program))
        let data = try JSONEncoder().encode(snapshots)
        let decoded = try JSONDecoder().decode([String: FunctionBodySemaSnapshot].self, from: data)
        #expect(decoded == snapshots)
    }

    @Test
    func restoringIntoAnIdenticalCompilationMatchesItsOwnTypeCheck() throws {
        let snapshots = try capture(analyze(program))
        let problems = try mismatches(of: snapshots, in: analyze(program))
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test
    func restoringIntoACompilationWithShiftedIDsMatchesItsOwnTypeCheck() throws {
        let original = try analyze(program)
        let snapshots = try capture(original)
        // Unrelated declarations ahead of the program renumber every symbol,
        // type and expression that follows.
        let shifted = try analyze("""
        class Pair2<A, B>(val a: A, val b: B)
        fun unrelated(p: Pair2<Int, String>, f: (Int) -> Boolean): Boolean = f(1) && p.a > 0
        fun more(): Int { val q = 1; val r = q + 2; return r * 3 }
        \(program)
        """)
        #expect(try firstExpr(original, "compute") != firstExpr(shifted, "compute"), "test must really shift ExprIDs")
        let problems = try mismatches(of: snapshots, in: shifted)
        #expect(problems.isEmpty, "\(problems)")
    }

    @Test
    func restoreIsRejectedWhenTheDeclarationShapeChanged() throws {
        let snapshots = try capture(analyze(program))
        let edited = try analyze(program.replacingOccurrences(of: "fun helper(x: Int): Int = x + 1", with: "fun helper(x: Int): Int = (x + 1) * 2 - x"))
        let ast = try #require(edited.ast)
        let sema = try #require(edited.sema)
        let declID = try #require(functionDecls(edited)["helper"])
        let snapshot = try #require(snapshots["helper"])
        #expect(snapshot.restore(declID: declID, ast: ast, sema: sema, interner: edited.interner) == nil)
    }

    @Test
    func restoreFailsWhenAReferencedSymbolNoLongerExists() throws {
        let snapshots = try capture(analyze(program))
        let renamed = try analyze(program.replacingOccurrences(of: "helper", with: "helper2"))
        let ast = try #require(renamed.ast)
        let sema = try #require(renamed.sema)
        // `compute` calls `helper`; in the renamed program that callee is gone.
        let declID = try #require(functionDecls(renamed)["compute"])
        let snapshot = try #require(snapshots["compute"])
        #expect(snapshot.restore(declID: declID, ast: ast, sema: sema, interner: renamed.interner) == nil)
    }

    // MARK: - Coverage inventory

    /// Every `BindingTable` property, classified. Adding a binding map without
    /// deciding whether snapshots must carry it fails this test, so a future
    /// cache hit can never silently lose a binding that BuildKIR reads.
    private static let pendingBindings: Set<String> = [
        "annotationFactoryExpressions", "anyToStringCallableRefs", "boundClassRefExprs",
        "cachedContractCallsInPlaceInitializedSymbolsUnion", "callableRefKinds",
        "callableReferenceBindings", "callableTargets", "callableValueCalls", "captureSymbolsByExpr",
        "capturedLocalTypesBySymbol", "castTargetTypes", "catchClauseBindings", "charRangeExprIDs",
        "charRangeSymbolIDs", "classRefTargetTypes", "collectionExprIDs", "collectionHOFLambdaExprIDs",
        "collectionSymbolIDs", "compoundAssignReceiverTypes", "constExprValues",
        "constructorDelegationCallBindings",
        "contractCallsInPlaceInitializedSymbolsByExpr",
        "coroutineLauncherLambdaExprIDs", "coroutineScopeImplicitReceiverCallExprs",
        "coroutineScopeLambdaReceiverTypes", "declSymbols", "deferredElementTypesByExpr",
        "deferredElementTypesBySymbol", "destructuringComponentCallees", "destructuringPropertyBindings",
        "directlyInvokedLambdaExprIDs", "enumEntryConstructorBindings", "enumEntryInvokeReceiverSymbols",
        "extensionPropertyGetterCalls", "findAnnotationSearchTypes", "floatingPointRangeElementTypesByExpr",
        "floatingPointRangeElementTypesBySymbol", "floatingPointRangeExprIDs", "floatingPointRangeSymbolIDs",
        "flowElementTypesByExpr", "flowElementTypesBySymbol", "flowExprIDs", "flowSymbolIDs",
        "fqnQualifiedValueExprIDs", "fqnTopLevelCallExprIDs", "functionReturnLambdaPaths",
        "functionValueExpectedTypes", "genericCallConsumerTypes", "implicitExtensionReceiverSymbols",
        "implicitReceiverMemberNames", "implicitReceiverMemberReceiverTypes",
        "implicitReceiverOuterReceiverSymbols", "indexedCompoundAssignElementOperatorBindings",
        "indexedCompoundAssignOperatorBindings", "inferredCallableReferenceSymbols", "invokeOperatorCallExprs",
        "invokeOperatorPropertyCalls", "isCheckTargetTypes", "lambdaDeclaredExpectedReturnTypes", "lambdaReturnLambdaPaths", "lambdaReturnTargets",
        "localFunctionCaptureSymbolsBySymbol", "loopIterationBindings", "loopJumpLambdaPaths", "loopVariableTypes",
        "nominalFunctionExpectedTypes", "nonEscapingComparableCharLocals", "objectLiteralCaptureSymbolsByOwner",
        "objectLiteralCapturedReceiversByOwner", "objectLiteralPropertySymbolIDs", "openFloatingPointRangeExprIDs",
        "openFloatingPointRangeSymbolIDs", "pendingAnnotationTargets", "platformNullAssertionTypes",
        "primaryConstructorPropertyAnnotations", "primaryConstructorPropertyParameters",
        "primitiveOperatorCallableRefs", "primitiveUnaryOperatorCallableRefs", "rangeExprIDs", "rangeSymbolIDs",
        "rawSuspendEntryLambdaExprIDs", "samConversionExprs", "samInterfaceTypes", "samUnderlyingFunctionTypes",
        "safeChainIndexedValueTypes", "scopeFunctionKinds", "sourceDeclaredExpectedTypeExprIDs",
        "stdlibSpecialCallKinds", "superCallExprs", "typeQualifiedConstructorCallExprIDs",
        "typedForDestructuringEntries", "uintRangeExprIDs", "uintRangeSymbolIDs", "ulongRangeExprIDs", "ulongRangeSymbolIDs",
        "unboundCallableRefs", "unitReturnCoercionExprs", "validatedAnnotationOptInMarkers", "whenExhaustiveness",
        "workerExecuteCallees", "workerExecuteJobRanges",
    ]

    @Test
    func callMarkMembershipFollowsKindsThroughWorkerCopyAndRemoval() {
        let table = BindingTable()
        let scope = ExprID(rawValue: 1)
        let special = ExprID(rawValue: 2)
        let shared = ExprID(rawValue: 3)
        let missing = ExprID(rawValue: 4)
        #expect(table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))

        table.markScopeFunctionExpr(scope, kind: .scopeContext)
        #expect(!table.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
        table.markScopeFunctionExpr(scope, kind: .scopeMemScoped)
        table.markScopeFunctionExpr(shared, kind: .scopeUsePinned)
        table.markStdlibSpecialCallExpr(special, kind: .contract)
        table.markStdlibSpecialCallExpr(special, kind: .typeOf)
        table.markStdlibSpecialCallExpr(shared, kind: .maxOfInt)
        #expect(table.scopeFunctionExprIDs == [scope, shared])
        #expect(table.stdlibSpecialCallExprIDs == [special, shared])
        #expect(table.scopeFunctionKind(for: scope) == .scopeMemScoped)
        #expect(table.stdlibSpecialCallKind(for: special) == .typeOf)

        let worker = table.makeSemaWorkerBindings()
        #expect(worker.scopeFunctionExprIDs == table.scopeFunctionExprIDs)
        #expect(worker.stdlibSpecialCallExprIDs == table.stdlibSpecialCallExprIDs)
        worker.removeExprBindings(missing)
        worker.removeExprBindings(shared)
        #expect(worker.scopeFunctionExprIDs == [scope])
        #expect(worker.stdlibSpecialCallExprIDs == [special])
        #expect(worker.scopeFunctionKind(for: shared) == nil)
        #expect(worker.stdlibSpecialCallKind(for: shared) == nil)
        #expect(table.scopeFunctionExprIDs == [scope, shared])
        #expect(table.stdlibSpecialCallExprIDs == [special, shared])

        worker.removeExprBindings(scope)
        #expect(!worker.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
        worker.removeExprBindings(special)
        #expect(worker.scopeFunctionExprIDs.isEmpty)
        #expect(worker.stdlibSpecialCallExprIDs.isEmpty)
        #expect(worker.hasOnlyIndependentScalarBindings(allowingSourceDeclaredExpectedTypeExprIDs: []))
    }

    @Test
    func everyBindingTablePropertyIsClassifiedAsCoveredOrPending() {
        let all = Set(Mirror(reflecting: BindingTable()).children.compactMap(\.label))
        let covered = FunctionBodySemaSnapshot.coveredBindings
        #expect(covered.isSubset(of: all), "covered names must exist: \(covered.subtracting(all).sorted())")
        let unclassified = all.subtracting(covered).subtracting(Self.pendingBindings)
        #expect(unclassified.isEmpty, "classify new BindingTable properties: \(unclassified.sorted())")
        let stale = Self.pendingBindings.subtracting(all)
        #expect(stale.isEmpty, "remove deleted properties from the pending list: \(stale.sorted())")
        #expect(covered.isDisjoint(with: Self.pendingBindings))
    }
}

@Suite
struct ImplicitSafeCallableChainTests {
    private let declarations = """
    class Box {
        fun makeFn(): (Int) -> Int = { it }
        fun nullableFn(): ((Int) -> Int)? = null
    }
    """

    @Test(arguments: [
        "fun result(x: Box?): Int? = x?.makeFn()(1)",
        "fun result(x: Box): Int? = x?.makeFn()(1)",
        "fun result(x: Box?): Int? = (x!!)?.makeFn()(1)",
    ])
    func ungroupedSafeSelectorInvokesNonNullDeclaredCallable(source: String) throws {
        let ctx = makeContextFromSource(declarations + "\n" + source)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let invocation = try #require(firstExprID(in: ast) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case .safeMemberCall = ast.arena.expr(callee)
            else { return false }
            return true
        })
        let binding = try #require(sema.bindings.callableValueCallBinding(for: invocation))
        #expect(binding.isImplicitSafeChainInvoke)
        #expect(sema.bindings.exprType(for: invocation) == sema.types.makeNullable(sema.types.intType))
    }

    @Test(arguments: [
        ("fun result(x: Box?): Int? = (x?.makeFn())(1)", "KSWIFTK-SEMA-0026", false),
        ("fun result(x: Box): Int? = (x?.makeFn())(1)", "KSWIFTK-SEMA-0026", false),
        ("fun result(x: Box?): Int? = x?.nullableFn()(1)", "KSWIFTK-SEMA-0026", false),
        ("fun result(x: Box): Int = x?.makeFn()(1)", "KSWIFTK-SEMA-0469", true),
    ])
    func safeSelectorStillPreservesNullableValueAndGrouping(source: String, code: String, chain: Bool) throws {
        let ctx = makeContextFromSource(declarations + "\n" + source)
        try runSema(ctx)
        #expect(ctx.errorDiagnostics.contains { $0.code == code }, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let invocation = try #require(firstExprID(in: ast) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case .safeMemberCall = ast.arena.expr(callee)
            else { return false }
            return true
        })
        #expect((sema.bindings.callableValueCallBinding(for: invocation)?.isImplicitSafeChainInvoke == true) == chain)
    }

    @Test
    func explicitSafeInvokeAndDirectCallKeepExistingSemantics() throws {
        let ctx = makeContextFromSource(declarations + """

        fun direct(x: Box?): Int = (x!!).makeFn()(1)
        fun explicit(x: Box?): Int? = x?.makeFn()?.invoke(1)
        fun nullableExplicit(x: Box?): Int? = x?.nullableFn()?.invoke(1)
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}
#endif
