#if canImport(Testing)
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct ElvisLhsCallExpectedTypeInferenceTests {
    @Test(arguments: [false, true])
    func nullableGenericInputCanFeedAnElvisWithNonNullContext(useArtifact: Bool) throws {
        if useArtifact { TestStdlibCache.shared.prepare() }
        let artifact = useArtifact ? try #require(CompilerOptions.defaultStdlibLibraryPath) : nil
        let source = """
        fun <T> identity(value: T): T = value
        fun test(value: Int?, values: List<Int?>) {
            val inferred: Any = identity(value) ?: "fallback"
            val explicit: Any = identity<Int?>(value) ?: "fallback"
            val fromReceiver: Any = values.firstOrNull() ?: "fallback"
            val text: String = identity("text") ?: "fallback"
            val direct: Int? = identity(value)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true, stdlibLibraryPath: artifact, allowDefaultStdlibLibrary: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullableGenericElvisStillRejectsAnIncompatibleResult() throws {
        let sources = [
            """
            package invalidElvisResult
            fun <T> identity(value: T): T = value
            fun test(value: Int?): String = identity(value) ?: 7
            """,
            """
            package invalidElvisMixedResult
            fun <T> identity(value: T): T = value
            fun test(value: Int?): String = identity(value) ?: "fallback"
            """,
            """
            package invalidDirectResult
            fun <T> identity(value: T): T = value
            fun test(value: Int?): String = identity(value)
            """,
            """
            package invalidInferredBound
            fun <T : Any> nonNull(value: T): T? = value
            fun test(value: Int?): Any = nonNull(value) ?: "fallback"
            """,
            """
            package invalidExplicitArgument
            fun <T> identity(value: T): T = value
            fun test(value: Int?): Any = identity<String>(value) ?: "fallback"
            """,
            """
            package invalidExplicitBound
            fun <T : Any> nonNull(value: T): T? = value
            fun test(value: Int?): Any = nonNull<Int?>(value) ?: "fallback"
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                #expect(diagnostics.contains { $0.severity == .error },
                    "Expected an error for \(path): \(diagnostics)")
            }
        }
    }

    @Test
    func genericCallOnElvisLeftUsesEnclosingExpectedType() throws {
        let sources = [
            """
            package elvisLhsGenericCall
            interface Node {
                fun <T : Node> child(code: Int): T? = null
            }
            class Branch : Node {
                fun parent(): Node = child(42) ?: this
                fun explicitParent(): Node = child<Node>(42) ?: this
                fun directParent(): Node? = child(42)
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: diagnostics)
            }
            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "got: \(errors.map { "\($0.code): \($0.message)" })")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let childCalls = allExprIDs(in: ast, path: paths[0], ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee)
                else { return false }
                return ctx.interner.resolve(name) == "child"
            }
            #expect(childCalls.count == 3)
            let nodeSymbol = try #require(ctx.symbol("elvisLhsGenericCall.Node"))
            let nodeType = sema.types.make(.classType(ClassType(
                classSymbol: nodeSymbol, args: [], nullability: .nonNull
            )))
            let contextualCall = try #require(childCalls.first)
            let binding = try #require(sema.bindings.callBinding(for: contextualCall))
            #expect(binding.substitutedTypeArguments == [nodeType])
        }
    }

    @Test
    func nullableLambdaResultOnElvisLeftKeepsNullableTypeParameter() throws {
        // KUU-4279: `x?.let { ... nullable body ... } ?: fallback` must let the
        // scope function's result type parameter resolve to `T?`. Seeding the
        // lambda's expected return type with the non-null Elvis expected type
        // rejected a legitimately nullable body with SEMA-0469.
        let source = """
            package elvisLhsNullableLambdaResult
            fun <T, R> T.myLet(block: (T) -> R): R = block(this)
            class Holder {
                var hourOfAmPm: Int? = null
                var amPm: String? = null
                fun toHour(): Int {
                    val hour: Int = amPm?.myLet { amPm ->
                        hourOfAmPm?.myLet { hourOfAmPm ->
                            hourOfAmPm.myLet { hour -> if (hour == 12) 0 else hour }
                        }
                    } ?: 0
                    return hour
                }
                fun direct(value: Int?, other: Int?): Int {
                    val result: Int = value?.myLet { other } ?: 0
                    return result
                }
                fun nonSafe(value: Int, other: Int?): Int {
                    val result: Int = value.myLet { other } ?: 0
                    return result
                }
            }
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let diagnostics = diagnosticsForPath(ctx.inputPath(), in: ctx)
        let errors = diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "got: \(errors.map { "\($0.code): \($0.message)" })")
    }

    /// KUU-4354: invoking a function-typed parameter on the Elvis LHS must
    /// accept its nullable result under the non-null expected type —
    /// `f() ?: d` is `T`, not a `T? <: T` constraint failure. A genuinely
    /// incompatible result is still rejected.
    @Test
    func functionValueInvokeOnElvisLeftAcceptsNullableResult() throws {
        let source = """
            package elvisLhsFunctionValue
            fun <T> fallback(f: () -> T?, d: T): T = f() ?: d
            fun concrete(f: () -> Int?, d: Int): Int = f() ?: d
            fun <T> bothNullable(f: () -> T?, d: T?): T? = f() ?: d
            fun <T> nonNullResult(f: () -> T, d: T): T = f() ?: d
            """
        let ctx = try semaContext(from: source, includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(errors.isEmpty, "got: \(errors.map { "\($0.code): \($0.message)" })")
    }

    @Test
    func functionValueInvokeOnElvisLeftStillRejectsIncompatibleResult() throws {
        let source = """
            package elvisLhsFunctionValueReject
            fun bad(f: () -> Int?, d: String): String = f() ?: d
            """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: false)
        let errors = diagnosticsForPath(ctx.inputPath(), in: ctx).filter { $0.severity == .error }
        #expect(!errors.isEmpty)
    }

    @Test
    func genericCallWithoutExpectedTypeStillRejectsUnresolvedTypeArgument() throws {
        let source = """
            package elvisLhsUnresolved
            interface Node {
                fun <T : Node> child(code: Int): T? = null
            }
            fun unresolved(node: Node) = node.child(42)
            """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: false)
        assertHasDiagnostic("KSWIFTK-SEMA-INFER", in: diagnosticsForPath(ctx.inputPath(), in: ctx))
    }
}

/// KUU-1368: an Elvis `?:` right-hand side is checked against the whole
/// expression's expected type when one exists, and against the LHS's
/// non-null type when it does not — the same rule kotlinc applies. Without
/// the LHS seed, a lambda RHS never binds its implicit `it`:
/// `g ?: { it.length }` on `g: ((String) -> Int)?` used to report
/// `KSWIFTK-SEMA-0022 Unresolved reference 'it'`.
@Suite
struct ElvisRhsLambdaContextualTypeTests {

    /// The ticket's minimal reproducer: inferred return position, so no
    /// contextual type exists and `it` must come from `g`'s function type.
    @Test func elvisRhsLambdaBindsImplicitItFromNullableFunctionTypeLhs() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt0
            fun f(g: ((String) -> Int)?) = g ?: { it.length }
            fun main() {
                val g: ((String) -> Int)? = { it.length }
                println(f(g)("hello"))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Mirrors the kotlinx-cli `ArgType.Choice` factory: the `it` inside the
    /// `find` predicate is the OUTER Elvis-RHS lambda's parameter (the inner
    /// lambda declares `e` explicitly), and the nested `?: throw` Elvis sits
    /// inside that same lambda.
    @Test func elvisRhsLambdaNestedFindAndInnerThrowElvis() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt1
            fun <T> pick(toVariant: ((String) -> T)?, toString: (T) -> String, values: List<T>): (String) -> T {
                return toVariant ?: {
                    values.find { e -> toString(e).equals(it, ignoreCase = true) }
                        ?: throw IllegalArgumentException("No enum constant $it")
                }
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Explicit lambda parameters must keep working under the seeded type,
    /// and a zero-parameter function type accepts a `it`-free lambda.
    @Test func elvisRhsLambdaWithExplicitAndZeroParams() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt2
            fun binary(g: ((String, Int) -> Int)?) = g ?: { a, b -> a.length + b }
            fun nullary(g: (() -> String)?) = g ?: { "x" }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// A local initializer has no declared expected type either: `it` must
    /// still bind from `g`, and a nullable declared function type keeps
    /// working through `val h: ((String) -> Int)? = ...`.
    @Test func elvisRhsLambdaInInitializerPositions() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt3
            fun h(g: ((String) -> Int)?): ((String) -> Int)? = g ?: { it.length }
            fun local(g: ((String) -> Int)?): Int {
                val inferred = g ?: { it.length }
                val declared: ((String) -> Int)? = g ?: { it.length }
                return inferred("a")
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// The LHS hint also narrows integer literals: `x ?: 0` on `x: Byte?`
    /// types the Elvis expression as Byte, matching kotlinc.
    @Test func elvisRhsIntegerLiteralNarrowsToLhsElementType() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt4
            fun narrow(b: Byte?): Byte {
                val z: Byte = b ?: 0
                val negative: Byte = b ?: -1
                return z
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Parity: when a contextual expected type IS present it wins over the
    /// LHS function type — `Any` cannot bind `it`, so kotlinc and kswiftc
    /// both report the reference unresolved.
    @Test func elvisRhsLambdaWithNonFunctionExpectedTypeStillRejects() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt5
            fun g(): ((String) -> Int)? = null
            val topLevel: Any = g() ?: { it.length }
            fun viaReturn(g: ((String) -> Int)?): Any = g ?: { it.length }
            """
        ], expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertDiagnosticCount("KSWIFTK-SEMA-0022", expected: 2, in: ctx)
    }

    /// Parity: a nullable non-function LHS (`Int?`) provides no parameter
    /// type for `it` — kotlinc rejects `g ?: { it.length }` the same way.
    @Test func elvisRhsLambdaWithNonFunctionLhsStillRejects() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt6
            fun f(g: Int?) = g ?: { it.length }
            """
        ], expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    /// Parity: `null`'s `Nothing` LHS seeds no contextual type, so `it`
    /// stays unresolved — kotlinc reports `unresolved reference 'it'` too.
    @Test func elvisRhsLambdaWithNullLiteralLhsStillRejects() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt7
            val v = null ?: { it.length }
            """
        ], expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
    }

    /// A non-lambda RHS keeps its natural result type instead of being forced
    /// to the LHS type. This covers both the Boolean?/Unit and String?/Unit
    /// forms that appeared in kotlinx-cli after KUU-1368.
    @Test func elvisRhsRunBlockIsNotConstrainedByNonNullLhsType() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt8
            fun booleanFallback(value: Boolean?) = value ?: run { println("x") }
            var fullName: String? = null
            fun assignName(name: String) {
                fullName ?: run { fullName = name }
            }
            class S(val m: MutableList<String>)
            var sub: S? = null
            fun addArg(arg: String) {
                sub?.let { it.m.add(arg) } ?: run {
                    if (arg.length > 3) println("unknown $arg")
                }
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// The LHS function type supplies the lambda's input types without forcing
    /// its result to match the LHS function's return type. kotlinc accepts this
    /// and infers the Elvis result from both function types.
    @Test func elvisLambdaLhsHintDoesNotConstrainLambdaReturnType() throws {
        let ctx = try semaContext(from: [
            """
            package elvisIt9
            fun widen(g: ((String) -> Int)?) = g ?: { it.length.toLong() }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct ElvisRhsGenericCallInferenceTests {
    @Test
    func infersUnconstrainedGenericRhsFromNonNullableLhs() throws {
        let sources = [
            """
            package elvisRhsGenericCall
            interface Consumer<in T>
            fun <T> buildConsumer(b: Boolean, block: (Consumer<T>) -> Unit): T? = if (b) ("O" as T) else null
            fun expectConsumerString(value: Consumer<String>) {}
            fun <T> maybe(value: T): T? = value
            fun <T> materialize(): T = "K" as T
            fun original(b: Boolean) = buildConsumer(b) { expectConsumerString(it) } ?: materialize()
            fun minimal() = maybe("O") ?: materialize()
            """,
            """
            package elvisRhsGenericCallVariants
            fun <T> materialize(): T = "K" as T
            fun fromTypedLocal(value: String?) = value ?: materialize()
            fun nullableString(): String? = null
            fun fromNullableCall() = nullableString() ?: materialize()
            fun fromNullableLiteral() = (null as String?) ?: materialize()
            fun withExplicitReturnType(): String = maybe("O") ?: materialize()
            fun <T> maybe(value: T): T? = value
            fun withExplicitTypeArguments() = maybe("O") ?: materialize<String>()
            fun <T> identity(value: T): T = value
            fun heterogeneous(value: String?) = value ?: identity(42)
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            #expect(errors.isEmpty, "got: \(errors.map { "\($0.code): \($0.message)" })")

            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            var materializeCalls: [ExprID] = []
            for path in paths {
                materializeCalls.append(contentsOf: allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
                    guard case let .call(callee, _, _, _) = expr,
                          case let .nameRef(name, _) = ast.arena.expr(callee)
                    else { return false }
                    return ctx.interner.resolve(name) == "materialize"
                })
            }
            #expect(materializeCalls.count == 7)
            for call in materializeCalls {
                let binding = try #require(sema.bindings.callBinding(for: call))
                #expect(binding.substitutedTypeArguments == [sema.types.stringType])
            }

            let identityCalls = allExprIDs(in: ast, path: paths[1], ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee)
                else { return false }
                return ctx.interner.resolve(name) == "identity"
            }
            let identityCall = try #require(identityCalls.first)
            let identityBinding = try #require(sema.bindings.callBinding(for: identityCall))
            #expect(identityBinding.substitutedTypeArguments == [sema.types.intType])
        }
    }
}
#endif
