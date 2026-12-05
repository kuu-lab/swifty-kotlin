#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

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
        let ctx = makeContextFromSource("""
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
        try runSema(ctx)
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
        let ctx = makeContextFromSource("""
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
        try runSema(ctx)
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
        let ctx = makeContextFromSource("""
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
        try runSema(ctx)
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
#endif
