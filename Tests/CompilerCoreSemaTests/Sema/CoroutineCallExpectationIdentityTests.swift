@testable import CompilerCore
import Testing
@testable import CompilerTestSupport
@Suite
struct CoroutineCallExpectationIdentityTests {
    @Test
    func userCoroutineNamedFunctionsInferOrdinaryCapturingLambdas() throws {
        let ctx = try semaContext(from: """
        package sample
        fun withContext(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeout(marker: Int, block: () -> Int): Int = marker + block()
        fun withTimeoutOrNull(marker: Int, block: () -> Int): Int = marker + block()
        inline fun withContext(marker: Long, block: () -> Int): Int = marker.toInt() + block()
        fun userContext(x: Int): Int = withContext(1) { x }
        fun userTimeout(x: Int): Int = withTimeout(1) { x }
        fun userTimeoutNull(x: Int): Int = withTimeoutOrNull(1) { x }
        fun userInline(x: Int): Int = withContext(1L) { x }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let names = Set(["withContext", "withTimeout", "withTimeoutOrNull"].map(ctx.interner.intern))
        var checked = 0
        for i in ast.arena.exprs.indices {
            let id = ExprID(rawValue: Int32(i))
            guard case let .call(callee, _, args, _) = ast.arena.expr(id),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  names.contains(name), args.count == 2
            else { continue }
            let selected = try #require(sema.bindings.callBindings[id]?.chosenCallee)
            #expect(sema.symbols.symbol(selected)?.fqName == [ctx.interner.intern("sample"), name])
            let lambdaType = try #require(sema.bindings.exprTypes[args[1].expr])
            guard case let .functionType(function) = sema.types.kind(of: lambdaType) else {
                Issue.record("Expected ordinary lambda")
                continue
            }
            #expect(!function.isSuspend)
            #expect(function.receiver == nil)
            #expect(function.returnType == sema.types.intType)
            checked += 1
        }
        #expect(checked == 4)
    }

    @Test(arguments: ["direct", "explicit", "qualified", "alias", "value", "canonical", "mixed"])
    func sameFQNameCoroutineOverloadsUseTheirDeclaredCallbackShape(form: String) throws {
        let provider = """
        package kotlinx.coroutines
        public fun withContext(marker: Int, block: () -> Int): Int = marker + block()
        """
        let ordinary = """
        fun ordinary(base: Int): Int = withContext(7) { base }
        """
        let canonical = """
        suspend fun actual(context: kotlin.coroutines.CoroutineContext): String =
            withContext(context) { "ok" }
        """
        let consumer: String
        switch form {
        case "direct":
            consumer = "import kotlinx.coroutines.*\n" + ordinary
        case "explicit":
            consumer = "import kotlinx.coroutines.withContext\n" + ordinary
        case "qualified":
            consumer = "fun ordinary(base: Int): Int = kotlinx.coroutines.withContext(7) { base }"
        case "alias":
            consumer = """
            import kotlinx.coroutines.withContext as choose
            fun ordinary(base: Int): Int = choose(7) { base }
            """
        case "value":
            consumer = """
            import kotlinx.coroutines.withContext
            fun ordinary(base: Int): Int {
                val block: () -> Int = { base }
                return withContext(7, block)
            }
            """
        case "canonical":
            consumer = "import kotlinx.coroutines.withContext\n" + canonical
        default:
            consumer = "import kotlinx.coroutines.*\n" + ordinary + "\n" + canonical
        }
        let ctx = try semaContext(from: [provider, consumer], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let path = ["kotlinx", "coroutines", "withContext"].map(ctx.interner.intern)
        let rows = sema.symbols.lookupAll(fqName: path).filter { sema.symbols.symbol($0)?.kind == .function }
        try #require(rows.count == 2)
        let ordinarySymbol = try #require(rows.first { sema.symbols.isSourceBackedSymbol($0) })
        let coroutineSymbol = try #require(rows.first { sema.symbols.isSyntheticStubSymbol($0) })
        let selected = sema.bindings.callBindings.values.map(\.chosenCallee)
        #expect(selected.contains(ordinarySymbol) == (form != "canonical"))
        #expect(selected.contains(coroutineSymbol) == (form == "canonical" || form == "mixed"))
        let scope = try #require(sema.symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "CoroutineScope"].map(ctx.interner.intern)))
        let expectedReceiver = nominalType(scope, types: sema.types)
        let lambdaTypes = ast.arena.exprs.indices.compactMap { i -> FunctionType? in
            let id = ExprID(rawValue: Int32(i))
            guard case .lambdaLiteral = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function
        }
        #expect(lambdaTypes.count == (form == "mixed" ? 2 : 1))
        if form != "canonical" {
            #expect(lambdaTypes.contains { !$0.isSuspend && $0.receiver == nil && $0.returnType == sema.types.intType })
        }
        if form == "canonical" || form == "mixed" {
            #expect(lambdaTypes.contains { $0.isSuspend && $0.receiver == expectedReceiver && $0.returnType == sema.types.stringType })
        }
    }

    @Test
    func sameFQNameCoroutineOverloadsRejectInapplicableLeadingArgument() throws {
        _ = try semaContext(from: [
            """
            package kotlinx.coroutines
            public fun withContext(marker: Int, block: () -> Int): Int = marker + block()
            """,
            """
            import kotlinx.coroutines.withContext
            fun invalid(base: Int): Int = withContext("bad") { base }
            """
        ], expecting: [.error("KSWIFTK-SEMA-0473")], includeStdlib: false)
    }

    @Test
    func authoredTimeoutCallbacksKeepTheirSuspendReceiverAndNullableResult() throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.withTimeout
        import kotlinx.coroutines.withTimeoutOrNull
        import kotlinx.coroutines.CoroutineScope
        suspend fun timed(): CoroutineScope = withTimeout(1000) { this }
        suspend fun nullableTimed(): CoroutineScope? = withTimeoutOrNull(1000) { this }
        suspend fun text(): String = withTimeout(1000L) { "ok" }
        suspend fun nullableText(): String? = withTimeoutOrNull(1000L) { null as String? }
        """, bundledStdlibFiles: ["kotlinx/coroutines/Timeout.kt", "kotlin/internal/Annotations.kt"])
        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let scope = try #require(sema.symbols.lookupNominal(fqName: ["kotlinx", "coroutines", "CoroutineScope"].map(ctx.interner.intern)))
        let scopeType = nominalType(scope, types: sema.types)
        var sourceRows: Set<SymbolID> = []
        for name in ["withTimeout", "withTimeoutOrNull"] {
            let path = ["kotlinx", "coroutines", name].map(ctx.interner.intern)
            let rows = sema.symbols.lookupAll(fqName: path).filter { sema.symbols.symbol($0)?.kind == .function }
            #expect(rows.count == 3)
            #expect(rows.allSatisfy { sema.symbols.isSourceBackedSymbol($0) })
            sourceRows.formUnion(rows)
        }
        let callTypes = sema.bindings.callBindings.compactMap { expression, binding -> TypeID? in
            guard sourceRows.contains(binding.chosenCallee) else { return nil }
            return sema.bindings.exprType(for: expression)
        }
        #expect(callTypes.count == 4)
        #expect(Set(callTypes) == [scopeType, sema.types.makeNullable(scopeType),
                                  sema.types.stringType, sema.types.makeNullable(sema.types.stringType)])
        let lambdaTypes = ast.arena.exprs.indices.compactMap { i -> FunctionType? in
            let id = ExprID(rawValue: Int32(i))
            guard case .lambdaLiteral = ast.arena.expr(id),
                  let type = sema.bindings.exprType(for: id),
                  case let .functionType(function) = sema.types.kind(of: type)
            else { return nil }
            return function
        }
        #expect(lambdaTypes.count == 4)
        #expect(lambdaTypes.allSatisfy { $0.isSuspend && $0.receiver == scopeType && $0.params.isEmpty })
    }

}

@Suite
struct CoroutineStartReceiverFunctionTypeTests {
    /// KUU-3838: a `functionType` delegation specifier on an object literal
    /// (`object : suspend () -> T`) resolves to the nominal SuspendFunctionN /
    /// FunctionN interface — the `invoke` override binds and the literal is a
    /// subtype of the function type, so `startCoroutine` resolves on it.
    @Test
    func objectLiteralFunctionTypeSupertypeResolvesStartCoroutine() throws {
        let source = """
        interface Completion<T>

        fun <T> (suspend () -> T).startCoroutine(completion: Completion<T>) {}
        fun <R, T> (suspend R.() -> T).startCoroutine(receiver: R, completion: Completion<T>) {}

        fun main() {
            val o: suspend () -> Int = object : suspend () -> Int {
                override suspend fun invoke(): Int = 42
            }
            o.startCoroutine(object : Completion<Int> {})
            val p: suspend (String) -> Int = object : suspend (String) -> Int {
                override suspend fun invoke(value: String): Int = value.length
            }
            p.startCoroutine("arg", object : Completion<Int> {})
            val f: () -> Int = object : () -> Int {
                override fun invoke(): Int = 42
            }
            f()
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-3319: a generic suspend receiver extension accepts the equivalent
    /// non-receiver function type with the receiver as its leading parameter.
    @Test
    func startCoroutineAcceptsSuspendFunctionWithReceiverArgument() throws {
        let source = """
        interface Completion<T>

        fun <R, T> (suspend R.() -> T).startCoroutine(receiver: R, completion: Completion<T>) {}

        fun launchFunctionType(block: suspend (String) -> Unit, completion: Completion<Unit>) {
            block.startCoroutine("", completion)
        }
        fun launchReceiverType(block: suspend String.() -> Unit, completion: Completion<Unit>) {
            block.startCoroutine("", completion)
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false, allowDefaultStdlibLibrary: false)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}
