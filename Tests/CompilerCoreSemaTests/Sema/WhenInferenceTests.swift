#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

/// `when` exhaustiveness over locals whose value is statically known.
/// kotlinc narrows non-null enum/sealed subjects through data flow but
/// keeps requiring the full case set for Boolean and nullable subjects.
@Suite
struct WhenDataFlowExhaustivenessTests {
    @Test func testEnumEntryConstantLocalIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            val e = E.A
            when (e) { E.A -> println(1) }
            val x = when (e) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testVarWithUnmodifiedConstantIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            var v = E.A
            val x = when (v) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testBooleanConstantLocalStillRequiresFullCaseSet() throws {
        let source = """
        fun test() {
            val b = true
            val x = when (b) { true -> 1 }
            var c = false
            c = true
            val y = when (c) { true -> 1 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0004", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0004"
        }.count == 2, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testNullableSubjectStillRequiresFullCaseSet() throws {
        let source = """
        enum class E { A, B }
        fun test() {
            val e: E? = E.A
            val x = when (e) { E.A -> 1 }
            val n: E? = null
            val y = when (n) { null -> 1 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0004", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0004"
        }.count == 2, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testUnknownSubjectsStillRejected() throws {
        let sources = [
            "enum class E { A, B }\nfun test(e: E) = when (e) { E.A -> 1 }",
            "enum class E { A, B }\nfun test() { val e: E = E.A; val x = when (e) { E.A -> 1 } }",
            "enum class E { A, B }\nfun test() { var v: E = E.A; val x = when (v) { E.A -> 1 } }",
            """
            enum class E { A, B }
            fun read(): E = E.B
            fun test() { var u = E.A; u = read(); val x = when (u) { E.A -> 1 } }
            """,
            """
            enum class E { A, B }
            fun test() { var v = E.A; v = E.B; val x = when (v) { E.A -> 1 } }
            """,
            """
            enum class E { A, B }
            fun test(c: Boolean) { var w = E.A; if (c) w = E.B; val x = when (w) { E.A -> 1 } }
            """,
        ]
        let packagedSources = sources.enumerated().map { "package value\($0.offset)\n\($0.element)" }
        try withTemporaryFiles(contents: packagedSources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                #expect(diagnostics.filter { $0.code == "KSWIFTK-SEMA-0004" }.count == 1)
            }
        }
    }

    @Test func testReassignmentAndBranchJoinKeepNarrowing() throws {
        let source = """
        enum class E { A, B }
        fun test(c: Boolean) {
            var v = E.A
            v = E.A
            val a = when (v) { E.A -> 1 }
            var m = E.A
            if (c) { m = E.A } else { m = E.B }
            val b = when (m) { E.A -> 1; E.B -> 2 }
            var x = E.A
            if (c) { x = E.A }
            val d = when (x) { E.A -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testStandaloneAssignmentNarrowsSingletons() throws {
        let source = """
        enum class E { A, B }
        sealed class S { object O1 : S(); object O2 : S() }
        fun read(): E? = E.B
        fun readE(): E = E.B
        fun readS(): S = S.O2
        fun test() {
            val e: E
            e = E.A
            val a = when (e) { E.A -> 1 }
            var n: E? = read()
            n = E.A
            val b = when (n) { E.A -> 1 }
            var z: E? = E.A
            z = null
            val c = when (z) { null -> 1 }
            var s: S = readS()
            s = S.O1
            val d = when (s) { S.O1 -> 1 }
            var v = E.A
            v = readE()
            v = E.B
            val f = when (v) { E.B -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testNullableEqualityNarrowingIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test(e: E?): Int {
            if (e == E.A) return 0
            return when (e) { E.B -> 1; null -> 2 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testEqualityNarrowedEnumSubjectIsExhaustive() throws {
        let source = """
        enum class E { A, B }
        fun test(e: E) {
            if (e == E.A) {
                val x = when (e) { E.A -> 1 }
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    // KUU-4024: `is T` + `null` covers the whole `T?` domain, so a `when`
    // over a nullable subject is exhaustive without `else`; a covering
    // check alone suffices on a non-null subject, and `is T?` covers
    // `T?` (null included) by itself — matching kotlinc.
    @Test func testNullableSubjectExhaustedByIsCheckAndNullBranch() throws {
        let source = """
        enum class E { A, B }
        sealed class S { object O1 : S(); object O2 : S() }
        fun takesInt(x: Int) = x
        fun test(n: Int?, s: String?, e: E?, b: Boolean?, ss: S?, a: Any?) {
            val r1 = when (n) { is Int -> 1; null -> 0 }
            val r2 = when (s) { is String -> 1; null -> 0 }
            val r3 = when (e) { is E -> 1; null -> 0 }
            val r4 = when (b) { is Boolean -> 1; null -> 0 }
            val r5 = when (ss) { is S -> 1; null -> 0 }
            val r6 = when (a) { is Any -> 1; null -> 0 }
            val r7 = when (n) { is Number -> 1; null -> 0 }
            val r8 = when (n) { is Int? -> 1 }
            val r9 = when (n) { null -> 0; is Int -> takesInt(n) }
        }
        fun <T> generic(x: T?) = when (x) { is Any -> 1; null -> 0 }
        fun <T : Any> nonNullBound(x: T) = when (x) { is Any -> 1 }
        fun <T : Int?> intBound(x: T) = when (x) { is Int -> 1; null -> 0 }
        fun testNonNull(i: Int, anyV: Any) {
            val r1 = when (i) { is Int -> 1 }
            val r2 = when (anyV) { is Any -> 1 }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    // KUU-4024: the same coverage must not over-accept — `is T` without a
    // `null` branch leaves `T?`'s null uncovered, `is X` for a disjoint X
    // covers nothing, and a guarded `is` branch cannot be counted.
    @Test func testNullableSubjectStillRejectsIncompleteIsCoverage() throws {
        let source = """
        enum class E { A, B }
        fun test(n: Int?, a: Any?, e: E?, c: Boolean) {
            val r1 = when (n) { is Int -> 1 }
            val r2 = when (a) { is Int -> 1; null -> 0 }
            val r3 = when (n) { is String? -> 1 }
            val r4 = when (n) { is Int if c -> 1; null -> 0 }
            val r5 = when (e) { E.A -> 1; null -> 0 }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0004", atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0004"
        }.count == 5, "Got: \(ctx.diagnostics.diagnostics)")
    }
    @Test func testCoverageInputSelectionRespectsAliasesAndGuards() throws {
        let source = """
        enum class Color { RED, BLUE }
        typealias ColorAlias = Color
        sealed interface Shape
        class Circle : Shape
        class Square : Shape
        typealias CircleAlias = Circle
        sealed interface Node
        interface Tag
        class Leaf : Node, Tag
        object End : Node
        fun test(color: Color?, shape: Shape, node: Node, flag: Boolean, guard: Boolean) {
            val byEnum = when (color) { ColorAlias.RED -> 1; ColorAlias.BLUE -> 2; null -> 0 }
            val byType = when (shape) { is CircleAlias -> 1; is Square -> 2 }
            val byNegatedType = when (node) { !is Tag -> 1; is Tag -> 2 }
            val byGuardedType = when (node) { is Tag if guard -> 1; End -> 2 }
            val byGuard = when (flag) { true if guard -> 1; false -> 0 }
        }
        """
        let ctx = try semaContext(
            from: source,
            expecting: [
                .anySeverity("KSWIFTK-SEMA-0004", atLeast: true),
                .anySeverity("KSWIFTK-SEMA-0071", containing: "Missing branches: Leaf.", atLeast: true),
            ],
            includeStdlib: false
        )
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0004"
        }.count == 1, "Got: \(ctx.diagnostics.diagnostics)")
        #expect(ctx.diagnostics.diagnostics.filter {
            $0.code == "KSWIFTK-SEMA-0071"
        }.contains { $0.message.contains("Missing branches: Leaf.") }, "Got: \(ctx.diagnostics.diagnostics)")
    }

}

@Suite
struct WhenConditionKeyTests {
    private func conditionLists(in ctx: CompilationContext) throws -> [[ExprID]] {
        let ast = try #require(ctx.ast)
        let path = try #require(ctx.options.inputs.first)
        return allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            if case .whenExpr = expr { return true }
            return false
        }.compactMap { id in
            guard case let .whenExpr(_, branches, _, _) = ast.arena.expr(id) else { return nil }
            return branches.flatMap(\.conditions)
        }
    }

    private func subject(for condition: ExprID, in ast: ASTModule) -> ExprID? {
        for case let .whenExpr(subject, branches, _, _) in ast.arena.exprs
            where branches.contains(where: { $0.conditions.contains(condition) })
        {
            return subject
        }
        return nil
    }

    private func key(for id: ExprID, in ctx: CompilationContext) throws -> WhenConditionKey? {
        let ast = try #require(ctx.ast)
        return whenConditionKey(
            for: id, subject: subject(for: id, in: ast), ast: ast, sema: try #require(ctx.sema)
        )
    }

    private func deduplicated(_ conditions: [ExprID], in ctx: CompilationContext) throws -> [ExprID] {
        let ast = try #require(ctx.ast)
        return deduplicateWhenConditions(
            conditions, subject: conditions.first.flatMap { subject(for: $0, in: ast) },
            ast: ast, sema: try #require(ctx.sema)
        )
    }

    @Test func inheritedPropertiesOnDistinctObjectsHaveDistinctKeys() throws {
        let ctx = try semaContext(from: """
        open class M(val value: String) {
            object Get : M("GET")
            object Post : M("POST")
            companion object {
                fun parse(method: String): M = when (method) {
                    Get.value -> Get
                    Post.value -> Post
                    else -> M(method)
                }
            }
        }
        fun supported(method: String): Boolean = when (method) {
            M.Get.value, M.Post.value -> true
            else -> false
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertNoDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0073", in: ctx)

        let lists = try conditionLists(in: ctx)
        #expect(lists.count == 2)
        let sema = try #require(ctx.sema)
        for conditions in lists {
            #expect(conditions.count == 2)
            let first = try #require(conditions.first)
            let last = try #require(conditions.last)
            #expect(sema.bindings.identifierSymbols[first] == sema.bindings.identifierSymbols[last])
            let firstKey = try #require(try key(for: first, in: ctx))
            let lastKey = try #require(try key(for: last, in: ctx))
            #expect(firstKey != lastKey)
            #expect(try deduplicated(conditions, in: ctx) == conditions)
        }
    }

    @Test func distinctLocalAndNestedPropertyReceiversAreNotDeduplicated() throws {
        let ctx = try semaContext(from: """
        class M(val value: String)
        class Holder(val method: M)
        fun direct(x: String, left: M, right: M): Int = when (x) {
            left.value -> 1
            right.value -> 2
            else -> 0
        }
        fun nested(x: String, left: Holder, right: Holder): Int = when (x) {
            left.method.value, right.method.value -> 1
            else -> 0
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertNoDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0073", in: ctx)

        let lists = try conditionLists(in: ctx)
        #expect(lists.count == 2)
        for conditions in lists {
            #expect(conditions.count == 2)
            let keys = try conditions.map { try #require(try key(for: $0, in: ctx)) }
            #expect(Set(keys).count == 2)
            #expect(try deduplicated(conditions, in: ctx) == conditions)
        }
    }

    @Test func repeatedPropertyOnSameReceiverStillReportsDuplicates() throws {
        let ctx = makeContextFromSource("""
        open class M(val value: String) {
            object Get : M("GET")
        }
        fun classify(x: String): Int = when (x) {
            M.Get.value, M.Get.value -> 1
            M.Get.value -> 2
            else -> 0
        }
        """, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertHasDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0073", in: ctx)

        let conditions = try #require(conditionLists(in: ctx).first)
        #expect(conditions.count == 3)
        #expect(try deduplicated(conditions, in: ctx) == [conditions[0]])
    }

    @Test(arguments: [
        """
        import Color.Red
        enum class Color { Red, Blue }
        fun classify(x: Color): Int = when (x) {
            Color.Red, Red -> 1
            Color.Red -> 2
            else -> 0
        }
        """,
        """
        import State.Ready
        sealed class State {
            object Ready : State()
        }
        fun classify(x: State): Int = when (x) {
            State.Ready, Ready -> 1
            State.Ready -> 2
            else -> 0
        }
        """,
        """
        import Tokens.value
        object Tokens { const val value: String = "GET" }
        fun classify(x: String): Int = when (x) {
            Tokens.value, value -> 1
            Tokens.value -> 2
            else -> 0
        }
        """,
        """
        package codes
        const val ready: String = "ready"
        fun classify(x: String): Int = when (x) {
            codes.ready, ready -> 1
            codes.ready -> 2
            else -> 0
        }
        """,
    ])
    func qualifiedAndImportedSingletonValuesKeepSymbolIdentity(source: String) throws {
        let ctx = makeContextFromSource(source, includeStdlib: false)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertHasDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
        assertHasDiagnostic("KSWIFTK-SEMA-0073", in: ctx)

        let conditions = try #require(conditionLists(in: ctx).first)
        #expect(conditions.count == 3)
        let keys = try conditions.map { try #require(try key(for: $0, in: ctx)) }
        #expect(Set(keys).count == 1)
    }

    @Test func arbitraryReceiverExpressionsAndCallsHaveNoCanonicalKey() throws {
        let ctx = try semaContext(from: """
        class M(val value: String)
        fun method(value: String): M = M(value)
        object Factory {
            fun next(): String = "GET"
        }
        fun classify(x: String): Int = when (x) {
            method("GET").value, method("POST").value -> 1
            Factory.next(), Factory.next() -> 2
            else -> 0
        }
        """, includeStdlib: false)

        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
        assertNoDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0073", in: ctx)

        let conditions = try #require(conditionLists(in: ctx).first)
        #expect(conditions.count == 4)
        for condition in conditions {
            #expect(try key(for: condition, in: ctx) == nil)
        }
        #expect(try deduplicated(conditions, in: ctx) == conditions)
    }

    @Test func typeTestsUseResolvedTypeAndPolarity() throws {
        let ctx = try semaContext(from: """
        typealias Text = String
        fun classify(x: Any): Int = when (x) {
            is String, is Text, !is String -> 1
            else -> 0
        }
        """, includeStdlib: false)
        let conditions = try #require(conditionLists(in: ctx).first)
        try #require(conditions.count == 3)
        let keys = try conditions.map { try #require(try key(for: $0, in: ctx)) }
        #expect(keys[0] == keys[1])
        #expect(keys[0] != keys[2])
        #expect(try deduplicated(conditions, in: ctx) == [conditions[0], conditions[2]])
        assertHasDiagnostic("KSWIFTK-SEMA-0072", in: ctx)
    }

    @Test func repeatedReadsWithGettersAndDelegatesStayInEvaluationOrder() throws {
        let ctx = try kirContext(from: """
        class Counter {
            var count = 0
            val next: Int get() = ++count
        }
        class Delegate(val counter: Counter) {
            operator fun getValue(thisRef: Any?, property: Any?): Int = counter.next
        }
        val counter = Counter()
        val next: Int get() = counter.next
        fun classify(x: Int, counter: Counter): Int {
            val delegated by Delegate(counter)
            return when (x) {
                counter.next, next, delegated, counter.next, next, delegated -> 1
                else -> 0
            }
        }
        """, includeStdlib: false)
        let conditions = try #require(conditionLists(in: ctx).first)
        #expect(conditions.count == 6)
        for condition in conditions {
            #expect(try key(for: condition, in: ctx) == nil)
        }
        #expect(try deduplicated(conditions, in: ctx) == conditions)
        assertNoDiagnostic("KSWIFTK-SEMA-0072", in: ctx)

        let module = try #require(ctx.kir)
        let body = try findKIRFunctionBody(named: "classify", in: module, interner: ctx.interner)
        #expect(body.count { if case .binary(op: .equal, _, _, _) = $0 { true } else { false } } == 6)
    }

    @Test func distinctUTF16StringsAndOpaqueSubjectEqualityArePreserved() throws {
        let ctx = try kirContext(from: #"""
        fun strings(x: String): Int = when (x) {
            "\u00e9", "e\u0301", "\u00e9" -> 1
            else -> 0
        }
        fun opaque(x: Any, other: Any): Int = when (x) {
            other, other -> 1
            else -> 0
        }
        """#, includeStdlib: false)
        let lists = try conditionLists(in: ctx)
        try #require(lists.count == 2)
        let strings = try #require(lists.first { $0.count == 3 })
        let opaque = try #require(lists.first { $0.count == 2 })
        let keys = try strings.map { try #require(try key(for: $0, in: ctx)) }
        #expect(keys[0] != keys[1])
        #expect(keys[0] == keys[2])
        #expect(try deduplicated(strings, in: ctx) == Array(strings.prefix(2)))
        #expect(try deduplicated(opaque, in: ctx) == opaque)

        let module = try #require(ctx.kir)
        for name in ["strings", "opaque"] {
            let body = try findKIRFunctionBody(named: name, in: module, interner: ctx.interner)
            #expect(body.count { if case .binary(op: .equal, _, _, _) = $0 { true } else { false } } == 2)
        }
    }
}

@Suite
struct WhenLambdaTailInferenceTests {
    @Test
    func nonExhaustiveTailInfersUnitForLambdaAndGenericCall() throws {
        let source = """
        fun <T> invokeBlock(block: () -> T): T = block()

        fun infer() {
            val direct = direct@{ when (1) { 1 -> 42 } }
            val directUnit: () -> Unit = direct
            val throughCall = invokeBlock throughCall@{ when (1) { 1 -> 42 } }
            val callUnit: Unit = throughCall
            val exhaustive = exhaustive@{ when (true) { true -> 3; false -> 4 } }
            val exhaustiveInt: () -> Int = exhaustive
            val nonTail = nonTail@{ when (1) { 1 -> 42 }; 5 }
            val nonTailInt: () -> Int = nonTail
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let expectedReturnTypes: [String: TypeID] = [
            "direct": sema.types.unitType,
            "throughCall": sema.types.unitType,
            "exhaustive": sema.types.intType,
            "nonTail": sema.types.intType,
        ]
        for (label, expectedReturnType) in expectedReturnTypes {
            let lambdas = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
                guard case let .lambdaLiteral(_, _, lambdaLabel?, _) = expr else { return false }
                return ctx.interner.resolve(lambdaLabel) == label
            }
            #expect(lambdas.count == 1, "Expected one lambda labeled \(label)")
            guard let lambda = lambdas.first,
                  let lambdaType = sema.bindings.exprType(for: lambda),
                  case let .functionType(function) = sema.types.kind(of: lambdaType)
            else {
                Issue.record("Expected a function type for lambda \(label)")
                continue
            }
            #expect(
                function.returnType == expectedReturnType,
                "Expected \(label) to return \(sema.types.renderType(expectedReturnType)), got \(sema.types.renderType(function.returnType))"
            )
        }
    }

    @Test
    func lambdaTailCarveOutPreservesExpressionAndExhaustivenessChecks() throws {
        let sources = [
            """
            fun infer() {
                val bad: () -> Int = { when (1) { 1 -> 42 } }
            }
            """,
            """
            fun infer() {
                val bad: () -> Int = { when { true -> 42 } }
            }
            """,
            """
            fun infer() {
                val bad = { (when (1) { 1 -> 42 }) }
            }
            """,
            """
            fun infer() {
                val bad = { when (true) { true -> 42 } }
            }
            """,
        ]

        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)

            // A `when` at a lambda tail is a statement in Kotlin regardless of
            // whether it carries a subject: it types as Unit, and the mismatch
            // surfaces on the lambda's return type rather than as an
            // exhaustiveness error (kotlinc reports
            // "return type mismatch: expected 'Int', actual 'Unit'").
            for index in 0 ... 1 {
                let explicitlyTypedErrors = diagnosticsForPath(paths[index], in: ctx).filter { $0.severity == .error }
                #expect(!explicitlyTypedErrors.isEmpty, "A Unit-valued lambda must not satisfy () -> Int")
                #expect(
                    !explicitlyTypedErrors.contains(where: { $0.code == "KSWIFTK-SEMA-0004" }),
                    "The lambda tail should be treated as a statement before its return type is checked: \(explicitlyTypedErrors)"
                )
            }

            for index in 2 ... 3 {
                let errors = diagnosticsForPath(paths[index], in: ctx).filter { $0.severity == .error }
                #expect(
                    errors.contains(where: { $0.code == "KSWIFTK-SEMA-0004" }),
                    "Case \(index) must still reject a non-exhaustive expression: \(errors)"
                )
            }
        }
    }
}
#endif
