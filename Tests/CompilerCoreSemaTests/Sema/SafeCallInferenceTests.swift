#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct SafeCallLambdaSmartCastTests {
    // `recv?.call { ... }` evaluates its arguments only when the receiver is
    // non-null, so a stable receiver reference narrows while the arguments are
    // checked (`x?.let { x.length }`). The narrowing is scoped to the call.
    @Test(arguments: [
        "name?.let { name.length }",
        "name?.also { name.length }",
        "name?.let { run { name.length } }",
        "name?.let { m[name] }",
        "name?.let { i -> m[name]; i.length }"
    ])
    func narrowsNullableValueParameterInsideArguments(body: String) throws {
        let ctx = try semaContext(from: """
        fun test(name: String?, m: Map<String, Int>) {
            \(body)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        ("box?.transform { it.value }", false),
        ("box?.transform { it.value } ?: -1", false),
        ("box?.transform { if (it.value > 0) it.value else null }", true),
        ("box?.transform { if (it.value > 0) it.value else null } ?: -1", true),
    ])
    func safeCallDoesNotWidenTheGenericLambdaResult(expression: String, nullableBody: Bool) throws {
        let resultType = expression.contains("?:") ? "Int" : "Int?"
        let ctx = try semaContext(from: """
        class Box(val value: Int)
        fun <R> Box.transform(block: (Box) -> R): R = block(this)
        fun probe(box: Box?): \(resultType) = \(expression)
        """, includeStdlib: false)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calleeName = ctx.interner.intern("transform")
        let callID = try #require(firstExprID(in: ast) { _, expr in
            if case let .safeMemberCall(_, name, _, _, _) = expr { return name == calleeName }
            return false
        })
        guard case let .safeMemberCall(_, _, _, arguments, _) = ast.arena.expr(callID) else {
            Issue.record("Expected a safe extension call")
            return
        }
        let binding = try #require(sema.bindings.callBinding(for: callID))
        let lambda = try #require(arguments.first?.expr)
        let lambdaType = try #require(sema.bindings.exprType(for: lambda))
        let nullableInt = sema.types.makeNullable(sema.types.intType)
        let inferredR = nullableBody ? nullableInt : sema.types.intType
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected a typed lambda argument")
            return
        }
        #expect(function.returnType == inferredR)
        #expect(binding.substitutedTypeArguments == [inferredR])
        #expect(sema.bindings.exprType(for: callID) == nullableInt)
    }

    @Test func narrowsNullableLocalValInsideArguments() throws {
        let ctx = try semaContext(from: """
        fun test(flag: Boolean) {
            val name: String? = if (flag) "yes" else null
            name?.let { name.length }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsMemberPropertyInsideArguments() throws {
        let ctx = try semaContext(from: """
        class Holder(val name: String?) {
            fun test() {
                name?.let { name.length }
                name?.let { this.name.length }
            }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsMemberPropertyChainInsideArguments() throws {
        let ctx = try semaContext(from: """
        class Inner(val x: String?)
        class Outer(val inner: Inner)
        fun test(outer: Outer) {
            outer.inner.x?.let { outer.inner.x.length }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsForNonInlineCalleeArguments() throws {
        let ctx = try semaContext(from: """
        class Box(val v: String) { fun apply2(block: (String) -> Int): Int = block(v) }
        fun test(box: Box?) {
            box?.apply2 { box.v.length }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsCapturedWriteVarWhenWritesPreserveType() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var name: String? = "x"
            val write = { name = "y" }
            name?.let { name.length }
            write()
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsVarReassignedAfterCall() throws {
        let ctx = try semaContext(from: """
        fun test() {
            var name: String? = "x"
            name?.let { name.length }
            name = null
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // Mutable member properties are never stable.
        """
        class Holder(var name: String?) {
            fun test() { name?.let { name.length } }
        }
        """,
        // A custom getter can observe different values between reads.
        """
        class Holder { val name: String? get() = "x"
            fun test() { name?.let { name.length } } }
        """,
        // An open property can be overridden with a mutable getter.
        """
        open class Holder { open val name: String? = "x"
            fun test() { name?.let { name.length } } }
        """,
        // The narrowing is scoped to the call: the receiver may still be
        // null afterwards.
        """
        fun test(name: String?) {
            name?.let { name.length }
            name.length
        }
        """,
        // A write inside the same argument invalidates the narrowing.
        """
        fun test() {
            var name: String? = "x"
            name?.let { name = null; name.length }
        }
        """,
        // A deferred write that can restore null makes the var unstable.
        """
        fun test() {
            var name: String? = "x"
            val write = { name = null }
            name?.let { name.length }
        }
        """,
        // Same through a local function.
        """
        fun test() {
            var name: String? = "x"
            fun write() { name = null }
            name?.let { name.length }
        }
        """
    ])
    func rejectsUnstableOrEscapedNarrowing(source: String) throws {
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0026", in: ctx)
    }

    // KUU-4344: `(x as? T)?.call { ... }` evaluates its arguments only when
    // the safe cast produced a non-null value, so a stable cast operand
    // narrows to the non-null target type while they are checked — the same
    // scoping as the `?.` receiver narrowing above.
    @Test(arguments: [
        "(x as? String)?.let { x.length }",
        "(x as? String)?.also { x.length }",
        "(x as? String)?.let { run { x.length } }",
        "(x as? Int)?.let { x + 1 }",
        "(x as? List<String>)?.let { x.size }"
    ])
    func narrowsSafeCastOperandInsideArguments(body: String) throws {
        let ctx = try semaContext(from: """
        fun test(x: Any?) {
            \(body)
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsSafeCastOperandOnMemberChain() throws {
        let ctx = try semaContext(from: """
        class Wrap(val v: Any?)
        fun test(w: Wrap) {
            (w.v as? String)?.let { w.v.length }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func narrowsSafeCastOperandOnLocalVal() throws {
        let ctx = try semaContext(from: """
        fun test(flag: Boolean) {
            val x: Any? = if (flag) "yes" else 1
            (x as? String)?.let { x.length }
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        // The narrowing is scoped to the call: the cast may have failed, so
        // the operand keeps its declared type afterwards.
        ("""
        fun test(x: Any?) {
            (x as? String)?.let { x.length }
            x.length
        }
        """, "KSWIFTK-SEMA-0024"),
        // A write inside the same argument invalidates the narrowing.
        ("""
        fun test() {
            var x: Any? = "x"
            (x as? String)?.let { x = null; x.length }
        }
        """, "KSWIFTK-SEMA-0026"),
        // A deferred write that can restore null makes the var unstable.
        ("""
        fun test() {
            var x: Any? = "x"
            val write = { x = null }
            (x as? String)?.let { x.length }
        }
        """, "KSWIFTK-SEMA-0024"),
        // Mutable member properties are never stable.
        ("""
        class Wrap(var v: Any?)
        fun test(w: Wrap) {
            (w.v as? String)?.let { w.v.length }
        }
        """, "KSWIFTK-SEMA-0024")
    ])
    func rejectsEscapedOrUnstableSafeCastOperandNarrowing(source: String, code: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: true)
        try runSema(ctx)
        assertHasDiagnostic(code, in: ctx)
    }
}

@Suite
struct SafeCallAssignmentLambdaUnitInferenceTests {
    @Test
    func infersUnitForStoredSafeCallPropertyAssignmentLambda() throws {
        let source = """
        class Wrapper(var s: String)
        fun accept(action: () -> Unit) { action() }
        fun box(): String {
            val w: Wrapper? = Wrapper("Test")
            val action = safeAssignment@{ w?.s = "X" }
            accept(action)
            return "OK"
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let lambdas = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { id, expr in
            guard sema.bindings.exprType(for: id) != nil,
                  case let .lambdaLiteral(_, _, label?, _) = expr
            else {
                return false
            }
            return ctx.interner.resolve(label) == "safeAssignment"
        }
        #expect(lambdas.count == 1)

        guard let lambda = lambdas.first,
              let lambdaType = sema.bindings.exprType(for: lambda)
        else {
            Issue.record("Expected the labeled lambda to have an inferred type")
            return
        }
        guard case let .lambdaLiteral(_, body, _, _) = ast.arena.expr(lambda),
              case let .blockExpr(statements, trailingExpr, _) = ast.arena.expr(body),
              statements.count == 1,
              trailingExpr == nil,
              case .safeMemberAssign = ast.arena.expr(statements[0])
        else {
            Issue.record("Expected the lambda body to contain a safe member assignment")
            return
        }
        #expect(sema.bindings.exprType(for: statements[0]) == sema.types.unitType)
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected an inferred function type, got \(sema.types.renderType(lambdaType))")
            return
        }
        #expect(function.params.isEmpty)
        #expect(
            function.returnType == sema.types.unitType,
            "Expected Unit, got \(sema.types.renderType(function.returnType)) from \(String(describing: ast.arena.expr(lambda)))"
        )
    }

    @Test
    func keepsExpectedUnitAndValueReturningLambdaInference() throws {
        let source = """
        class Wrapper(var s: String)
        fun consume(action: () -> Unit) {}
        fun consumeInt(action: () -> Int) {}
        fun check(w: Wrapper?, nonNull: Wrapper) {
            val typed: () -> Unit = { w?.s = "X" }
            consume(typed)
            consume { w?.s = "Y" }
            val plain = { nonNull.s = "Z" }
            consume(plain)
            val value = value@{ 42 }
            consumeInt(value)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let valueLambdas = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { id, expr in
            guard sema.bindings.exprType(for: id) != nil,
                  case let .lambdaLiteral(_, _, label?, _) = expr
            else {
                return false
            }
            return ctx.interner.resolve(label) == "value"
        }
        #expect(valueLambdas.count == 1)

        guard let lambda = valueLambdas.first,
              let lambdaType = sema.bindings.exprType(for: lambda)
        else {
            Issue.record("Expected the value lambda to have an inferred type")
            return
        }
        guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
            Issue.record("Expected an inferred function type, got \(sema.types.renderType(lambdaType))")
            return
        }
        #expect(function.returnType == sema.types.intType)
    }
}

/// KUU-3099: a `?.` short-circuits the rest of its postfix chain, so the
/// value/index arguments of `a?.b = v` and `a?.b[i] = v` may never run. The
/// statement can still complete normally (null receiver path), which means a
/// non-Unit function ending in such an assignment must report a missing
/// return — matching kotlinc.
@Suite
struct SafeCallCompletionTests {
    @Test func testSafeAssignmentWithNonCompletingValueStillReportsMissingReturn() throws {
        let sources = [
            // `b?.n = return 1` — the reported repro.
            "class Box(var n: Int)\nfun f(b: Box?): Int { b?.n = return 1 }",
            // Same bug with a `throw` RHS.
            "class Box(var n: Int)\nfun f(b: Box?): Int { b?.n = throw IllegalStateException() }",
            // Same bug with a Nothing-returning RHS call.
            "fun fail(): Nothing = throw IllegalStateException()\nclass Box(var n: Int)\nfun f(b: Box?): Int { b?.n = fail() }",
            // Nested `?.` chain.
            "class Box(var n: Int) { val inner: Box get() = this }\nfun f(b: Box?): Int { b?.inner?.n = return 1 }",
            // `?.` guards the index *and* the value of an indexed assignment.
            "class Box(val arr: IntArray)\nfun f(b: Box?): Int { b?.arr[0] = return 1 }",
            // Multi-index chain stays inside the same safe navigation.
            "class Box(val arr: Array<IntArray>)\nfun f(b: Box?): Int { b?.arr[0][1] = return 1 }",
            // Guarded indexed read.
            "class Box(val arr: IntArray)\nfun f(b: Box?): Int { b?.arr[return 1] }",
            // kotlinc keeps the conservative verdict even when the receiver
            // can provably not be null.
            "class Box(var n: Int)\nfun f(b: Box): Int { b?.n = return 1 }",
            "class Box(var n: Int)\nfun f(c: Box?): Int { (c ?: return 2)?.n = return 1 }",
        ]
        let ctx = try semaContext(from: sources.enumerated().map { index, source in
            "package sample\(index)\n\(source)"
        }, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)
        for index in sources.indices {
            let diagnostics = diagnosticsForPath(ctx.options.inputs[index], in: ctx)
            assertHasDiagnostic("KSWIFTK-SEMA-0469", in: diagnostics)
        }
    }

    @Test func testNonGuardedAssignmentsKeepRequiringCompletion() throws {
        // `!!` breaks the `?.` guard: the null path fails at the `!!` instead
        // of skipping the tail, so the function can never complete normally
        // and no missing return is reported — kotlinc accepts these.
        let acceptedSources = [
            "class Box(val arr: IntArray)\nfun f(b: Box?): Int { b?.arr!![0] = return 1 }",
            "class Box(var n: Int)\nfun f(b: Box?): Int { b!!.n = return 1 }",
            // Guarded assignment inside a conditional branch followed by a
            // real return is fine.
            "class Box(var n: Int)\nfun f(b: Box?, flag: Boolean): Int { if (flag) { b?.n = return 1 }; return 2 }",
            // Plain safe assignment plus explicit return stays accepted.
            "class Box(var n: Int)\nfun f(b: Box?): Int { b?.n = 5; return 0 }",
        ]
        let ctx = try semaContext(from: acceptedSources.enumerated().map { index, source in
            "package sample\(index)\n\(source)"
        }, includeStdlib: true)
        for index in acceptedSources.indices {
            let diagnostics = diagnosticsForPath(ctx.options.inputs[index], in: ctx)
            #expect(!diagnostics.hasError, "got: \(diagnostics)")
        }
    }
}

@Suite
struct SafeLetGenericElvisInferenceTests {
    @Test
    func genericSafeLetResultJoinsWithElvisFallbackTypeParameter() throws {
        TestStdlibCache.shared.prepare()
        let sources = [
            """
            package safeLetElvisGenericResult
            interface Enc<T> {
                fun decode(name: String, value: String): T
                fun empty(name: String): T
            }
            abstract class At<T>(val encoder: Enc<T>) {
                open operator fun get(m: MutableMap<String, String>, name: String): T =
                    m[name]?.let { encoder.decode(name, it) } ?: encoder.empty(name)
            }
            """,
            """
            package safeLetElvisUnrelatedTypes
            fun <T> reject(value: String?, fallback: T): T = value ?: fallback
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(
                inputs: paths,
                emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: true
            )
            #expect(ctx.options.stdlibLibraryPath != nil)
            try runSema(ctx)
            let positiveDiagnostics = diagnosticsForPath(paths[0], in: ctx)
            assertNoDiagnostic("KSWIFTK-TYPE-0001", in: positiveDiagnostics)
            #expect(positiveDiagnostics.filter { $0.severity == .error }.isEmpty,
                    "got: \(positiveDiagnostics.filter { $0.severity == .error }.map { "\($0.code): \($0.message)" })")
            assertHasDiagnostic("KSWIFTK-SEMA-0469", in: diagnosticsForPath(paths[1], in: ctx))
        }
    }
}
#endif
