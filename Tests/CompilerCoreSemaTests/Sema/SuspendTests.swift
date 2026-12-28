import Foundation
@testable import CompilerCore
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite(.serialized)
struct SuspendCancellableCoroutineInferenceTests {
    @Test
    func sleepWhileInfersUnitFromFunctionValueArgument() throws {
        let source = """
        import kotlin.coroutines.*
        import kotlinx.coroutines.*

        private inline fun <reified T : Any> trySuspend(task: T, crossinline s: () -> Boolean) {}

        private suspend inline fun <reified T : Any> sleepWhile(
            crossinline createTask: (Continuation<Unit>) -> T,
            crossinline shouldSleep: () -> Boolean
        ) {
            while (shouldSleep()) {
                suspendCancellableCoroutine { cont ->
                    trySuspend<T>(createTask(cont), shouldSleep)
                }
            }
        }
        """
        try withTemporaryFile(contents: source) { path in
            let library: String?
            TestStdlibCache.shared.prepare()
            library = try #require(CompilerOptions.defaultStdlibLibraryPath)
            let ctx = makeCompilationContext(inputs: [path], includeStdlib: true, stdlibLibraryPath: library)
            try runSema(ctx)
            try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
            let ast = try #require(ctx.ast)
            let sema = try #require(ctx.sema)
            let calls = allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
                guard case let .call(callee, _, _, _) = expr,
                      case let .nameRef(name, _) = ast.arena.expr(callee)
                else { return false }
                return ctx.interner.resolve(name) == "suspendCancellableCoroutine"
            }
            #expect(calls.count == 1)
            let call = try #require(calls.first)
            #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
            #expect(sema.bindings.callBinding(for: call)?.substitutedTypeArguments == [sema.types.unitType])
        }
    }
}

@Suite
struct SuspendConversionTests {
    @Test func memberOverloadKeepsSuspendFunctionCandidateForRegularFunctionValue() throws {
        let source = """
        fun interface FlowCollector<T> { suspend fun emit(value: T) }
        interface Flow<T> {
            suspend fun collect(action: suspend (T) -> Unit)
            suspend fun collect(action: FlowCollector<T>)
        }
        fun forward(source: Flow<Int>, action: (Int) -> Unit) {
            source.collect(action)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callBindings.values.first { binding in
            sema.symbols.symbol(binding.chosenCallee).map { ctx.interner.resolve($0.name) == "collect" } == true
        })
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        guard case let .functionType(functionType) = sema.types.kind(of: signature.parameterTypes[0]) else {
            Issue.record("The regular function value must select the suspend function overload.")
            return
        }
        #expect(functionType.isSuspend)
    }

    @Test func acceptsFunctionValuesAndInfersGenericSignature() throws {
        let source = """
        fun consume(action: suspend (Int) -> Unit) {}
        fun <T, R> generic(value: T, fallback: R, action: suspend (T) -> R): R = fallback
        fun forward(action: (Int) -> Unit, transform: (Int) -> String) {
            consume(action)
            val result: String = generic(3, "unused", transform)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
    }

    @Test func acceptsSuspendConversionForExtensionFunctionValueInvocation() throws {
        let source = """
        fun box(): String {
            val foo: String.(suspend () -> Unit) -> String = { this }
            val f: () -> Unit = {}
            return "OK".foo(f)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")

        let sema = try #require(ctx.sema)
        let binding = try #require(sema.bindings.callableValueCalls.values.first {
            $0.extensionCallableExpr != nil
        })
        #expect(binding.parameterMapping == [1: 0])
    }

    @Test func prefersFunctionOverloadWithoutSuspendConversion() throws {
        let source = """
        var foo1 = false
        var foo2 = false
        fun foo(x: () -> Int) { foo1 = true }
        fun foo(x: suspend () -> Int) { foo2 = true }
        fun test(f: () -> Int, g: suspend () -> Int) {
            foo(f)
            foo(g)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")

        let sema = try #require(ctx.sema)
        let selectedSuspendModifiers = sema.bindings.callBindings.values.compactMap { binding -> Bool? in
            guard sema.symbols.symbol(binding.chosenCallee)?.name == ctx.interner.intern("foo"),
                  let signature = sema.symbols.functionSignature(for: binding.chosenCallee),
                  case let .functionType(functionType) = sema.types.kind(of: signature.parameterTypes[0])
            else {
                return nil
            }
            return functionType.isSuspend
        }
        #expect(selectedSuspendModifiers.count == 2)
        #expect(selectedSuspendModifiers.contains(false))
        #expect(selectedSuspendModifiers.contains(true))
    }

    @Test func acceptsCallableReferencesForSuspendConversionAndUnitCoercion() throws {
        let source = """
        fun consume(action: suspend () -> Unit) {}
        fun regularUnit() {}
        fun regularString(): String = "ignored"
        fun forward() {
            consume(::regularUnit)
            consume(::regularString)
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
    }

    @Test func rejectsSuspendCallableReferenceForRegularFunctionType() throws {
        let source = """
        fun consume(action: () -> Unit) {}
        suspend fun suspended() {}
        fun forward() { consume(::suspended) }
        """
        let ctx = try semaContext(from: [source], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func acceptsDirectlyTypedSuspendCallableReferences() throws {
        let source = """
        fun regular(value: Int = 42): Int = value
        fun identity(value: Int): Int = value
        fun forward() {
            val defaulted: suspend () -> Int = ::regular
            val direct: suspend (Int) -> Int = ::identity
        }
        """
        let ctx = try semaContext(from: [source], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map { $0.message })")
    }

    @Test(arguments: [
        "fun bad(action: (String) -> Unit) { consume(action) }",
        "fun number(action: suspend (Int) -> Int) {}\nfun bad(action: (Int) -> String) { number(action) }",
        "fun bad(action: (Int, Int) -> Unit) { consume(action) }",
        "fun bad(action: ((Int) -> Unit)?) { consume(action) }",
        "fun ordinary(action: (Int) -> Unit) {}\nfun bad(action: suspend (Int) -> Unit) { ordinary(action) }",
        "fun bad(action: (Int) -> Unit) { val stored: suspend (Int) -> Unit = action }",
    ])
    func rejectsIncompatibleArgumentsAndImplicitSubtyping(declaration: String) throws {
        let ctx = try semaContext(from: ["fun consume(action: suspend (Int) -> Unit) {}\n" + declaration], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
    }

    @Test func conversionDoesNotChangeOrdinarySubtyping() {
        let types = TypeSystem()
        let regular = types.make(.functionType(FunctionType(params: [types.intType], returnType: types.unitType)))
        let suspended = types.make(.functionType(FunctionType(params: [types.intType], returnType: types.unitType, isSuspend: true)))
        #expect(!types.isSubtype(regular, suspended))
        #expect(!types.isSubtype(suspended, regular))
        #expect(types.suspendConversionType(from: regular, to: suspended) == suspended)
        #expect(types.suspendConversionType(from: suspended, to: regular) == nil)
    }
}

@Suite
struct SuspendExtensionCallableReferenceTests {
    @Test(arguments: [
        "runTest(testBody = TestScope::fnBody)",
        "runTest(context = kotlin.coroutines.EmptyCoroutineContext, testBody = TestScope::fnBody)",
        "val body: suspend TestScope.() -> Unit = TestScope::fnBody; runTest(testBody = body)",
        "val body = TestScope::fnBody; runTest(testBody = body)",
    ])
    func acceptsRunTestReference(body: String) throws {
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.*
        import kotlinx.coroutines.test.*
        @OptIn(ExperimentalCoroutinesApi::class)
        suspend fun TestScope.fnBody() {
            println(currentTime)
            advanceTimeBy(9)
        }
        @OptIn(ExperimentalCoroutinesApi::class)
        fun main() { \(body) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors)")
    }

    @Test(arguments: [
        "consume(Scope::body)",
        "val ref: suspend Scope.() -> Unit = Scope::body; consume(ref)",
        "val ref = Scope::body; consume(ref)",
    ])
    func acceptsGenericExtensionReference(body: String) throws {
        let ctx = try semaContext(from: """
        class Scope
        suspend fun <T> T.body() {}
        fun consume(body: suspend Scope.() -> Unit) {}
        fun main() { \(body) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors)")
    }

    @Test(arguments: [false, true])
    func usesNamedParameterExpectedType(overloaded: Bool) throws {
        let other = overloaded
            ? "fun consume(before: Int, body: suspend Scope.() -> Unit) {}"
            : ""
        let ctx = try semaContext(from: """
        class Scope
        suspend fun <T> T.body() {}
        fun consume(before: () -> Unit = {}, body: suspend Scope.() -> Unit) {}
        \(other)
        fun main() { consume(body = Scope::body) }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected errors: \(errors)")
    }

    @Test(arguments: [
        "consume(::body)",
        "consume(Other::other)",
        "consume(Scope::withArgument)",
        "consume(Scope()::body)",
        "val ref: Scope.() -> Unit = Scope::body",
    ])
    func rejectsInvalidReference(body: String) throws {
        let ctx = try semaContext(from: """
        class Scope
        class Other
        suspend fun Scope.body() {}
        suspend fun Other.other() {}
        suspend fun Scope.withArgument(value: Int) {}
        fun consume(body: suspend Scope.() -> Unit) {}
        fun main() { \(body) }
        """, expecting: [.error(atLeast: true)], includeStdlib: true)
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct SuspendFunction0IntrinsicSourceTests {
    @Test
    func noReceiverIntrinsicsHaveSourceBodies() throws {
        let ctx = try semaContext(from: """
        import kotlin.coroutines.Continuation
        import kotlin.coroutines.suspendCoroutine
        import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn
        import kotlin.coroutines.intrinsics.createCoroutineUnintercepted
        import kotlin.coroutines.intrinsics.startCoroutineUninterceptedOrReturn

        fun <T> prepare(function: suspend () -> T, completion: Continuation<T>) =
            function.createCoroutineUnintercepted(completion)

        fun <T> start(function: suspend () -> T, completion: Continuation<T>): Any? =
            function.startCoroutineUninterceptedOrReturn(completion)

        suspend fun ordinaryContinuation(): Int = suspendCoroutine { continuation -> Unit }
        suspend fun intrinsicContinuation(): Int = suspendCoroutineUninterceptedOrReturn<Int> { continuation -> 1 }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let continuationCalls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(callee)
            else { return false }
            return ["suspendCoroutine", "suspendCoroutineUninterceptedOrReturn"].contains(ctx.interner.resolve(name))
        }
        #expect(continuationCalls.count == 2)
        for call in continuationCalls {
            #expect(sema.bindings.exprType(for: call) == sema.types.intType)
            guard case let .call(_, _, args, _) = ast.arena.expr(call),
                  let lambda = args.first?.expr,
                  let lambdaType = sema.bindings.exprType(for: lambda),
                  case let .functionType(functionType) = sema.types.kind(of: lambdaType),
                  let parameter = functionType.params.first,
                  case let .classType(continuation) = sema.types.kind(of: parameter)
            else {
                Issue.record("Expected the contextual continuation parameter type")
                continue
            }
            #expect(sema.symbols.symbol(continuation.classSymbol)?.fqName ==
                ["kotlin", "coroutines", "Continuation"].map(ctx.interner.intern))
            #expect(continuation.args == [.invariant(sema.types.intType)])
        }

        let symbols = try #require(ctx.sema?.symbols)
        let prefix = ["kotlin", "coroutines", "intrinsics"].map(ctx.interner.intern)
        for name in ["createCoroutineUnintercepted", "startCoroutineUninterceptedOrReturn"] {
            let overloads = symbols.lookupAll(fqName: prefix + [ctx.interner.intern(name)])
            #expect(overloads.count == 2)
            // Both the receiver-less (SuspendFunction0.kt) and the receiver-bearing
            // (SuspendFunction1.kt) overloads are bundled source; they differ in arity.
            #expect(overloads.allSatisfy(symbols.isSourceBackedSymbol))
            func sourcePath(ofParameterCount count: Int) throws -> String? {
                let overload = try #require(overloads.first {
                    symbols.functionSignature(for: $0)?.parameterTypes.count == count
                })
                return symbols.sourceFileID(for: overload).flatMap { ctx.sourceManager.path(of: $0) }
            }
            #expect(try sourcePath(ofParameterCount: 1) == "__bundled_kotlin/coroutines/intrinsics/SuspendFunction0.kt")
            #expect(try sourcePath(ofParameterCount: 2) == "__bundled_kotlin/coroutines/intrinsics/SuspendFunction1.kt")
        }
    }
}

@Suite
struct SuspendFunctionInvokeCallableReferenceTests {
    @Test func boundInvokeReferenceKeepsFunctionTypeAndSuspendness() throws {
        let ctx = try kirContext(
            from: """
        fun plain(action: () -> Unit) {
            val reference = action::invoke
            reference()
        }
        suspend fun suspending(suspendingAction: suspend () -> Unit) {
            val reference = suspendingAction::invoke
            reference()
        }
        """,
            includeStdlib: false
        )

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let references = ast.arena.exprs.indices.compactMap { index -> (ExprID, Bool)? in
            let expressionID = ExprID(rawValue: Int32(index))
            guard case let .callableRef(receiver?, member, _) = ast.arena.expr(expressionID),
                  ctx.interner.resolve(member) == "invoke",
                  case let .nameRef(name, _) = ast.arena.expr(receiver)
            else {
                return nil
            }
            return (expressionID, ctx.interner.resolve(name) == "suspendingAction")
        }
        try #require(references.count == 2)

        for (reference, isSuspend) in references {
            let type = try #require(sema.bindings.exprType(for: reference))
            guard case let .functionType(function) = sema.types.kind(of: type) else {
                Issue.record("A bound function invoke reference should have a function type.")
                continue
            }
            #expect(function.params.isEmpty)
            #expect(function.returnType == sema.types.unitType)
            #expect(function.isCallableReference)
            #expect(function.isSuspend == isSuspend)
            #expect(!sema.bindings.isUnboundCallableRef(reference))
            _ = try #require(sema.bindings.identifierSymbol(for: reference))
        }
        _ = try #require(ctx.kir)
    }

    // KUU-3841: the bundled stdlib declares the synthesized KFunctionN /
    // KSuspendFunctionN reflection interfaces, so they import and accept the
    // matching suspend/non-suspend callable references.
    @Test func suspendCallableReferenceResolvesKSuspendFunctionInterfaces() throws {
        let ctx = try kirContext(
            from: """
        import kotlin.reflect.KFunction0
        import kotlin.reflect.KFunction1
        import kotlin.reflect.KSuspendFunction1
        import kotlin.reflect.KSuspendFunction22

        suspend fun foo(x: Int): Int = x
        fun bar(): Int = 0

        fun main() {
            val g: KSuspendFunction1<Int, Int> = ::foo
            val h: KFunction0<Int> = ::bar
            val i: suspend (Int) -> Int = ::foo
            val erased: Any = i
            val check = erased is KSuspendFunction1<*, *>
            // KSuspendFunctionN and KFunctionN stay disjoint statically —
            // assignments still reject the wrong family — yet `is` checks
            // between them compile because the families can intersect.
            val check2 = g is KFunction1<*, *>
            val check3 = i is KFunction1<*, *>
        }
        """,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func callableReferenceRejectsMismatchedKSuspendFunctionArity() throws {
        let ctx = try semaContext(
            from: """
        import kotlin.reflect.KSuspendFunction2

        suspend fun foo(x: Int): Int = x

        fun main() {
            val wrongArity: KSuspendFunction2<Int, Int, Int> = ::foo
        }
        """,
            expecting: [.error(atLeast: true)],
            includeStdlib: true
        )
        #expect(ctx.diagnostics.hasError)
    }
}

@Suite
struct SuspendFunctionReceiverBuilderAliasTests {
    /// KUU-4212: the upstream `remoteCallFlow` builder has a suspend
    /// Function0 receiver and imports `unsafeFlow as flow` beside a same-name
    /// package builder. Its extra implicit receiver must not make the two
    /// function-shaped candidates ambiguous.
    @Test
    func suspendFunctionReceiverBuilderCallPrefersExplicitAlias() throws {
        let sources = [
            """
            package imported
            class Flow<T>
            interface FlowCollector<T> {
                suspend fun emit(value: T)
            }
            fun <T> unsafeFlow(block: suspend FlowCollector<T>.() -> Unit): Flow<T> = Flow()
            """,
            """
            package repro
            import imported.Flow
            import imported.FlowCollector
            import imported.unsafeFlow as flow

            fun <T> flow(block: suspend FlowCollector<T>.() -> Unit): Flow<T> = Flow()

            fun <T> (() -> T).asFlow(): Flow<T> = flow { emit(invoke()) }
            fun <T> (suspend () -> T).asFlow(): Flow<T> = flow { emit(invoke()) }

            suspend fun remoteCall(): Int = 42
            fun remoteCallFlow(): Flow<Int> = ::remoteCall.asFlow()
            """,
        ]
        let ctx = try semaContext(from: sources, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors.map { "\($0.code): \($0.message)" })")

        let sema = try #require(ctx.sema)
        let aliasedBuilder = try #require(ctx.symbol("imported.unsafeFlow"))
        let ast = try #require(ctx.ast)
        let sourceFile = try #require(ctx.sourceManager.fileID(forPath: ctx.inputPath(1)))
        let selectedBuilders = sema.bindings.callBindings.compactMap { expression, binding -> SymbolID? in
            guard case let .call(callee, _, _, _) = ast.arena.expr(expression),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "flow",
                  ast.arena.exprRange(expression)?.start.file == sourceFile
            else { return nil }
            return binding.chosenCallee
        }
        #expect(selectedBuilders.count == 2, "Expected both asFlow overloads to call the builder")
        #expect(selectedBuilders.allSatisfy { $0 == aliasedBuilder }, "Expected the explicit flow alias, got: \(selectedBuilders)")
    }
}

@Suite
struct TestSchedulerConstructorSourceOwnershipTests {
    @Test(arguments: [false, true])
    func constructorKeepsOpaqueRuntimeABIWithAndWithoutSource(bundled: Bool) throws {
        let ctx = makeContextFromSource("""
        import kotlinx.coroutines.test.TestCoroutineScheduler
        fun makeScheduler(): TestCoroutineScheduler = TestCoroutineScheduler()
        """)
        let schedulerPath = "__bundled_kotlinx/coroutines/test/TestCoroutineScheduler.kt"
        if bundled {
            let sources = try BundledStdlib.collectBundledStdlibSources()
            for path in [schedulerPath, "__bundled_kotlinx/coroutines/Annotations.kt", "__bundled_kotlin/internal/Annotations.kt"] {
                let source = try #require(sources.first { $0.path == path })
                _ = ctx.sourceManager.addFile(path: source.path, contents: source.contents, origin: .bundledStdlib)
            }
        }
        try runToKIR(ctx)
        try #require(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let ownerName = ["kotlinx", "coroutines", "test", "TestCoroutineScheduler"].map(ctx.interner.intern)
        let owner = try #require(sema.symbols.lookupNominal(fqName: ownerName))
        let constructors = sema.symbols.lookupAll(fqName: ownerName + [ctx.interner.intern("<init>")])
            .filter { sema.symbols.symbol($0)?.kind == .constructor }
        try #require(constructors.count == 1)
        let constructor = constructors[0]
        let info = try #require(sema.symbols.symbol(constructor))
        #expect(sema.symbols.parentSymbol(for: constructor) == owner)
        #expect(info.visibility == .public)
        #expect(info.declSite.map { ctx.sourceManager.path(of: $0.start.file) } == (bundled ? schedulerPath : nil))
        #expect(sema.symbols.externalLinkName(for: constructor) == "kk_test_scheduler_new")
        #expect(sema.symbols.functionSignature(for: constructor)?.parameterTypes.isEmpty == true)
        let scopeScheduler = try #require(sema.symbols.lookup(fqName: ["kotlinx", "coroutines", "test", "TestScope", "testScheduler"].map(ctx.interner.intern)))
        let scopeSchedulerType = try #require(sema.symbols.propertyType(for: scopeScheduler))
        guard case let .classType(nominal) = sema.types.kind(of: scopeSchedulerType) else {
            Issue.record("TestScope.testScheduler lost its opaque nominal type")
            return
        }
        #expect(nominal.classSymbol == owner)

        let module = try #require(ctx.kir)
        let function = try #require(module.arena.declarations.compactMap { entry -> KIRFunction? in
            guard case let .function(function) = entry, ctx.interner.resolve(function.name) == "makeScheduler"
            else { return nil }
            return function
        }.first)
        let calls = function.body.filter {
            guard case let .call(_, name, arguments, _, canThrow, thrown, _, _) = $0 else { return false }
            return ctx.interner.resolve(name) == "kk_test_scheduler_new" && arguments.isEmpty && !canThrow && thrown == nil
        }
        #expect(calls.count == 1)
    }
}
