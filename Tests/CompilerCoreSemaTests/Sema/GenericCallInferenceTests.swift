#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct GenericCallContextConstraintTests {
    @Test
    func invariantFactoryUsesExpectedType() throws {
        let source = """
        sealed interface Slot { object Empty : Slot; class Task : Slot }
        class AtomicRef<T>(var value: T)
        fun <T> atomic(v: T): AtomicRef<T> = AtomicRef(v)
        class C {
            private val slot: AtomicRef<Slot> = atomic(Slot.Empty)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let slot = try #require(ctx.symbol("Slot"))
        let slotType = sema.types.make(.classType(ClassType(
            classSymbol: slot, args: [], nullability: .nonNull
        )))
        let call = try call(named: "atomic", path: ctx.inputPath(), in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [slotType])
    }

    @Test(arguments: ["in ", "out ", ""])
    func lambdaBodyConstrainsContinuationType(variance: String) throws {
        let source = """
        interface CCont<\(variance)T>
        suspend fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        suspend fun f() {
            scc { continuation -> use(continuation) }
        }
        fun use(c: CCont<Unit>) {}
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(binding.substitutedTypeArguments == [sema.types.unitType])
    }

    @Test(arguments: [
        "val result: String = scc { use(it) }",
        "scc<String> { use(it) }",
    ])
    func incompatibleContinuationTypesAreRejected(statement: String) throws {
        let source = """
        interface CCont<in T>
        suspend fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        fun use(c: CCont<Unit>) {}
        suspend fun f() { \(statement) }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: ["consume(cont)", "consume.invoke(cont)"])
    func functionValueArgumentConstrainsInheritedContinuationType(invocation: String) throws {
        let source = """
        interface Cont<in T>
        interface CCont<in T> : Cont<T>
        fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        fun f(consume: (Cont<Unit>) -> Unit) {
            val result = scc { cont -> \(invocation) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
        #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [sema.types.unitType])
    }

    @Test(arguments: ["consume(cont)", "consume.invoke(cont)"])
    func functionValueReceiverConstrainsContinuationType(invocation: String) throws {
        let source = """
        interface Cont<in T>
        fun <T> scc(block: (Cont<T>) -> Unit): T = null as T
        fun f(consume: Cont<Unit>.() -> Unit) {
            val result = scc { cont -> \(invocation) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
    }

    @Test(arguments: [
        "val result: String = scc { consume(it) }",
        "scc<String> { consume(it) }",
    ])
    func incompatibleFunctionValueContinuationTypesAreRejected(statement: String) throws {
        let source = """
        interface Cont<in T>
        interface CCont<in T> : Cont<T>
        fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        fun f(consume: (Cont<Unit>) -> Unit) { \(statement) }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0473", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func allFunctionValueArgumentsContributeConstraints() throws {
        let source = """
        interface Cont<in T>
        fun <T> scc(block: (Cont<T>) -> Unit): T = null as T
        fun f(consume: (Cont<Unit>, Cont<String>) -> Unit) {
            val result = scc { consume(it, it) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.anyType)
    }

    @Test
    func unrelatedFunctionValueArgumentDoesNotInferContinuationType() throws {
        let source = """
        interface Cont<in T>
        fun <T> scc(block: (Cont<T>) -> Unit): T = null as T
        fun f(consume: (Int) -> Unit) { val result = scc { consume(1) } }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-INFER" })
    }

    @Test
    func allLambdaBodyUsesContributeConstraints() throws {
        let source = """
        interface CCont<in T>
        fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        fun useUnit(c: CCont<Unit>) {}
        fun useString(c: CCont<String>) {}
        fun f() {
            val result = scc { useUnit(it); useString(it) }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.anyType)
    }

    @Test
    func explicitLambdaParameterProvidesTypeEvidence() throws {
        let source = """
        interface CCont<in T>
        fun <T> scc(block: (CCont<T>) -> Unit): T = null as T
        fun f() { val result = scc { continuation: CCont<Unit> -> } }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let call = try call(named: "scc", path: ctx.inputPath(), in: ctx)
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
    }

    @Test
    func incompatibleFactoryArgumentIsRejected() throws {
        let source = """
        interface Slot
        class AtomicRef<T>(var value: T)
        fun <T> atomic(v: T): AtomicRef<T> = AtomicRef(v)
        val slot: AtomicRef<Slot> = atomic("wrong")
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func suspendCoroutineRetainsItsIntrinsicLambdaBinding() throws {
        let source = """
        import kotlin.coroutines.*
        suspend fun f(): Int = suspendCoroutine { continuation -> }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try call(named: "suspendCoroutine", path: ctx.inputPath(), in: ctx)
        guard case let .call(_, _, arguments, _) = ast.arena.expr(call) else {
            Issue.record("Expected a suspendCoroutine call")
            return
        }
        #expect(sema.bindings.isCollectionHOFLambdaExpr(try #require(arguments.first).expr))
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
    }

    /// KUU-4461: a generic member's lambda argument returns a nominal subtype
    /// mentioning the enclosing class parameter (`VQR<RowType?>`). The
    /// expected type's `RowType?` is the caller-side rigid parameter even
    /// though it shares a symbol with the candidate's class type parameter —
    /// decomposing it as an inference variable bound the receiver's non-null
    /// `RowType` and rejected `R = RowType?` with `T#R <: T#RowType`.
    @Test
    func genericMemberLambdaInfersNullableClassParameterFromExpectedType() throws {
        let source = """
        interface Cur { fun next(): QR<Boolean> }
        interface QR<T> { val value: T }
        class VQR<T>(override val value: T) : QR<T>
        abstract class Q<RowType : Any> {
            abstract fun <R> execute(mapper: (Cur) -> QR<R>): QR<R>
            fun a(): QR<RowType?> = execute { VQR<RowType?>(null) }
            fun b(): RowType? = execute { VQR<RowType?>(null) }.value
            fun c(): RowType? = execute<RowType?> { VQR<RowType?>(null) }.value
            abstract fun mapper2(c: Cur): RowType
            fun d(): RowType? = execute { c ->
                if (c.next().value) VQR(null) else VQR(mapper2(c))
            }.value
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    private func call(named name: String, path: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else { return false }
            return ctx.interner.resolve(calleeName) == name
        }
        #expect(calls.count == 1)
        return try #require(calls.first)
    }
}

@Suite
struct GenericCallCommonIntersectionInferenceTests {
    @Test
    func upstreamNonGenericIntersectionDelegationIsAccepted() throws {
        try assertGenericCallInfersIntersection(
            fixture: "delegationToIntersectionType.kt",
            functionName: "select",
            expectedParts: ["A", "B"]
        )
    }

    @Test
    func upstreamGenericIntersectionDelegationIsAccepted() throws {
        try assertGenericCallInfersIntersection(
            fixture: "delegationToIntersectionType3.kt",
            functionName: "select",
            expectedParts: ["A", "BBB"]
        )
    }

    @Test
    func inferredIntersectionSupportsDelegationAndItsControls() throws {
        let fixture = try runFixture("genericCallCommonIntersection.kt")
        let errors = fixtureErrors(fixture)
        #expect(errors.isEmpty, "Unexpected fixture diagnostics: \(diagnosticSummaries(errors))")

        let context = fixture.context
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let chooseCalls = ast.arena.exprs.indices.compactMap { index -> TypeID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  context.sourceManager.path(of: range.start.file) == fixture.path,
                  let binding = sema.bindings.callBinding(for: exprID),
                  let function = sema.symbols.symbol(binding.chosenCallee),
                  context.interner.resolve(function.name) == "choose"
            else {
                return nil
            }
            return binding.substitutedTypeArguments.first
        }
        #expect(chooseCalls.count == 3)

        let intersections = chooseCalls.filter {
            if case .intersection = sema.types.kind(of: $0) { return true }
            return false
        }
        #expect(intersections.count == 2)
        for inferred in intersections {
            #expect(try intersectionPartNames(inferred, in: context) == ["Marker", "Render"])
        }

        let explicitArguments = chooseCalls.filter {
            guard case let .classType(classType) = sema.types.kind(of: $0),
                  let symbol = sema.symbols.symbol(classType.classSymbol)
            else {
                return false
            }
            return context.interner.resolve(symbol.name) == "Render"
        }
        #expect(explicitArguments.count == 1)
    }

    @Test
    func incompatibleGenericIntersectionBoundIsRejected() throws {
        let fixture = try runFixture("incompatibleGenericIntersectionBounds.kt")
        let errors = fixtureErrors(fixture)
        #expect(!errors.isEmpty, "Expected incompatible Container arguments to be rejected")
        #expect(
            errors.contains { $0.code == "KSWIFTK-SEMA-0469" },
            "Unexpected fixture diagnostics: \(diagnosticSummaries(errors))"
        )
    }

    private func assertGenericCallInfersIntersection(
        fixture: String,
        functionName: String,
        expectedParts: Set<String>
    ) throws {
        let loaded = try runFixture(fixture)
        let errors = fixtureErrors(loaded)
        #expect(errors.isEmpty, "Unexpected fixture diagnostics: \(diagnosticSummaries(errors))")
        let context = loaded.context
        let ast = try #require(context.ast)
        let sema = try #require(context.sema)
        let inferredArguments = ast.arena.exprs.indices.compactMap { index -> TypeID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let range = ast.arena.exprRange(exprID),
                  context.sourceManager.path(of: range.start.file) == loaded.path,
                  let binding = sema.bindings.callBinding(for: exprID),
                  let function = sema.symbols.symbol(binding.chosenCallee),
                  context.interner.resolve(function.name) == functionName
            else {
                return nil
            }
            return binding.substitutedTypeArguments.first
        }
        #expect(inferredArguments.count == 1)
        guard let inferred = inferredArguments.first else { return }
        #expect(try intersectionPartNames(inferred, in: context) == expectedParts)
    }

    private struct LoadedFixture {
        let context: CompilationContext
        let path: String
    }

    private func runFixture(_ name: String) throws -> LoadedFixture {
        let source = try repositoryFileSource("Tests/CompilerCoreTests/Fixtures/KUU-2210/\(name)")
        var context: CompilationContext?
        var inputPath: String?
        try withTemporaryFile(contents: source) { path in
            inputPath = path
            let compilationContext = makeCompilationContext(inputs: [path], includeStdlib: true)
            try runSema(compilationContext)
            context = compilationContext
        }
        return LoadedFixture(context: try #require(context), path: try #require(inputPath))
    }

    private func fixtureErrors(_ fixture: LoadedFixture) -> [Diagnostic] {
        fixture.context.diagnostics.diagnostics.filter { diagnostic in
            guard diagnostic.severity == .error,
                  let range = diagnostic.primaryRange
            else {
                return false
            }
            return fixture.context.sourceManager.path(of: range.start.file) == fixture.path
        }
    }

    private func diagnosticSummaries(_ diagnostics: [Diagnostic]) -> [String] {
        diagnostics.map { "\($0.code): \($0.message)" }
    }

    private func intersectionPartNames(_ type: TypeID, in context: CompilationContext) throws -> Set<String> {
        let sema = try #require(context.sema)
        guard case let .intersection(parts) = sema.types.kind(of: type) else { return [] }
        return Set(parts.compactMap { part in
            guard case let .classType(classType) = sema.types.kind(of: part),
                  let symbol = sema.symbols.symbol(classType.classSymbol)
            else {
                return nil
            }
            return context.interner.resolve(symbol.name)
        })
    }
}

@Suite
struct GenericCallExpectedReturnNestedArgumentTests {
    private let declarations = """
    package sample

    class Marker
    class Input
    class Other
    interface List<out E>
    interface MutableCollection<in E>
    interface Iterable<out E>
    class ArrayList<E> : List<E>, MutableCollection<E> { constructor() }
    class ReadOnlyList<E> : List<E> { constructor() }
    class Pair<out A, out B>
    class Result<out V, out E>

    fun <T, E, C1 : MutableCollection<in T>, C2 : MutableCollection<in T>>
        tryPartitionTo(
            first: C1,
            second: C2,
            predicate: (T) -> Result<Marker, E>
        ): Result<Pair<C1, C2>, E> = Result()
    """

    @Test
    func expectedReturnTypeFlowsThroughNestedCovariantTypes() throws {
        let source = declarations + """

        fun <T, E> Iterable<T>.partition(
            predicate: (T) -> Result<Marker, E>
        ): Result<Pair<List<T>, List<T>>, E> =
            tryPartitionTo(ArrayList(), ArrayList(), predicate)

        fun <T, E> Iterable<T>.partitionWithTypedConstructors(
            predicate: (T) -> Result<Marker, E>
        ): Result<Pair<List<T>, List<T>>, E> =
            tryPartitionTo(ArrayList<T>(), ArrayList<T>(), predicate)

        fun <T, E> Iterable<T>.partitionWithExplicitTypeArguments(
            predicate: (T) -> Result<Marker, E>
        ): Result<Pair<List<T>, List<T>>, E> =
            tryPartitionTo<T, E, ArrayList<T>, ArrayList<T>>(
                ArrayList(), ArrayList(), predicate
            )

        fun <T, E> Iterable<T>.partitionWithInferredReturnType(
            predicate: (T) -> Result<Marker, E>
        ) = tryPartitionTo(ArrayList<T>(), ArrayList<T>(), predicate)
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func infixToUsesExpectedPairFunctionTypeForLambdaArgument() throws {
        let source = """
        package sample

        fun sample(): Int {
            val pair: Pair<String, (Int) -> Int> = "e" to { value -> value + 1 }
            return pair.second(3)
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let infixCall = try #require(ast.arena.snapshot().infixCallExpressions.first { id in
            guard let range = ast.arena.exprRange(id),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .memberCall(_, callee, _, args, _) = ast.arena.expr(id),
                  ctx.interner.resolve(callee) == "to",
                  args.count == 1,
                  case .lambdaLiteral = ast.arena.expr(args[0].expr)
            else {
                return false
            }
            return true
        })
        guard case let .memberCall(_, _, _, args, _) = ast.arena.expr(infixCall),
              let lambda = args.first?.expr,
              let lambdaType = sema.bindings.exprType(for: lambda),
              case let .functionType(functionType) = sema.types.kind(of: lambdaType)
        else {
            Issue.record("Expected the infix lambda to have a contextual function type")
            return
        }
        #expect(functionType.params == [sema.types.intType])
        #expect(functionType.returnType == sema.types.intType)
    }

    @Test(arguments: [
        "tryPartitionTo(ArrayList<Other>(), ArrayList(), predicate)",
        "tryPartitionTo(ReadOnlyList<Input>(), ArrayList(), predicate)",
    ])
    func incompatibleDestinationDoesNotSatisfyMutableElementBound(call: String) throws {
        let source = declarations + """

        fun <E> invalid(
            predicate: (Input) -> Result<Marker, E>
        ): Result<Pair<List<Input>, List<Input>>, E> =
            \(call)
        """

        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }
}
#endif
