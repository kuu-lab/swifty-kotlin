#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct NestedGenericConstructorInferenceTests {
    @Test func nestedCtorInImplicitOuterArgumentPosition() throws {
        let ctx = try semaContext(from: """
        class D<T : Any, R>(val t: T, val w: Int, val dv: R? = null)
        class W1<T : Any>(val d: D<T, T>, val o: Int)
        fun <T : Any> f(t: T) = W1(D(t, 1), 0)
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func nestedCtorUnderExplicitOuterTypeArguments() throws {
        let ctx = try semaContext(from: """
        class D<T : Any, R>(val t: T, val w: Int, val dv: R? = null)
        class W2<T : Any, R>(val d: D<T, R>)
        fun <T : Any, R> g(t: T): W2<T, Unit> = W2<T, Unit>(D(t, 1))
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func nestedCtorInIfElseBranchUsesSiblingType() throws {
        let ctx = try semaContext(from: """
        class OD<T : Any, R>(val t: T, val dv: R? = null)
        fun h(b: Boolean): OD<Boolean, Boolean> {
            val d = if (b) OD<Boolean, Boolean>(false) else OD(false)
            return d
        }
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func declaredReturnBoundaryCasesStillWork() throws {
        let ctx = try semaContext(from: """
        class D<T : Any, R>(val t: T, val w: Int, val dv: R? = null)
        class W2<T : Any, R>(val d: D<T, R>)
        fun <T : Any> f1(t: T): D<T, Unit> = D(t, 1)
        fun <T : Any> f2(t: T): W2<T, Unit> = W2(D(t, 1))
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test(arguments: [
        "W2<T, Unit>(D(t, \"x\"))",
        "W2<T, Unit>(D(t))",
    ])
    func incompatibleNestedArgumentsStillFail(expression: String) throws {
        let ctx = try semaContext(from: """
        class D<T : Any, R>(val t: T, val w: Int, val dv: R? = null)
        class W2<T : Any, R>(val d: D<T, R>)
        fun <T : Any> g(t: T): W2<T, Unit> = \(expression)
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        let hasError = ctx.diagnostics.hasError
        #expect(hasError, "Expected the invalid nested constructor call to fail")
    }

    @Test func nestedCtorInIfElseBlockUsesSiblingType() throws {
        let ctx = try semaContext(from: """
        class OD<T : Any, R>(val t: T, val dv: R? = null)
        fun h(b: Boolean): OD<Boolean, Boolean> {
            val d = if (b) OD<Boolean, Boolean>(false) else {
                OD(false)
            }
            return d
        }
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func nestedCtorInWhenElseBlockUsesSiblingType() throws {
        let ctx = try semaContext(from: """
        class TN<K, V>(val dataMap: Int, val nodeMap: Int, val buffer: Array<Any?>) {
            val ownedBy: Any? = null
            fun f(mutator: Any): TN<K, V> {
                var newDataMap = 0
                var newNodeMap = 0
                val mutableNode = when {
                    this.ownedBy == mutator -> this
                    else -> {
                        val newBuffer = arrayOfNulls<Any>(3)
                        TN(newDataMap, newNodeMap, newBuffer)
                    }
                }
                return mutableNode
            }
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func nestedCtorInWhenSubjectBranchUsesSiblingType() throws {
        let ctx = try semaContext(from: """
        class TN<K, V>(val dataMap: Int, val nodeMap: Int, val buffer: Array<Any?>) {
            val ownedBy: Any? = null
            fun f(mutator: Any): TN<K, V> {
                var newDataMap = 0
                var newNodeMap = 0
                val mutableNode = when (ownedBy) {
                    mutator -> this
                    else -> TN(newDataMap, newNodeMap, arrayOfNulls<Any>(3))
                }
                return mutableNode
            }
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func incompatibleWhenSiblingStillFails() throws {
        let ctx = try semaContext(from: """
        class OD<T : Any, R>(val t: T, val dv: R? = null)
        fun odBool(): OD<Boolean, Boolean> = OD(false)
        fun h(b: Boolean) {
            val d = when {
                b -> odBool()
                else -> OD("x")
            }
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        let hasError = ctx.diagnostics.hasError
        #expect(hasError, "Expected a when whose branches disagree to fail")
    }

    @Test func incompatibleIfElseSiblingStillFails() throws {
        let ctx = try semaContext(from: """
        class OD<T : Any, R>(val t: T, val dv: R? = null)
        fun h(b: Boolean) {
            val d = if (b) OD<Boolean, Boolean>(false) else OD("x")
        }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        let hasError = ctx.diagnostics.hasError
        #expect(hasError, "Expected an if/else whose branches disagree to fail")
    }

    @Test func standaloneNestedCtorWithoutExpectedTypeStillReportsInfer() throws {
        let ctx = try semaContext(from: """
        class D<T : Any, R>(val t: T, val w: Int, val dv: R? = null)
        fun <T : Any> f(t: T) { val x = D(t, 1) }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-INFER", atLeast: true)], includeStdlib: false)
        let codes = ctx.diagnostics.diagnostics.map(\.code)
        #expect(codes.contains("KSWIFTK-SEMA-INFER"))
    }

    /// KUU-4018 regression for the foreign-typeParam guard in `inferCallExpr`:
    /// the inner `arrayOf` receives the *outer* call's unresolved element
    /// variable as its expected type, and both calls share the `arrayOf`
    /// callee so the variable's symbol matches the inner callee's own type
    /// parameter. The KUU-3937 self-pin must not bind it as lexical — a
    /// leaked `T` degraded `arrayOf(1)` to `Array<Any>`, breaking
    /// `Array<Array<Int>>::class.isInstance(arrayOf(arrayOf(1)))`.
    @Test func nestedSameCalleeCallKeepsElementInference() throws {
        let ctx = try semaContext(from: """
        fun main() {
            val x = arrayOf(arrayOf(1))
        }
        """, includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let inner = try innerCall(named: "arrayOf", in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: inner))
        #expect(
            binding.substitutedTypeArguments == [sema.types.intType],
            "inner arrayOf(1) must infer Int, got \(binding.substitutedTypeArguments)"
        )
    }

    /// Same foreign-typeParam leak through the member-call entry point
    /// (`dropForeignTypeParamExpectedType` in `inferMemberCall`): the inner
    /// `b.wrap(1)` must not bind the outer `wrap`'s inference variable `E`
    /// just because both calls resolve to the same callee.
    @Test func nestedSameCalleeMemberCallKeepsElementInference() throws {
        let ctx = try semaContext(from: """
        class Box {
            fun <E> wrap(v: E): E = v
        }
        fun main() {
            val b = Box()
            val y = b.wrap(b.wrap(1))
        }
        """, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let inner = try innerCall(named: "wrap", in: ctx)
        let binding = try #require(sema.bindings.callBinding(for: inner))
        #expect(
            binding.substitutedTypeArguments == [sema.types.intType],
            "inner b.wrap(1) must infer Int, got \(binding.substitutedTypeArguments)"
        )
    }

    /// The inner call of `f(f(1))`-shaped nests: the user-source call to
    /// `name` whose first argument is not itself a call.
    private func innerCall(named name: String, in ctx: CompilationContext) throws -> ExprID {
        let ast = try #require(ctx.ast)
        let interned = ctx.interner.intern(name)
        let calls = ast.arena.exprs.indices.compactMap { index -> ExprID? in
            let exprID = ExprID(rawValue: Int32(index))
            guard let expr = ast.arena.expr(exprID),
                  isUserSourceExpr(exprID, in: ctx)
            else { return nil }
            switch expr {
            case let .call(callee, _, _, _):
                guard case let .nameRef(calleeName, _) = ast.arena.expr(callee),
                      calleeName == interned
                else { return nil }
            case let .memberCall(_, callee, _, _, _):
                guard callee == interned else { return nil }
            default:
                return nil
            }
            return exprID
        }
        return try #require(calls.first { exprID in
            let expr = ast.arena.expr(exprID)
            let firstArg: ExprID?
            switch expr {
            case let .call(_, _, arguments, _):
                firstArg = arguments.first?.expr
            case let .memberCall(_, _, _, arguments, _):
                firstArg = arguments.first?.expr
            default:
                firstArg = nil
            }
            guard let firstArg, let argExpr = ast.arena.expr(firstArg) else { return false }
            if case .call = argExpr { return false }
            if case .memberCall = argExpr { return false }
            return true
        }, "expected a nested \(name) call whose argument is not a call")
    }
}

@Suite
struct NestedGenericConstructorExpectedTypeTests {
    @Test func nestedConstructorUsesOuterParameterExpectedType() throws {
        let ctx = try semaContext(from: [
            """
            package lib
            interface Thing
            class Impl : Thing
            class Box<T>(val value: T)
            """,
            """
            package app
            import lib.*
            fun Thing(x: Int = 0): Impl = Impl()
            fun box(value: Box<Thing>) {}
            fun main() { box(Box(Thing())) }
            """,
        ], includeStdlib: false)
        assertBareNestedConstructorFixture(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let boxCall = try #require(nameRefCallExprID(named: "Box", in: ast, interner: ctx.interner))
        let boxSymbol = try #require(ctx.symbol("lib.Box"))
        let thingSymbol = try #require(ctx.symbol("lib.Thing"))
        let thingType = sema.types.make(.classType(ClassType(
            classSymbol: thingSymbol,
            args: [],
            nullability: .nonNull
        )))
        let expectedBoxType = sema.types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(thingType)],
            nullability: .nonNull
        )))
        #expect(sema.bindings.exprType(for: boxCall) == expectedBoxType)
    }

    @Test func incompatibleNestedConstructorArgumentStillFails() throws {
        let ctx = try semaContext(from: """
        interface Thing
        class Other
        class Box<T>(val value: T)
        fun accept(value: Box<Thing>) {}
        fun test() { accept(Box(Other())) }
        """, expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        assertBareNestedConstructorFixture(ctx)
        #expect(ctx.errorDiagnostics.contains { diagnostic in
            guard let range = diagnostic.primaryRange else { return false }
            return ctx.sourceManager.lineColumn(of: range.start).line == 5
        }, "The incompatible argument must fail at the user call, not due to missing library dependencies.")
    }

    private func assertBareNestedConstructorFixture(_ ctx: CompilationContext) {
        #expect(ctx.stdlibSemaSnapshot == nil)
        let files = ctx.sourceManager.fileIDs()
        #expect(files.count == ctx.options.inputs.count)
        #expect(files.allSatisfy { ctx.sourceManager.origin(of: $0) == .user })
    }
}

@Suite
struct NestedGenericFunctionTypeConstraintTests {
    @Test
    func nestedGenericFactoryUsesTypeInferredFromEarlierArgument() throws {
        let context = try semaContext(from: """
        class Box<T>(val value: T)
        fun <T> makeBox(): Box<T> = Box("factory" as T)
        fun <T> consume(first: Box<T>, second: Box<T>): String = "OK"

        fun inferred(): String = consume(Box("first"), makeBox())
        fun explicit(): String = consume<String>(Box("first"), makeBox())
        fun expectedVariable(): String {
            val second: Box<String> = makeBox()
            return consume(Box("first"), second)
        }
        """, includeStdlib: false)
        let hasErrors = context.diagnostics.hasError
        let diagnostics = context.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | ")
        #expect(!hasErrors, "Expected earlier argument inference to contextualize the nested factory, got: \(diagnostics)")
    }

    @Test
    func extensionReceiverSuppliesTypeToNestedGenericCallArgument() throws {
        let context = try semaContext(from: """
        var result1 = "failed"
        var result2 = "failed"

        fun (Int.() -> String).foo(a: Int.() -> String) { result1 = "O" }
        fun <T> (Int.() -> T).bar(a: Int.() -> T) { result2 = "K" }
        fun <T> test(): Int.() -> T = { 1 as T }

        fun box(): String {
            test<String>().foo(test())
            test<Int>().bar(test())
            return result1 + result2
        }
        """, includeStdlib: false)
        let hasErrors = context.diagnostics.hasError
        let diagnostics = context.diagnostics.diagnostics.map { "\($0.code): \($0.message)" }.joined(separator: " | ")
        #expect(!hasErrors, "Expected the extension receiver to contextualize the nested generic call, got: \(diagnostics)")
    }

    @Test
    func overloadedInvariantContextsRemainCandidateSpecific() throws {
        let context = try semaContext(from: """
        class Box<T>(val value: T)
        fun <T> makeBox(): Box<T> = Box("factory" as T)
        fun choose(first: Box<Any>, second: Box<String>, mode: String): String = "string"
        fun choose(first: Box<Any>, second: Box<Int>, mode: Int): String = "int"

        fun main() {
            val first = Box<Any>(Any())
            choose(first, makeBox(), 0)
        }
        """, includeStdlib: false)
        let errorCodes = context.diagnostics.diagnostics
            .filter { $0.severity == .error }
            .map(\.code)
        #expect(errorCodes.isEmpty, "Expected the matching overload to infer its own invariant argument context, got: \(errorCodes)")
    }

    @Test(arguments: [true, false])
    func testFunctionTypeNestedInInvariantGenericArgumentResolves(explicitTypeArgument: Bool) throws {
        let invocation = explicitTypeArgument
            ? "invokeFromBox<String>(box, \"world\")"
            : "invokeFromBox(box, \"world\")"
        let source = """
        class Box<T>(val value: T)

        fun <T1> invokeFromBox(box: Box<(T1) -> Unit>, arg: T1) {
            box.value(arg)
        }

        fun main() {
            val block: (String) -> Unit = { value -> print(value) }
            val box = Box<(String) -> Unit>(block)
            \(invocation)
        }
        """

        let context = try semaContext(from: source, includeStdlib: true)

        let diagnostics = context.diagnostics.diagnostics
            .map { "\($0.code): \($0.message)" }
            .joined(separator: " | ")
        #expect(
            !context.diagnostics.hasError,
            Comment(rawValue: "Nested generic function type should resolve, got: \(diagnostics)")
        )
    }

    @Test
    func testFunctionTypeNestedInInvariantGenericArgumentRejectsMismatch() throws {
        let source = """
        class Box<T>(val value: T)

        fun <T1> invokeFromBox(box: Box<(T1) -> Unit>, arg: T1) {}

        fun main() {
            val block: (String) -> Unit = { value -> print(value) }
            val box = Box<(String) -> Unit>(block)
            invokeFromBox<Int>(box, 42)
        }
        """

        let context = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-TYPE-0001", atLeast: true)], includeStdlib: true)

        let failures = context.diagnosticsWithCode("KSWIFTK-TYPE-0001")
        #expect(failures.count == 1)
    }
}

@Suite
struct NestedGenericOverloadAmbiguityTests {
    @Test func nestedConstructorKeepsEachOverloadCandidateContext() throws {
        let ctx = try semaContext(from: """
        interface Thing
        class Impl : Thing
        class Box<T>(val value: T)
        fun choose(value: Box<Thing>, tag: Any?) {}
        fun choose(value: Box<Impl>, tag: String) {}
        fun main() {
            val tag: Any? = null
            choose(Box(Impl()), tag)
        }
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let boxCall = try #require(nameRefCallExprID(named: "Box", in: ast, interner: ctx.interner))
        let boxSymbol = try #require(ctx.symbol("Box"))
        let thingSymbol = try #require(ctx.symbol("Thing"))
        let thingType = sema.types.make(.classType(ClassType(
            classSymbol: thingSymbol,
            args: [],
            nullability: .nonNull
        )))
        let expectedBoxType = sema.types.make(.classType(ClassType(
            classSymbol: boxSymbol,
            args: [.invariant(thingType)],
            nullability: .nonNull
        )))
        #expect(sema.bindings.exprType(for: boxCall) == expectedBoxType)
    }

    @Test func nestedConstructorDoesNotHideAmbiguousOverloads() throws {
        let ctx = makeContextFromSource("""
        interface Thing
        class Impl : Thing
        class Box<T>(val value: T)
        fun choose(value: Box<Thing>, tag: Any?) {}
        fun choose(value: Box<Impl>, tag: String) {}
        fun main() { choose(Box(Impl()), "tag") }
        """, includeStdlib: true)

        try runSema(ctx)
        let errors = ctx.errorDiagnostics
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1, "Expected overload ambiguity: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0002" }, "Did not expect a no-viable-overload diagnostic: \(errors)")
    }
}
#endif
