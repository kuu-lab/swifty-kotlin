@testable import CompilerCore
@testable import CompilerTestSupport
import Testing

#if canImport(Testing)
import Foundation

@Suite
struct NullableExpectedTypeBoundInferenceTests {
    @Test
    func nullableExpectedTypeInfersNonNullBoundedFactoryArgument() throws {
        let source = """
        fun <T : Any> materialize(): T = "OK" as T
        fun nullableResult(): String? = materialize()
        fun nonNullResult(): String = materialize()
        fun <T> nullableMaterialize(): T = "OK" as T
        fun unboundedNullableResult(): String? = nullableMaterialize()
        fun <T : Any> fromInput(value: T): T = value
        fun inputResult(): String? = fromInput("OK")
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        #expect(try callTypeArguments(named: "materialize", path: ctx.inputPath(), in: ctx) == [
            [sema.types.stringType], [sema.types.stringType],
        ])
        #expect(try callTypeArguments(named: "nullableMaterialize", path: ctx.inputPath(), in: ctx) == [
            [sema.types.makeNullable(sema.types.stringType)],
        ])
        #expect(try callTypeArguments(named: "fromInput", path: ctx.inputPath(), in: ctx) == [
            [sema.types.stringType],
        ])
    }

    @Test
    func nullableExpectedTypeChecksEveryNonNullUpperBound() throws {
        let source = """
        interface Marker
        open class Base
        class Concrete : Base(), Marker

        fun <T> materializeWithBounds(): T where T : Base, T : Marker = "OK" as T
        fun nullableResult(): Concrete? = materializeWithBounds()
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let concreteSymbol = try #require(ctx.symbol("Concrete"))
        let concreteType = sema.types.make(.classType(ClassType(
            classSymbol: concreteSymbol, nullability: .nonNull
        )))
        #expect(try callTypeArguments(named: "materializeWithBounds", path: ctx.inputPath(), in: ctx) == [[concreteType]])
    }

    @Test
    func nullableExplicitTypeArgumentStillViolatesNonNullBound() throws {
        let source = """
        fun <T : Any> materialize(): T = "OK" as T
        fun invalid(): String? = materialize<String?>()
        """
        let ctx = makeContextWithoutStdlib(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-BOUND"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func incompatibleInputAndExpectedTypeAreRejected() throws {
        let source = """
        fun <T : Any> identity(value: T): T = value
        fun invalid(): String? = identity(1)
        """
        let ctx = makeContextWithoutStdlib(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func incompatibleNonGenericResultTypeIsStillRejected() throws {
        let ctx = makeContextWithoutStdlib("fun invalid(): Int? = \"OK\"")
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0469"
        }, "\(ctx.diagnostics.diagnostics)")
    }

    /// KUU-3976: a `C<T?>` extension receiver against `C<X?>` leaves `T`
    /// determined only up to `{X, X?}`. A `T : Any` bound makes `X` the unique
    /// solution, so the lambda's expected `() -> T` must become `() -> X`
    /// rather than `() -> X?`; `T : Any?` keeps the whole `X?` argument.
    @Test
    func nullableReceiverArgumentOwnsItsNullableMarker() throws {
        let source = """
        class Box<T>(var v: T)
        class Holder(val x: Int)

        fun <T : Any> Box<T?>.initAndGet(init: () -> T): T = init()
        fun <T : Any?> Box<T?>.initAndGetNullable(init: () -> T): T = init()
        fun <T : Any> Box<T?>.each(block: (T) -> Unit): T? = v

        fun useNonNull(): Int = Box<Holder?>(null).initAndGet { Holder(1) }.x
        fun useNullable(): Holder? = Box<Holder?>(null).initAndGetNullable { null }
        fun useInput(): Int? = Box<Int?>(2).each { val copy: Int = it }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")

        let sema = try #require(ctx.sema)
        let holderSymbol = try #require(ctx.symbol("Holder"))
        let holderType = sema.types.make(.classType(ClassType(
            classSymbol: holderSymbol, nullability: .nonNull
        )))
        let nullableHolderType = sema.types.make(.classType(ClassType(
            classSymbol: holderSymbol, nullability: .nullable
        )))
        #expect(try memberCallTypeArguments(named: "initAndGet", path: ctx.inputPath(), in: ctx) == [
            [holderType],
        ])
        #expect(try memberCallTypeArguments(named: "initAndGetNullable", path: ctx.inputPath(), in: ctx) == [
            [nullableHolderType],
        ])
        #expect(try memberCallTypeArguments(named: "each", path: ctx.inputPath(), in: ctx) == [
            [sema.types.intType],
        ])
    }

    private func memberCallTypeArguments(
        named name: String,
        path: String,
        in ctx: CompilationContext
    ) throws -> [[TypeID]] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = memberCallExprIDs(
            named: name, in: ast, path: path, ctx: ctx, interner: ctx.interner
        )
        return try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)).substitutedTypeArguments
        }
    }

    private func callTypeArguments(
        named name: String,
        path: String,
        in ctx: CompilationContext
    ) throws -> [[TypeID]] {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(calleeName, _) = ast.arena.expr(callee)
            else {
                return false
            }
            return ctx.interner.resolve(calleeName) == name
        }
        return try calls.map { call in
            try #require(sema.bindings.callBinding(for: call)).substitutedTypeArguments
        }
    }

    private func makeContextWithoutStdlib(_ source: String) -> CompilationContext {
        let path = "/virtual/kuu-2453-\(UUID().uuidString).kt"
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        return ctx
    }
}

/// KUU-4469: an unannotated inner lambda returned through a generic
/// higher-order call must receive its parameter types when the call's
/// expected result is a *nullable* function type. These cases pin the
/// behaviour on the `runSema`/`--stdlib-from-source` path, where the
/// substituted expected type previously failed to reach the inner lambda
/// and its parameters fell back to `Any` (SEMA-0473).
@Suite
struct NullableExpectedNestedLambdaTests {
    private func runSemaOn(_ source: String, includeStdlib: Bool) -> CompilationContext {
        let path = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString + ".kt").path
        let ctx = makeCompilationContext(inputs: [path], includeStdlib: includeStdlib)
        _ = ctx.sourceManager.addFile(path: path, contents: Data(source.utf8))
        do {
            try runSema(ctx)
        } catch {
            // Each test asserts the expected diagnostics.
        }
        return ctx
    }

    @Test func nestedLambdaThroughGenericHOFGetsParameterTypes() {
        for includeStdlib in [false, true] {
            let ctx = runSemaOn("""
            fun <T, R> T.myLet(block: (T) -> R): R = block(this)
            fun sink(s: String) { }
            fun viaMyLet(f: ((String) -> Unit)): ((String, Int, Any) -> Unit)? =
                f.myLet { { cause, _, _ -> sink(cause) } }
            """, includeStdlib: includeStdlib)
            #expect(
                !ctx.diagnostics.hasError,
                "includeStdlib=\(includeStdlib) diagnostics: \(ctx.errorDiagnostics)"
            )
        }
    }

    @Test func innerLambdaCanInvokeOuterParameter() {
        // `f(cause)` requires `cause` to infer as String from the expected
        // `(String, Int, Any) -> Unit` — it errors when inference drops it.
        for includeStdlib in [false, true] {
            let ctx = runSemaOn("""
            fun <T, R> T.myLet(block: (T) -> R): R = block(this)
            fun viaMyLet(f: ((String) -> Unit)): ((String, Int, Any) -> Unit)? =
                f.myLet { { cause, _, _ -> f(cause) } }
            """, includeStdlib: includeStdlib)
            #expect(
                !ctx.diagnostics.hasError,
                "includeStdlib=\(includeStdlib) diagnostics: \(ctx.errorDiagnostics)"
            )
        }
    }

    @Test func nestedLambdaThroughSafeCallGetsParameterTypes() {
        for includeStdlib in [false, true] {
            let ctx = runSemaOn("""
            fun <T, R> T.myLet(block: (T) -> R): R = block(this)
            fun sink(s: String) { }
            fun viaSafeLet(f: ((String) -> Unit)?): ((String, Int, Any) -> Unit)? =
                f?.myLet { { cause, _, _ -> sink(cause) } }
            """, includeStdlib: includeStdlib)
            #expect(
                !ctx.diagnostics.hasError,
                "includeStdlib=\(includeStdlib) diagnostics: \(ctx.errorDiagnostics)"
            )
        }
    }

    @Test func nonNullExpectedTypeAlsoWorks() {
        let ctx = runSemaOn("""
        fun <T, R> T.myLet(block: (T) -> R): R = block(this)
        fun sink(s: String) { }
        fun viaMyLet(f: ((String) -> Unit)): (String, Int, Any) -> Unit =
            f.myLet { { cause, _, _ -> sink(cause) } }
        """, includeStdlib: false)
        #expect(
            !ctx.diagnostics.hasError,
            "diagnostics: \(ctx.errorDiagnostics)"
        )
    }

    @Test func nestedLambdaThroughSafeCallPropertyInitializerGetsParameterTypes() {
        // KUU-4201 (kotlinx.coroutines BufferedChannel): the same
        // `receiver?.let { ... }` shape sits in a *property initializer*
        // whose declared type is a nullable function type, and the let
        // block is an annotated lambda returning an unannotated inner
        // lambda whose parameters must come from the expected type —
        // otherwise the call's result fails its upper bound with
        // TYPE-0001.
        for includeStdlib in [false, true] {
            let ctx = runSemaOn("""
            fun <T, R> T.myLet(block: (T) -> R): R = block(this)
            typealias Ctor = (Int, Any?, Any?) -> (Any?, Boolean, Any?) -> Unit
            class Holder(val hook: (() -> Unit)?) {
                val ctor: Ctor? = hook?.myLet {
                    { a: Int, _: Any?, element: Any? ->
                        { _, _, _ ->
                            if (element != null) hook()
                        }
                    }
                }
            }
            """, includeStdlib: includeStdlib)
            #expect(
                !ctx.diagnostics.hasError,
                "includeStdlib=\(includeStdlib) diagnostics: \(ctx.errorDiagnostics)"
            )
        }
    }

    @Test func unannotatedLambdaWithoutExpectedTypeStillRejects() {
        // Parity with kotlinc: `val g = { unannotated, params -> ... }`
        // inside a lambda body carries no expected type, so every compiler
        // must reject it — a pass here would mean the expected type leaks
        // into a scope Kotlin does not define.
        let ctx = runSemaOn("""
        fun <T, R> T.myLet(block: (T) -> R): R = block(this)
        fun sink(s: String) { }
        fun viaMyLet(f: ((String) -> Unit)): ((String, Int, Any) -> Unit)? =
            f.myLet { val g = { cause, _, _ -> sink(cause) }; g }
        """, includeStdlib: false)
        #expect(
            ctx.diagnostics.hasError,
            "expected rejection; diagnostics: \(ctx.diagnostics.diagnostics)"
        )
    }
}

@Suite
struct NullableReturnNonNullBoundedCallbackInferenceTests {
    @Test
    func nullableReturnWithNonNullBoundInfersNonNullCallbackType() throws {
        _ = try semaContext(
            from: """
            interface Comparable<in T> {
                operator fun compareTo(other: T): Int
            }
            class Box : Comparable<Box> {
                override fun compareTo(other: Box): Int = 0
            }
            private fun <T : Comparable<T>> maxOrMin(elementAt: (Int) -> T): T? = null
            private fun <T : Comparable<T>> id(value: T): T? = value
            private fun <T> wrap(fn: () -> T): T? = null

            fun testCallbackNullableReturn(a: Box): Box? = maxOrMin { a }
            fun testCallbackNonNullAssertion(a: Box): Box = maxOrMin { a }!!
            fun testDirectNullableReturn(a: Box): Box? = id(a)
            fun testUnboundedNullableCallbackBody(): Box? = wrap { null }
            """,
            includeStdlib: false
        )
    }

    @Test
    func nullableReturnWithNonNullBoundStillRejectsUnboundedType() throws {
        _ = try semaContext(
            from: """
            interface Comparable<in T> {
                operator fun compareTo(other: T): Int
            }
            class Plain
            private fun <T : Comparable<T>> maxOrMin(elementAt: (Int) -> T): T? = null

            fun testInvalid(a: Plain): Plain? = maxOrMin { a }
            """,
            expecting: [.error("KSWIFTK-SEMA-BOUND")],
            includeStdlib: false
        )
    }
}

@Suite
struct NullableBoundedCallbackInferenceTests {
    @Test
    func nullableExpectedResultKeepsNonNullCallbackBound() throws {
        _ = try semaContext(from: """
        class Ranked : Comparable<Ranked> {
            override fun compareTo(other: Ranked): Int = 0
        }
        fun <T : Comparable<T>> pick(make: () -> T): T? = make()
        fun <T : Comparable<T>> create(): T = Ranked() as T

        fun exact(): Ranked? = pick { Ranked() }
        fun wider(): Comparable<Ranked>? = pick { Ranked() }
        fun nested(): Ranked? = pick { create() }
        """, includeStdlib: false)
    }

    @Test
    func nullableCallbackStillCannotSatisfyNonNullBound() throws {
        _ = try semaContext(from: """
        fun <T : Any> pick(make: () -> T): T? = make()
        fun invalid(): String? = pick { null }
        """, expecting: [.error("KSWIFTK-SEMA-0469")], includeStdlib: false)
    }
}
#endif

#if canImport(Testing)
@Suite
struct ContextualNullableAccumulatorTests {
    private static let declarations = """
    class Entry<T>(val value: T)
    fun <T, R> Entry<T>.accumulate(seed: R, step: (R, T) -> R): R = step(seed, value)
    """

    @Test
    func nullableExpectedResultContextualizesGenericLambdaInputs() throws {
        let source = """
        \(Self.declarations)
        fun run(): Int? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }
        fun implicit(): String? = accept(null) { it ?: "empty" }
        fun <R> accept(seed: R, step: (R) -> R): R = step(seed)
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(ctx.errorDiagnostics.isEmpty, "\(ctx.errorDiagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let inputTypes: [[TypeID]] = ast.arena.exprs.indices.compactMap { index in
            let id = ExprID(rawValue: Int32(index))
            guard case .lambdaLiteral = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function.params
        }
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.intType), sema.types.intType]))
        #expect(inputTypes.contains([sema.types.makeNullable(sema.types.stringType)]))
    }

    @Test
    func incompatibleAccumulatorContextsStillRejectNullSeed() throws {
        for (declaration, diagnostic) in [
            ("fun run() = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Int = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0469"),
            ("fun run(): Any? = Entry(2).accumulate(null) { seed, value -> (seed ?: 0) + value }", "KSWIFTK-SEMA-0002"),
        ] {
            _ = try semaContext(
                from: [Self.declarations + "\n" + declaration],
                expecting: [.anySeverity(diagnostic, atLeast: true)],
                includeStdlib: false
            )
        }
    }
}
#endif

@Suite
struct NullableReturnOnlyLambdaInferenceTests {
    @Test
    func nullSeedDoesNotFixTheTypeInferredFromTheLambdaResult() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun selected(values: List<String>): String? {
                val resolved = values.selectOr(null) { it }
                return resolved
            }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["selectOr"]
                && binding.substitutedTypeArguments == [sema.types.stringType, sema.types.stringType]
        })
        let ast = try #require(ctx.ast)
        let lambdas = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let id = ExprID(rawValue: Int32(index))
            if case .lambdaLiteral = ast.arena.expr(id) { return id }
            return nil
        }
        #expect(lambdas.count == 1)
        let lambda = try #require(lambdas.first)
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected a contextual function type for selectOr's selector")
            return
        }
        #expect(function.params == [sema.types.stringType])
        #expect(function.receiver == nil)
        #expect(sema.types.makeNonNullable(function.returnType) == sema.types.stringType)
    }

    @Test
    func aConcreteSeedStillConstrainsTheLambdaResult() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun rejected(values: List<String>) {
                values.selectOr(3) { it }
            }
            """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(!ctx.errorDiagnostics.isEmpty)
    }

    @Test
    func preservesNullOnlyAndNonReturningCallbacksWithNullableExpectations() throws {
        let ctx = try semaContext(from: """
            fun <T, K : Comparable<K>> List<T>.selectOr(key: K?, selector: (T) -> K?): K? =
                selector(this[0]) ?: key
            fun stopSearch(): Nothing { while (true) {} }
            fun onlyNull(values: List<String>): Nothing? =
                values.selectOr(null) { null }
            fun callbackNeverReturns(values: List<String>): Nothing? =
                values.selectOr(null) { stopSearch() }
            fun contextWidening(values: List<String>): CharSequence? =
                values.selectOr(null) { it }
            fun withTypedNullResult(values: List<String>): String? =
                values.selectOr(null) { null }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["selectOr"]
        }.count == 4)
    }

    @Test
    func keepsOrdinaryContextForAnAccumulatorUsedAsAnInput() throws {
        let ctx = try semaContext(from: """
            fun <T, R> List<T>.accumulate(initial: R, update: (R, T) -> R): R =
                update(initial, this[0])
            fun sum(items: List<Int>): Int? =
                items.accumulate(null) { current, item -> (current ?: 0) + item }
            """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(sema.bindings.callBindings.values.contains { binding in
            sema.symbols.symbol(binding.chosenCallee)?.fqName.map(ctx.interner.resolve) == ["accumulate"]
                && binding.substitutedTypeArguments.last == sema.types.makeNullable(sema.types.intType)
        })
    }
}
