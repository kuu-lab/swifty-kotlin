#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite struct ImplicitReceiverExtensionCallTests {
    @Test(arguments: ["launch", "async"])
    func suspendReceiverLambdaArgumentResolvesInsideExtension(name: String) throws {
        let ctx = try semaContext(from: """
        interface CC
        interface Job
        interface CScope { val ctx: CC }
        fun CScope.\(name)(context: CC, block: suspend CScope.() -> Unit): Job = TODO()

        fun CScope.reader(coroutineContext: CC) {
            val a = \(name)(coroutineContext) { val context: CC = ctx }
            val b = this.\(name)(coroutineContext) { val context: CC = ctx }
        }
        """, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx),
                  case let .call(calleeID, _, _, _) = expr,
                  case let .nameRef(callee, _) = ast.arena.expr(calleeID)
            else { return false }
            return ctx.interner.resolve(callee) == name
        })
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.fqName == [ctx.interner.intern(name)])
        let lambda = try #require(firstExprID(in: ast) { id, expr in
            guard isUserSourceExpr(id, in: ctx) else { return false }
            if case .lambdaLiteral = expr { return true }
            return false
        })
        #expect(!sema.bindings.isCoroutineLauncherLambdaExpr(lambda))
    }

    @Test func noArgumentExtensionCallBindsImplicitReceiver() throws {
        let ctx = try semaContext(from: """
        interface Source
        fun Source.readCodePointValue(): Int = 42
        fun Source.readUtf8ExactCharacters(): Int = readCodePointValue()
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "readCodePointValue", in: ast, interner: ctx.interner))
        #expect(sema.bindings.implicitReceiverMemberNames[call] != nil)
    }

    /// KUU-1451: bundled "property-style" members are declared as
    /// zero-argument extension functions (`List.lastIndex`,
    /// `Collection.indices`, `Array.lastIndex`, ...). A bare read on a scope
    /// lambda's implicit receiver must bind the receiver-matching overload as
    /// a call — not the raw function symbol — so KIR materializes `this` as
    /// the callee's receiver argument.
    @Test func bareSyntheticMemberPropertyBindsImplicitReceiverCall() throws {
        let source = KotlinSourceFixtures.implicitReceiverSyntheticMemberProperty
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let listFQName = [
            ctx.interner.intern("kotlin"),
            ctx.interner.intern("collections"),
            ctx.interner.intern("List"),
        ]
        for member in ["lastIndex", "indices"] {
            // AST normalization leaves a discarded `.nameRef` twin at the
            // same source range; the live expr is the one Sema typed.
            let refs = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { exprID, expr in
                guard case let .nameRef(name, _) = expr else { return false }
                return ctx.interner.resolve(name) == member
                    && sema.bindings.exprType(for: exprID) != nil
            }
            #expect(refs.count == 1)
            let ref = try #require(refs.first)
            #expect(sema.bindings.implicitReceiverMemberNames[ref] == ctx.interner.intern(member))
            let binding = try #require(sema.bindings.callBinding(for: ref))
            #expect(binding.parameterMapping.isEmpty)
            let callee = try #require(sema.symbols.symbol(binding.chosenCallee))
            #expect(callee.fqName == [
                ctx.interner.intern("kotlin"),
                ctx.interner.intern("collections"),
                ctx.interner.intern(member),
            ])
            // The List receiver overload must win over the Array/Collection ones.
            let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
            #expect(signature.parameterTypes.isEmpty)
            let receiver = try #require(signature.receiverType)
            guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
                Issue.record("expected classType receiver for \(member), got \(receiver)")
                continue
            }
            #expect(sema.symbols.symbol(receiverClass.classSymbol)?.fqName == listFQName)
        }
    }

    /// KUU-1451 contract limit: the property-style facade is a bundled-stdlib
    /// convention. A bare read of an ordinary member function on the implicit
    /// receiver must not be bound as a call — Kotlin requires `m()`
    /// invocation syntax (`c.run { m }` is a compiler error on the JVM).
    /// The explicit `c.m` acceptance is a separate pre-existing deviation.
    @Test func bareMemberFunctionDoesNotBindImplicitReceiverCall() throws {
        let source = """
        class C { fun m(): Int = 7 }
        fun main() {
            val c = C()
            c.run { m }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0022")], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let refs = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .nameRef(name, _) = expr else { return false }
            return name == ctx.interner.intern("m")
        }
        // `m` must not resolve as an implicit-receiver member call. It
        // may be entirely unresolved (kotlinc rejects this program), but
        // no form of the expr may carry a call binding.
        #expect(!refs.isEmpty)
        for ref in refs {
            #expect(sema.bindings.implicitReceiverMemberNames[ref] == nil)
            #expect(sema.bindings.callBinding(for: ref) == nil)
        }
    }

    /// KUU-1451 contract limit: bundled provenance alone is not a property
    /// facade — `kotlin.collections.first`/`count` are ordinary zero-argument
    /// functions in the same package and index as `lastIndex`. kotlinc
    /// rejects `l.run { first }` with "function invocation 'first()'
    /// expected", so they must not bind implicit-receiver calls.
    @Test func bareBundledOrdinaryFunctionDoesNotBindImplicitReceiverCall() throws {
        let source = """
        fun main() {
            val l = listOf(1, 2, 3)
            l.run { first }
            l.run { count }
        }
        """
        let ctx = try semaContext(from: source, expecting: [.error("KSWIFTK-SEMA-0309", count: 2)], includeStdlib: true)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        for member in ["first", "count"] {
            let refs = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
                guard case let .nameRef(name, _) = expr else { return false }
                return ctx.interner.resolve(name) == member
            }
            #expect(!refs.isEmpty, "expected a \(member) nameRef in the fixture")
            for ref in refs {
                #expect(sema.bindings.implicitReceiverMemberNames[ref] == nil)
                #expect(sema.bindings.callBinding(for: ref) == nil)
            }
        }
    }

    @Test func incompatibleImplicitReceiverStillRejectsExtension() throws {
        let ctx = try semaContext(from: """
        interface Source
        interface Other
        fun Source.readCodePointValue(): Int = 42
        fun Other.readUtf8ExactCharacters(): Int = readCodePointValue()
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0002", atLeast: true)], includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.contains { $0.code == "KSWIFTK-SEMA-0002" })
    }

    /// KUU-1645: an unrelated same-name package extension must not pollute
    /// overload resolution for an unqualified call on a receiver lambda's
    /// implicit `this`.
    @Test func unrelatedExtensionDoesNotPolluteReceiverLambdaCall() throws {
        let source = """
        import kotlinx.coroutines.*

        interface ChannelJob { val job: Job }
        fun ChannelJob.invokeOnCompletion(block: (cause: Throwable?) -> Unit): DisposableHandle = TODO()

        suspend fun g() {
            Job().apply {
                invokeOnCompletion { val x = it }
            }
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "unrelated ChannelJob extension polluted Job receiver lookup: \(errors)")
        guard errors.isEmpty else { return }

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(calleeExpr, _, _, _) = expr,
                  case let .nameRef(name, _) = ast.arena.expr(calleeExpr)
            else {
                return false
            }
            return ctx.interner.resolve(name) == "invokeOnCompletion"
        }
        let boundCall = calls.first { sema.bindings.callBinding(for: $0) != nil }
        guard let call = boundCall else {
            Issue.record("unqualified invokeOnCompletion call was not bound")
            return
        }
        guard let binding = sema.bindings.callBinding(for: call) else {
            Issue.record("unqualified invokeOnCompletion call was not bound")
            return
        }
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let receiver = try #require(signature.receiverType)
        guard case let .classType(receiverClass) = sema.types.kind(of: receiver) else {
            Issue.record("expected Job extension receiver, got \(receiver)")
            return
        }
        #expect(sema.symbols.symbol(receiverClass.classSymbol)?.fqName == [
            ctx.interner.intern("kotlinx"),
            ctx.interner.intern("coroutines"),
            ctx.interner.intern("Job"),
        ])
    }

    /// KUU-4501: an unqualified call inside a nullable-receiver scope must
    /// not bind a non-null extension — kotlinc rejects it. The implicit
    /// receiver fallback previously matched on the non-null core and bound
    /// the nullable value unsoundly.
    @Test func nullableImplicitReceiverRejectsNonNullExtension() throws {
        let ctx = try semaContext(from: """
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun viaNullable(s: String?): Int = scopeOf(s) { firstCode() }
        """, expecting: [.anySeverity("KSWIFTK-SEMA-0026", atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0026" })
    }

    /// The same fallback must keep resolving receivers whose nullability
    /// does satisfy the declared extension receiver.
    @Test func nullableImplicitReceiverStillResolvesCompatibleExtensions() throws {
        let ctx = try semaContext(from: """
        fun <T, R> scopeOf(receiver: T, block: T.() -> R): R = receiver.block()
        fun String.firstCode(): Int = 1
        fun String?.safeCode(): Int = 2
        fun viaNullableExt(): Int = scopeOf(null as String?) { safeCode() }
        fun viaNonNull(): Int = scopeOf("ab") { firstCode() }
        fun String.outer(): Int = scopeOf(null as String?) { firstCode() }
        """, includeStdlib: false)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

/// KUU-4310: on a function-typed implicit receiver, unqualified
/// `invoke(args)` is the implicit-receiver member `this.invoke`. Kotlin's
/// call tower resolves receiver members before package/import/star-import
/// scope tiers, so an *applicable* scope-level `invoke` must not win merely
/// by resolving — the KUU-4271 fallback only covers scope candidates that
/// all fail. When `this.invoke` itself is inapplicable the tower continues
/// outward and the scope candidate still wins.
@Suite
struct ImplicitReceiverFunctionTypeInvokePriorityTests {
    @Test
    func applicableScopeInvokeYieldsToFunctionTypeReceiverInvoke() throws {
        let scope = """
        package a
        fun invoke(x: Int): String = "scope:$x"
        """
        let use = """
        package b
        import a.*
        fun ((Int) -> Unit).callIt() {
            val r = invoke(5)
            val check: Unit = r
        }
        """
        let ctx = try semaContext(from: [scope, use], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
        #expect(sema.bindings.callableValueCallBinding(for: call)?.implicitInvokeReceiverExpr != nil)
    }

    @Test
    func samePackageScopeInvokeYieldsToFunctionTypeReceiverInvoke() throws {
        let source = """
        package b
        fun invoke(x: Int): String = "scope:$x"
        fun ((Int) -> Unit).callIt() {
            val r = invoke(5)
            val check: Unit = r
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
    }

    /// The receiver-tier candidate only wins while it is applicable: an
    /// argument `this.invoke` cannot accept continues the tower outward to
    /// the scope `invoke` (kotlinc resolves `invoke("x")` here to
    /// `a.invoke(String): String`).
    @Test
    func inapplicableReceiverInvokeFallsThroughToScopeInvoke() throws {
        let scope = """
        package a
        fun invoke(x: String): String = "scope:$x"
        """
        let use = """
        package b
        import a.*
        fun ((Int) -> Unit).callIt() {
            val r = invoke("x")
            val check: String = r
        }
        """
        let ctx = try semaContext(from: [scope, use], includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }

    /// kotlinc keeps the receiver-tier candidate even when its return type
    /// mismatches the expected type — the error surfaces at the use site,
    /// not by falling through to a scope overload.
    @Test
    func expectedTypeMismatchKeepsReceiverInvoke() throws {
        let scope = """
        package a
        fun invoke(x: Int): String = "scope:$x"
        """
        let use = """
        package b
        import a.*
        fun ((Int) -> Unit).callIt() {
            val s: String = invoke(5)
        }
        """
        let ctx = try semaContext(from: [scope, use], expecting: [.error(atLeast: true)], includeStdlib: false)
        #expect(ctx.diagnostics.hasError)
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.unitType)
    }

    /// A local function named `invoke` occupies a nearer tower level than
    /// the implicit receiver and keeps its priority.
    @Test
    func localFunctionInvokeKeepsPrecedence() throws {
        let source = """
        package b
        fun ((Int) -> Unit).callIt() {
            fun invoke(x: Int): String = "local:$x"
            val r = invoke(5)
            val check: String = r
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }

    /// A local function-typed value named `invoke` shadows the receiver
    /// member the same way.
    @Test
    func localValueInvokeKeepsPrecedence() throws {
        let source = """
        package b
        fun ((Int) -> Unit).callIt() {
            val invoke: (Int) -> String = { "local:$it" }
            val r = invoke(5)
            val check: String = r
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.stringType)
    }

    /// KUU-4209: inside a nested lambda that supplies its own receiver, an
    /// unqualified `invoke(...)` still reaches the *outer* function-typed
    /// receiver — the `flow { emit(invoke()) }` shape of kotlinx-coroutines'
    /// `(() -> T).asFlow()`. The binding must record a labeled `this` so KIR
    /// captures the outer receiver instead of reading the innermost `this`.
    @Test
    func invokeResolvesOnOuterFunctionTypedReceiverInsideNestedLambda() throws {
        let source = """
        package b
        class Box
        fun (() -> Int).callInLambda(block: Box.() -> Unit): Int {
            var result = -1
            val l: Box.() -> Unit = { result = invoke() }
            l(Box())
            return result
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(nameRefCallExprID(named: "invoke", in: ast, interner: ctx.interner))
        #expect(sema.bindings.exprType(for: call) == sema.types.intType)
        let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
        let receiverExpr = try #require(binding.implicitInvokeReceiverExpr)
        guard case let .thisRef(label, _) = ast.arena.expr(receiverExpr) else {
            Issue.record("expected synthesized thisRef, got \(String(describing: ast.arena.expr(receiverExpr)))")
            return
        }
        #expect(label != nil)
    }

    /// The innermost function-typed receiver still wins when the tower
    /// holds function-typed receivers at several levels.
    @Test
    func innermostFunctionTypedReceiverInvokeWins() throws {
        let source = """
        package b
        class Box
        fun (() -> Int).outer(block: (() -> Int).() -> Unit): Int {
            var result = -1
            val l: (() -> Int).() -> Unit = { result = invoke() + invoke() }
            l({ 20 })
            return result
        }
        """
        let ctx = try semaContext(from: source, includeStdlib: false)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let calls = allExprIDs(in: ast, path: ctx.inputPath(), ctx: ctx) { _, expr in
            guard case let .call(callee, _, _, _) = expr,
                  let calleeExpr = ast.arena.expr(callee),
                  case let .nameRef(name, _) = calleeExpr
            else { return false }
            return ctx.interner.resolve(name) == "invoke"
        }
        #expect(calls.count == 2)
        for call in calls {
            let binding = try #require(sema.bindings.callableValueCallBinding(for: call))
            let receiverExpr = try #require(binding.implicitInvokeReceiverExpr)
            // Both invokes target the lambda's own `() -> Int` receiver,
            // so the synthesized this must be unlabeled.
            guard case let .thisRef(label, _) = ast.arena.expr(receiverExpr) else {
                Issue.record("expected synthesized thisRef")
                return
            }
            #expect(label == nil)
        }
    }
}
#endif
