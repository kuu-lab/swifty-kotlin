@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

/// kotlinc requires the `operator` modifier on functions used through
/// operator syntax (`get`/`set`/`componentN`/`compareTo` conventions).
/// The indexed-get/set, destructuring, and comparison resolution paths used
/// to admit members that merely shared the convention name (KUU-2995).
@Suite
struct OperatorConventionModifierTests {
    @Test
    func indexedGetWithoutOperatorIsRejected() throws {
        let source = """
        class C { fun get(i: Int) = 1 }
        fun probe(): Int = C()[0]
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func indexedSetWithoutOperatorIsRejected() throws {
        let source = """
        class C { fun set(i: Int, v: Int) {} }
        fun probe() { C()[0] = 1 }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func indexedCompoundAssignWithoutOperatorGetIsRejected() throws {
        let source = """
        class C { fun get(i: Int) = 0; operator fun set(i: Int, v: Int) {} }
        fun probe() { C()[0] += 1 }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func indexedCompoundAssignWithoutOperatorSetIsRejected() throws {
        let source = """
        class C { operator fun get(i: Int) = 0; fun set(i: Int, v: Int) {} }
        fun probe() { C()[0] += 1 }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func destructuringComponentWithoutOperatorIsRejected() throws {
        let source = """
        class C { fun component1() = 1 }
        fun probe(): Int { val (a) = C(); return a }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func compareToWithoutOperatorIsRejectedForAllComparisonOperators() throws {
        for op in ["<", "<=", ">", ">="] {
            let source = """
            class C { fun compareTo(o: C) = 1 }
            fun probe(): Boolean = C() \(op) C()
            """
            let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0432", atLeast: true)], includeStdlib: true)
            assertHasDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
            #expect(ctx.diagnostics.hasError, "\(op) should be rejected")
        }
    }

    @Test
    func operatorDeclaredConventionsStillCompile() throws {
        let source = """
        class C {
            operator fun get(i: Int) = i
            operator fun set(i: Int, v: Int) {}
            operator fun component1() = 1
            operator fun compareTo(o: C) = 0
        }
        fun probe(): Int {
            C()[0] = 1
            val (a) = C()
            return if (C() < C()) C()[0] + a else a
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func overrideInheritingOperatorRemainsUsableAsOperator() throws {
        let source = """
        interface I {
            operator fun get(i: Int): Int
            operator fun compareTo(o: I): Int
        }
        class C : I {
            override fun get(i: Int) = i
            override fun compareTo(o: I) = 0
        }
        fun probe(): Int = if (C() < C()) C()[0] else C()[1]
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func directCallsToConventionNamedFunctionsStayLegal() throws {
        let source = """
        class C {
            fun get(i: Int) = i
            fun set(i: Int, v: Int) {}
            fun component1() = 1
            fun compareTo(o: C) = 0
        }
        fun probe(): Int {
            C().set(0, 1)
            return C().get(0) + C().component1() + C().compareTo(C())
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func builtinIndexedAccessAndComparisonsStayLegal() throws {
        let source = """
        fun probe(): Int {
            val a = IntArray(2)
            a[0] = 1
            val s = "a" < "b"
            val n = 1 < 2
            return if (s && n) a[0] else 0
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func thisCompoundAssignResolvesPlusAssignOnReceiver() throws {
        // `this += x` in an extension body targets `plusAssign` on the
        // receiver — `this` is never assignable so no writeback is needed.
        // Used by ktor-utils' `Digest.build(bytes:)` extension.
        let source = """
        class C {
            var total: Int = 0
            operator fun plusAssign(x: Int) { total += x }
        }
        fun C.addAndReturn(x: Int): Int {
            this += x
            return total
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func thisCompoundAssignInsideReceiverLambda() throws {
        // KUU-4099: `this += x` as the only statement of an apply/with/run
        // lambda desugars to `plusAssign` on the receiver. The desugared
        // blockExpr must classify as a statement so the lambda body is not
        // reparsed as a bare `this` expression (which reported PARSE-0018).
        let source = """
        fun main() {
            val l = mutableListOf(1)
            l.apply { this += 2 }
            l.apply { this@apply += 3 }
            l.run { this += 4 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func thisCompoundAssignInsideMultiStatementLambda() throws {
        let source = """
        fun main() {
            val l = mutableListOf(1)
            l.apply { this += 2; this += 3 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func thisCompoundAssignWithoutPlusAssignIsRejected() throws {
        // kotlinc rejects `this += x` when the receiver has no applicable
        // plusAssign — `this` is never assignable so the `a = a + b`
        // fallback cannot apply.
        let source = """
        class Box { var v = 0 }
        fun main() {
            Box().apply { this += 1 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }

    @Test
    func safeCallCompoundAssignAsOnlyLambdaStatement() throws {
        // Same desugar-classification hole as `this += x`: `b?.v += x`
        // wraps the conditional assignment in a blockExpr that must count
        // as a statement inside a single-statement lambda body.
        let source = """
        class B { var v = 0 }
        fun main() {
            val b: B? = B()
            run { b?.v += 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func nullAssertedIndexedCompoundAssignCompiles() throws {
        // `map[key]!! += v` — `get` returns `V?`, so the compound assign must
        // read through the `!!` non-null type. Used by ktor-http's
        // RegexParserGenerator.
        let source = """
        fun MutableMap<String, MutableList<Int>>.add(key: String, value: Int) {
            this[key]!! += value
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [
        "operator fun plus(o: C, x: Int) = 1",
        "operator fun minus(o: C, x: Int) = 1",
        "operator fun unaryPlus(a: Int) = 1",
        "operator fun unaryMinus(a: Int) = 1",
        "operator fun not(a: Int) = false",
        "operator fun component1(a: Int) = 1",
        "operator fun component2(a: Int) = 1",
        "operator fun compareTo(a: Int, b: Int) = 0",
        "operator fun contains(a: Int, b: Int) = false",
        "operator fun iterator(a: Int) = a",
        "operator fun next(a: Int) = a",
        "operator fun hasNext(a: Int) = false",
        "operator fun get() = 0",
        "operator fun set(i: Int) {}",
        "operator fun plusAssign(a: Int, b: Int) {}",
        "operator fun equals(a: Int, b: Int) = false",
    ])
    func operatorArityMismatchIsRejected(member: String) throws {
        let source = """
        class C {
            \(member)
        }
        fun main() {}
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0439", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
        #expect(ctx.diagnostics.hasError)
    }

    @Test(arguments: [
        "operator fun plus(o: C) = 1",
        "operator fun unaryPlus() = 1",
        "operator fun inc() = C()",
        "operator fun inc(a: Int) = C()",
        "operator fun dec(a: Int) = C()",
        "operator fun component1() = 1",
        "operator fun compareTo(o: C) = 0",
        "operator fun contains(x: Int) = false",
        "operator fun get(i: Int) = i",
        "operator fun get(i: Int, j: Int) = i",
        "operator fun get(i: Int, j: Int, k: Int) = i",
        "operator fun set(i: Int, v: Int) {}",
        "operator fun set(i: Int, j: Int, v: Int) {}",
        "operator fun invoke() = 0",
        "operator fun invoke(a: Int, b: Int, c: Int) = 0",
        "operator fun plusAssign(x: Int) {}",
        "operator fun rangeTo(o: C) = o",
        "operator fun minus(o: C) = 1",
    ])
    func matchingOperatorArityIsAccepted(member: String) throws {
        let source = """
        class C {
            \(member)
        }
        fun main() {}
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func containsOperatorCanCoexistWithDefaultedOverload() throws {
        let source = """
        class Haystack
        operator fun Haystack.contains(value: Int): Boolean = contains(value, false)
        fun Haystack.contains(value: Int, ignoreCase: Boolean = false): Boolean = ignoreCase
        fun operatorCall(haystack: Haystack): Boolean = 1 in haystack
        fun directCall(haystack: Haystack): Boolean = haystack.contains(1)
        fun explicitCall(haystack: Haystack): Boolean = haystack.contains(1, true)
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func localOperatorFunctionArityMismatchIsRejected() throws {
        let source = """
        fun main() {
            operator fun unaryPlus(a: Int) = a
            operator fun String.times(n: Int, m: Int) = n
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0439", atLeast: true)], includeStdlib: true)
        let arityErrors = ctx.diagnostics.diagnostics.filter { $0.code == "KSWIFTK-SEMA-0439" }
        #expect(arityErrors.count == 2, "\(ctx.diagnostics.diagnostics)")
    }

    /// KUU-3804: `operator` functions are members of an anonymous `object`
    /// used as a `by` delegate expression, so `memberOrExtension` eligibility
    /// holds. The property delegate-body fallback must not re-parse the object
    /// body as a statement block, where the same members read as ineligible
    /// local functions.
    @Test
    func operatorMembersOnAnonymousObjectDelegateExpressionAreAccepted() throws {
        let source = """
        import kotlin.reflect.*

        var x: String by object {
            operator fun getValue(t: Any?, p: KProperty<*>): String = ""
            operator fun setValue(t: Any?, p: KProperty<*>, v: String) {}
        }
        class C {
            var y: String by object {
                operator fun getValue(t: Any?, p: KProperty<*>): String = ""
                operator fun setValue(t: Any?, p: KProperty<*>, v: String) {}
            }
        }
        fun main() {}
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0439", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test
    func dataClassDestructuringStaysLegal() throws {
        let source = """
        data class P(val x: Int, val y: Int)
        fun probe(): Int { val (a, b) = P(1, 2); return a + b }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        assertNoDiagnostic("KSWIFTK-SEMA-0432", in: ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct OperatorExtensionScopeTests {
    @Test(arguments: [false, true])
    func unrelatedReceiverFallsThroughToDefaultImportedMapOperator(useArtifact: Bool) throws {
        try withTemporaryFile(contents: """
        class Counter
        operator fun Counter.plusAssign(value: Int) {}
        fun main() {
            val scope = mutableMapOf<String, Boolean>()
            scope += "x" to true
            println(scope["x"])
        }
        """) { path in
            if useArtifact { TestStdlibCache.shared.prepare() }
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact
            )
            try runSema(ctx)
            try requireNoErrors(ctx)
            let (sema, callee) = try compoundAssignmentCallee(in: ctx)
            let symbol = try #require(sema.symbols.symbol(callee))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "plusAssign"])
            if !useArtifact {
                #expect(sema.symbols.isSourceBackedSymbol(callee))
                #expect(!symbol.flags.contains(.synthetic))
            }
        }
    }

    @Test(arguments: [false, true])
    func applicableUserExtensionKeepsPriority(useArtifact: Bool) throws {
        try withTemporaryFile(contents: """
        operator fun MutableMap<String, Boolean>.plusAssign(value: Pair<String, Boolean>) {
            put(value.first, value.second)
        }
        fun main() {
            val scope = mutableMapOf<String, Boolean>()
            scope += "x" to true
        }
        """) { path in
            if useArtifact { TestStdlibCache.shared.prepare() }
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact
            )
            try runSema(ctx)
            try requireNoErrors(ctx)
            let (sema, callee) = try compoundAssignmentCallee(in: ctx)
            let file = try #require(sema.symbols.sourceFileID(for: callee))
            #expect(ctx.sourceManager.origin(of: file) == .user)
        }
    }

    @Test
    func memberOperatorKeepsPriorityOverExtension() throws {
        let ctx = try semaContext(from: """
        class Counter { operator fun plusAssign(value: Int) {} }
        operator fun Counter.plusAssign(value: Int) {}
        fun main() { val scope = Counter(); scope += 1 }
        """, includeStdlib: true)
        try requireNoErrors(ctx)
        let (sema, callee) = try compoundAssignmentCallee(in: ctx)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["Counter", "plusAssign"])
    }

    @Test
    func unrelatedLocalExtensionFallsThroughToPackageBeforeDefaultImport() throws {
        let ctx = try semaContext(from: """
        class Counter
        operator fun MutableMap<String, Boolean>.plusAssign(value: Pair<String, Boolean>) {
            put(value.first, value.second)
        }
        fun main() {
            operator fun Counter.plusAssign(value: Int) {}
            val scope = mutableMapOf<String, Boolean>()
            scope += "x" to true
        }
        """, includeStdlib: true)
        try requireNoErrors(ctx)
        let (sema, callee) = try compoundAssignmentCallee(in: ctx)
        let symbol = try #require(sema.symbols.symbol(callee))
        #expect(symbol.fqName.map(ctx.interner.resolve) == ["plusAssign"])
    }

    @Test(arguments: [
        "fun Counter.plusAssign(value: Int) {}",
        "operator fun Counter.plusAssign(value: Int): Int = value",
        "operator fun Counter.plus(value: Int): Counter = this",
        "operator fun Counter.plus(value: Int): String = \"wrong\"",
    ])
    func invalidAssignmentRemainsRejected(declaration: String) throws {
        let ctx = try semaContext(from: """
        class Counter
        \(declaration)
        fun main() { val scope = Counter(); scope += 1 }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError, "Expected invalid compound assignment to be rejected")
    }

    @Test
    func extensionWithoutImportIsNotRecoveredByShortName() throws {
        let ctx = try semaContext(
            from: [
            "package other; operator fun MutableMap<String, Boolean>.plusAssign(value: Int) {}",
            """
            class Counter
            operator fun Counter.plusAssign(value: Int) {}
            fun main() { val scope = mutableMapOf<String, Boolean>(); scope += 1 }
            """,
        ],
            expecting: [.error(atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: false
        )
        #expect(ctx.diagnostics.hasError, "An unimported extension must not become an operator candidate")
    }

    @Test(arguments: [false, true])
    func inapplicableUserPlusExtensionFallsThroughToBundledStdlib(useArtifact: Bool) throws {
        // KUU-4462: a file-level `List<M>.plus(module: M)` extension rejects a
        // `List<M>` argument, so `list + list` must keep resolving to the
        // bundled `Iterable.plus(elements:)` overloads instead of failing
        // with an argument mismatch.
        try withTemporaryFile(contents: """
        class M(val name: String) {
            operator fun plus(modules: List<M>) = listOf(this) + modules
        }
        operator fun List<M>.plus(module: M): List<M> = this + listOf(module)
        fun main() {
            val ms = listOf(M("a"))
            val merged = ms + listOf(M("b"))
            println(merged.map { it.name })
        }
        """) { path in
            if useArtifact { TestStdlibCache.shared.prepare() }
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable, includeStdlib: true, allowDefaultStdlibLibrary: useArtifact
            )
            try runSema(ctx)
            try requireNoErrors(ctx)
            let sema = try #require(ctx.sema)
            for exprID in userBinaryPlusExprIDs(in: ctx) {
                let callee = try #require(sema.bindings.callBinding(for: exprID)?.chosenCallee)
                let symbol = try #require(sema.symbols.symbol(callee))
                #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "collections", "plus"])
            }
        }
    }

    @Test
    func applicableUserPlusExtensionKeepsPriorityOverStdlib() throws {
        let ctx = try semaContext(from: """
        class M(val name: String)
        operator fun List<M>.plus(module: M): List<M> = this + listOf(module)
        fun main() {
            val ms = listOf(M("a"))
            val single = ms + M("b")
            println(single.map { it.name })
        }
        """, includeStdlib: true)
        try requireNoErrors(ctx)
        let sema = try #require(ctx.sema)
        // `ms + M("b")` is the only `+` whose RHS is not a `listOf` call: the
        // user extension is applicable there and must win over the bundled
        // `plus(element:)` overload.
        let elementPlus = try #require(userBinaryPlusExprIDs(in: ctx).first { exprID in
            guard let ast = ctx.ast,
                  let binaryExpr = ast.arena.expr(exprID),
                  case let .binary(_, _, rhs, _) = binaryExpr,
                  let rhsExpr = ast.arena.expr(rhs),
                  case let .call(callee: calleeExpr, _, _, _) = rhsExpr,
                  let calleeExprNode = ast.arena.expr(calleeExpr),
                  case let .nameRef(name, _) = calleeExprNode
            else { return false }
            return ctx.interner.resolve(name) != "listOf"
        })
        let callee = try #require(sema.bindings.callBinding(for: elementPlus)?.chosenCallee)
        let file = try #require(sema.symbols.sourceFileID(for: callee))
        #expect(ctx.sourceManager.origin(of: file) == .user)
    }

    private func requireNoErrors(_ ctx: CompilationContext) throws {
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
            .map { "\($0.code): \($0.message)" }
        try #require(errors.isEmpty, "\(errors)")
    }

    private func compoundAssignmentCallee(in ctx: CompilationContext) throws -> (SemaModule, SymbolID) {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let assignment = try #require(firstExprID(in: ast) { _, expr in
            guard case let .compoundAssign(_, name, _, range) = expr,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return false }
            return ctx.interner.resolve(name) == "scope"
        })
        let callee = try #require(sema.bindings.callBinding(for: assignment)?.chosenCallee)
        return (sema, callee)
    }

    private func userBinaryPlusExprIDs(in ctx: CompilationContext) -> [ExprID] {
        guard let ast = ctx.ast else { return [] }
        return ast.arena.exprs.indices.compactMap { index in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  case let .binary(op, _, _, range) = expr,
                  op == .add,
                  ctx.sourceManager.origin(of: range.start.file) == .user
            else { return nil }
            return exprID
        }
    }
}
