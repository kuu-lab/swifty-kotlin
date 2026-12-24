#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct LambdaLocalReturnInferenceTests {
    @Test func preservesSourceDeclaredAnyReturnBoundaries() throws {
        let source = """
        fun consume(block: () -> Any) { block() }
        fun consumeNullable(block: () -> Any?) { block() }
        fun <T> evaluate(block: () -> T): T = block()
        fun main() {
            consume nonNull@{ 9223372036854775808uL }
            consume explicit@{ return@explicit 18446744073709551615uL }
            consumeNullable nullable@{ 9223372036854775808uL }
            val stored: () -> Any = stored@{ 18446744073709551615uL }
            val inferred = evaluate inferred@{ 9223372036854775808uL }
            val direct: ULong = { 9223372036854775808uL }()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        try expectLambdaReturns([
            "nonNull": sema.types.anyType,
            "explicit": sema.types.anyType,
            "nullable": sema.types.nullableAnyType,
            "stored": sema.types.anyType,
            "inferred": sema.types.ulongType,
        ], ctx: ctx, path: ctx.inputPath())
    }

    @Test func infersLocalReturnValuesAndFallthrough() throws {
        let source = """
        fun <T> evaluate(action: () -> T): T = action()
        fun main(flag: Boolean) {
            val implicit = evaluate { return@evaluate 13 }
            val explicit = evaluate<Int> { return@evaluate 13 }
            val text = evaluate text@{ return@text "value" }
            val branches = evaluate branches@{
                if (flag) return@branches 1
                return@branches 2
            }
            val fallthrough = evaluate fallthrough@{
                if (flag) return@fallthrough 1
                2
            }
            val nullable = evaluate nullable@{
                if (flag) return@nullable null
                3
            }
            val mixed = evaluate mixed@{
                if (flag) return@mixed "value"
                4
            }
            val unit = evaluate unit@{ return@unit }
            val terminated = evaluate terminated@{ return@terminated 5; }
            val standalone = standalone@{ return@standalone 6 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        try expectLambdaReturns([
            "evaluate": sema.types.intType,
            "text": sema.types.stringType,
            "branches": sema.types.intType,
            "fallthrough": sema.types.intType,
            "nullable": sema.types.makeNullable(sema.types.intType),
            "mixed": sema.types.anyType,
            "unit": sema.types.unitType,
            "terminated": sema.types.intType,
            "standalone": sema.types.intType,
        ], ctx: ctx, path: ctx.inputPath())
    }

    @Test func keepsNestedAndFunctionReturnTargetsSeparate() throws {
        let source = """
        fun <T> evaluate(action: () -> T): T = action()
        inline fun <T> inlineEvaluate(action: () -> T): T = action()
        fun enclosing(flag: Boolean): String {
            val nonlocal = inlineEvaluate nonlocal@{
                if (flag) return "function"
                1
            }
            val nested = evaluate outer@{
                evaluate inner@{ return@inner "inner" }
                return@outer 2
            }
            val targeted = inlineEvaluate targeted@{
                inlineEvaluate bridge@{ return@targeted 3 }
            }
            val local = evaluate local@{
                fun helper(): String { return "helper" }
                helper()
                return@local 4
            }
            val named = inlineEvaluate named@{
                if (flag) return@enclosing "named"
                return@named 5
            }
            val shadow = evaluate shadow@{
                evaluate shadow@{ return@shadow "shadow" }
                return@shadow 6
            }
            return "done"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        try expectLambdaReturns([
            "nonlocal": sema.types.intType,
            "outer": sema.types.intType,
            "inner": sema.types.stringType,
            "targeted": sema.types.intType,
            "bridge": sema.types.nothingType,
            "local": sema.types.intType,
            "named": sema.types.intType,
        ], ctx: ctx, path: ctx.inputPath())
        let ast = try #require(ctx.ast)
        let shadowLambdas = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { id, expr in
            guard sema.bindings.exprType(for: id) != nil else { return false }
            guard case let .lambdaLiteral(_, _, label?, _) = expr else { return false }
            return label == ctx.interner.intern("shadow")
        }
        #expect(shadowLambdas.count == 2)
        let returnTypes = try shadowLambdas.map { id in
            let type = try #require(sema.bindings.exprType(for: id))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a function type")
                return sema.types.errorType
            }
            return function.returnType
        }
        #expect(Set(returnTypes) == Set([sema.types.intType, sema.types.stringType]))
    }

    @Test func checksReturnAgainstItsTargetRatherThanNestedContext() throws {
        let ctx = try semaContext(from: [
            """
            inline fun consume(action: () -> Unit) { action() }
            inline fun <T> inlineEvaluate(action: () -> T): T = action()
            fun test(): Int = inlineEvaluate<Int> target@{
                consume { return@target 7 }
                8
            }
            """
        ], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "fun test() = evaluate<Int> { if (true) return@evaluate \"wrong\"; 1 }",
        "fun test() = evaluate<Int> { return@evaluate }",
        "fun test() = evaluate<Unit> { return@evaluate 1 }",
    ])
    func rejectsIncompatibleLocalReturn(source: String) throws {
        let ctx = try semaContext(from: [
            "fun <T> evaluate(action: () -> T): T = action()\n" + source
        ], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError, "Expected an incompatible local return to be rejected")
    }

    private func expectLambdaReturns(
        _ expected: [String: TypeID],
        ctx: CompilationContext,
        path: String
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var seen: Set<String> = []
        let lambdas = allExprIDs(in: ast, path: path, ctx: ctx) { id, expr in
            guard sema.bindings.exprType(for: id) != nil else { return false }
            if case .lambdaLiteral = expr { return true }
            return false
        }
        for id in lambdas {
            guard case let .lambdaLiteral(_, _, label?, _) = ast.arena.expr(id),
                  let expectedType = expected[ctx.interner.resolve(label)] else { continue }
            let type = try #require(sema.bindings.exprType(for: id))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a function type")
                continue
            }
            #expect(function.returnType == expectedType, "Lambda \(ctx.interner.resolve(label))")
            seen.insert(ctx.interner.resolve(label))
        }
        #expect(seen == Set(expected.keys))
    }
}

/// A declared expected type must reach a lambda-literal argument/RHS even when
/// it is only known through the surrounding context rather than the callee's
/// own (possibly generic) signature:
///
/// - A generic collection factory's vararg element type
///   (`listOf<T>(vararg T): List<T>`) must be seeded from a declared
///   `List<(Int) -> Int>` result type before its lambda arguments are
///   inferred, or their implicit `it` parameter never resolves.
/// - A local/indexed reassignment (`x = { ... }`, `map[k] = { ... }`) must
///   pass the target's declared type into the RHS lambda, matching how a
///   `val`/`var` declaration's initializer already does.
/// - A lambda reassigned to a not-yet-initialized local (e.g. a recursive
///   `lateinit var` closure) may reference the target from inside its own
///   body; that read is deferred until the closure is later invoked, so it
///   must not trip a "must be initialized before use" diagnostic.
@Suite
struct LambdaExpectedTypeReassignmentTests {

    @Test func testDeclaredCollectionOfFunctionTypesSeedsLambdaItParameter() throws {
        let ctx = try semaContext(from: [
            """
            package sample0
            fun main() {
                val ops2: List<(Int) -> Int> = listOf({ it + 1 }, { it * 2 })
                println(ops2.map { it(10) })
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testRecursiveLambdaReassignedToInitializedVarSeesDeclaredType() throws {
        let ctx = try semaContext(from: [
            """
            package sample1
            fun main() {
                var fib: (Int) -> Int = { 0 }
                fib = { n -> if (n < 2) n else fib(n - 1) + fib(n - 2) }
                println(fib(10))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testLateinitSelfReferentialLambdaAssignmentTypeChecks() throws {
        let ctx = try semaContext(from: [
            """
            package sample2
            fun main() {
                lateinit var fact: (Int) -> Int
                fact = { if (it <= 1) 1 else it * fact(it - 1) }
                println(fact(5))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0031", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testIndexedMapAssignmentSeedsLambdaParameterTypes() throws {
        let ctx = try semaContext(from: [
            """
            package sample3
            fun main() {
                val fs = mutableMapOf<String, (Int) -> Int>()
                fs["inc"] = { it + 1 }
                val ops = mutableMapOf<String, (Int, Int) -> Int>()
                ops["-"] = { a, b -> a - b }
                println(fs.getValue("inc")(1))
                println(ops.getValue("-")(9, 4))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0022", in: ctx)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Regression guard for a latent bug this fix's expected-type propagation
    /// exposed: an elvis expression's terminating RHS (`?: return null`) must
    /// keep being checked against the *enclosing function's* return type, not
    /// whatever expected type the surrounding reassignment happens to carry.
    @Test func testElvisReturnInsideReassignmentDoesNotMisuseAmbientExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            package sample4
            fun parseTwoDigits(s: String): Int? = if (s.length == 2) 42 else null
            fun useElvisReturn(s: String): Int? {
                var value = 0
                value = parseTwoDigits(s) ?: return null
                return value
            }
            fun main() {
                println(useElvisReturn("42"))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    /// Same latent bug as the elvis case above, surfacing through `if`, `when`,
    /// and `try` instead: a branch that only exits via `return` must not be
    /// checked against the reassigned local's declared type.
    @Test func testIfBranchReturnInsideReassignmentDoesNotMisuseAmbientExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            package sample5
            fun useIfReturn(c: Boolean): Int? {
                var value = 0
                value = if (c) 1 else return null
                return value
            }
            fun main() {
                println(useIfReturn(true))
                println(useIfReturn(false))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testWhenBranchReturnInsideReassignmentDoesNotMisuseAmbientExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            package sample6
            fun useWhenReturn(c: Int): Int? {
                var value = 0
                value = when (c) {
                    1 -> 10
                    else -> return null
                }
                return value
            }
            fun main() {
                println(useWhenReturn(1))
                println(useWhenReturn(2))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testTryCatchBranchReturnInsideReassignmentDoesNotMisuseAmbientExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            package sample7
            fun useTryReturn(c: Boolean): Int? {
                var value = 0
                value = try {
                    if (c) throw RuntimeException() else 1
                } catch (e: Exception) {
                    return null
                }
                return value
            }
            fun main() {
                println(useTryReturn(false))
                println(useTryReturn(true))
            }
            """
        ], includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-TYPE-0001", in: ctx)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct LambdaOverloadDeclaredReturnExpectationTests {
    @Test
    func expectedReturnOverridePreservesDeclaredTypeParamForErasedBoundaryCheck() throws {
        let ctx = try semaContext(from: """
        @Suppress("UNCHECKED_CAST")
        private fun <T> Any?.uncheckedCast(): T = this as T

        private class Marker

        private fun <T> invokeBlock(block: () -> T): T = block()

        fun check(): Any? {
            val value: Any? = invokeBlock { Marker().uncheckedCast<Int?>() }
            return value
        }
        """, includeStdlib: false)
        let sema = try #require(ctx.sema)
        #expect(!sema.bindings.lambdaDeclaredExpectedReturnTypes.isEmpty)
        let hasTypeParamClaim = sema.bindings.genericCallConsumerTypes.values.contains { typeID in
            if case .typeParam = sema.types.kind(of: typeID) {
                return true
            }
            return false
        }
        #expect(hasTypeParamClaim)
    }
}

@Suite
struct LambdaPostfixIncrementTypingTests {
    @Test func testPostfixIncrementRemainsTheLambdaResult() throws {
        let ctx = try semaContext(from: [
            """
            fun functionValue(): () -> Int {
                var counter = 1
                return { counter++ }
            }

            fun decrementValue(): () -> Int {
                var counter = 1
                return { counter-- }
            }

            fun arrayInitializer() {
                var counter = 1
                val values = Array<Int>(2) { counter++ }
            }

            fun unitValue(): () -> Unit {
                var counter = 1
                return { counter++ }
            }

            fun explicitTrailingValue(): () -> Int {
                var counter = 1
                return { counter++; counter }
            }
            """,
        ], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "got: \(ctx.diagnostics.diagnostics.map(\.code))")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let lambdaIDs = allExprIDs(in: ast, path: ctx.options.inputs[0], ctx: ctx) { _, expr in
            if case .lambdaLiteral = expr { return true }
            return false
        }
        var lambdaReturnTypes: [TypeID] = []
        for lambdaID in lambdaIDs {
            let type = try #require(sema.bindings.exprType(for: lambdaID))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("Expected a function type for lambda \(lambdaID)")
                continue
            }
            lambdaReturnTypes.append(function.returnType)
        }

        #expect(lambdaReturnTypes.count == 5)
        #expect(lambdaReturnTypes.filter { $0 == sema.types.intType }.count == 4)
        #expect(lambdaReturnTypes.filter { $0 == sema.types.unitType }.count == 1)
    }
}
#endif
