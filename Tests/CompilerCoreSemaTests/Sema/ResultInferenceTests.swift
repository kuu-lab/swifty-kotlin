#if canImport(Testing)
@testable import CompilerCore
import Foundation
import Testing
@testable import CompilerTestSupport

@Suite
struct ResultSafeLetElvisInferenceTests {
    @Test
    func testSafeLetFailureUsesElvisFallbackResultType() throws {
        let sources = [
            """
            package resultElvisCall
            val RESUME = Result.success(Unit)
            fun f(continuation: (Result<Unit>) -> Unit, throwable: Throwable?) =
                continuation(throwable?.let { Result.failure(it) } ?: RESUME)
            """,
            """
            package resultElvisLocal
            fun f(throwable: Throwable?): Result<Unit> {
                val fallback: Result<Unit> = Result.success(Unit)
                return throwable?.let { Result.failure(it) } ?: fallback
            }
            """,
            """
            package resultElvisMismatch
            val RESUME = Result.success(Unit)
            fun f(throwable: Throwable?): Result<String> =
                throwable?.let { Result.failure(it) } ?: RESUME
            """,
            """
            package ordinaryElvisHeterogeneous
            fun f(value: String?): Any = value?.let { "text" } ?: 42
            """,
            """
            package resultElvisMemberCompanion
            import kotlin.coroutines.*
            interface Task { val continuation: Continuation<Unit> }
            class Write(override val continuation: Continuation<Unit>) : Task {
                fun resume() = continuation.resumeWith(RESUME)
                fun resume(throwable: Throwable? = null) =
                    continuation.resumeWith(throwable?.let { Result.failure(it) } ?: RESUME)
                companion object { val RESUME = Result.success(Unit) }
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(2) {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-INFER", in: diagnostics)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: diagnostics)
            }
            assertHasDiagnostic(
                "KSWIFTK-SEMA-0469",
                in: diagnosticsForPath(paths[2], in: ctx)
            )
            assertNoDiagnostic(
                "KSWIFTK-TYPE-0001",
                in: diagnosticsForPath(paths[3], in: ctx)
            )
            let memberCompanionDiagnostics = diagnosticsForPath(paths[4], in: ctx)
            assertNoDiagnostic("KSWIFTK-SEMA-INFER", in: memberCompanionDiagnostics)
            assertNoDiagnostic("KSWIFTK-TYPE-0001", in: memberCompanionDiagnostics)
        }
    }

    @Test
    func testDirectArgumentResultFailureUsesParameterTypeVariable() throws {
        // `Result.failure`'s type parameter appears only in its return type,
        // so a direct argument needs the outer parameter's `Result<T>`
        // propagated as its expected type. A class type parameter
        // (`Gun<TSubject>`) is rigid in the caller and binds the nested call's
        // `T` — this is ktor-utils' `SuspendFunctionGun.resumeRootWith`
        // (KUU-3916). A callee *function* type parameter the expected type
        // cannot pin stays underdetermined, matching kotlinc (KUU-3908).
        let sources = [
            """
            package resultClassTypeParam
            class Gun<TSubject> {
                fun resumeRootWith(result: Result<TSubject>) {}
                fun test(exception: Throwable) {
                    resumeRootWith(Result.failure(exception))
                }
            }
            """,
            """
            package resultConcreteParam
            fun takesResultInt(r: Result<Int>) {}
            fun g(e: Throwable) {
                takesResultInt(Result.failure(e))
            }
            """,
            """
            package resultNamedArgument
            class Gun<TSubject> {
                fun resumeRootWith(tag: Int, result: Result<TSubject>) {}
                fun test(exception: Throwable) {
                    resumeRootWith(tag = 0, result = Result.failure(exception))
                }
            }
            """,
            """
            package resultReturnPinned
            fun <T> takesResult(r: Result<T>): T = r.getOrThrow()
            fun <T> f(e: Throwable): T = takesResult(Result.failure(e))
            """,
            """
            package resultUnderdetermined
            fun <T> takesResult(r: Result<T>) {}
            fun <T> f(e: Throwable) {
                takesResult(Result.failure(e))
            }
            """,
        ]
        try withTemporaryFiles(contents: sources) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: true)
            try runSema(ctx)
            for path in paths.prefix(4) {
                let diagnostics = diagnosticsForPath(path, in: ctx)
                assertNoDiagnostic("KSWIFTK-SEMA-INFER", in: diagnostics)
                assertNoDiagnostic("KSWIFTK-TYPE-0001", in: diagnostics)
            }
            assertHasDiagnostic(
                "KSWIFTK-SEMA-INFER",
                in: diagnosticsForPath(paths[4], in: ctx)
            )
        }
    }

    /// An extension's own type parameter is only bounded by the receiver:
    /// `Array<out T>.contentDeepEquals(Array<out T>)` takes differently typed
    /// arrays with `T` inferred as their common supertype, so the receiver's
    /// argument must not become the nested argument call's expected type.
    @Test
    func testExtensionTypeParameterIsNotPinnedByReceiverForNestedArgument() throws {
        let source = """
        package extensionReceiverTypeParameter
        class Box<out T>(val value: T)
        fun <T> box(value: T): Box<T> = Box(value)
        fun <T> Box<out T>.sameShape(other: Box<out T>): Boolean = true
        fun check(): Boolean = box(1).sameShape(box("s"))
        """
        let ctx = try semaContext(from: source, includeStdlib: true)
        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}

/// KUU-564: `Result<Nothing>` must let `getOrElse` infer its fallback type.
@Suite
struct ResultNothingGetOrElseInferenceTests {
    @Test func testNothingResultGetOrElseInfersFallbackType() throws {
        let source = """
        fun inferred(): Int {
            val direct = runCatching { error("boom") }.getOrElse { -2 }
            val chained = runCatching { error("boom") }.onFailure { println(it.message) }.getOrElse { -4 }
            return direct + chained
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let getOrElseCalls = memberCallExprIDs(
            named: "getOrElse",
            in: ast,
            path: ctx.inputPath(),
            ctx: ctx,
            interner: ctx.interner
        )
        #expect(getOrElseCalls.count >= 2)
        #expect(getOrElseCalls.allSatisfy { sema.bindings.exprType(for: $0) == sema.types.intType })
    }

    @Test func testGetOrElseStillRejectsFallbackOutsideExpectedType() throws {
        let source = """
        fun incompatible(): Int {
            val result: Result<Int> = runCatching { 1 }
            return result.getOrElse { "wrong" }
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
    }

    /// KUU-4180: `getOrElse` is `<R, T : R>` — the fallback may return any
    /// supertype of the element, so the implicit receiver must reach the
    /// bundled generic extension, not pin the callback return to `T`.
    @Test func testImplicitReceiverGetOrElseAllowsSupertypeFallback() throws {
        let source = """
        class CompletedExceptionally(val cause: Throwable)

        fun <T> Result<T>.toState(): Any? = getOrElse { CompletedExceptionally(it) }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    /// KUU-4180: `getOrDefault(defaultValue: R)` is `<R, T : R>` too — an
    /// unqualified call on an implicit `Result<T>` receiver must infer the
    /// join of the element and default types rather than pinning to `T`.
    @Test func testImplicitReceiverGetOrDefaultAllowsSupertypeDefault() throws {
        let source = """
        fun <T> Result<T>.describe(): Any? = getOrDefault("empty")
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }

    @Test func implicitResultCallsUseScopedExtensionsAndNamedArguments() throws {
        let ctx = try semaContext(from: """
        class Nested(val marker: String)
        inline fun <R> nested(block: Nested.() -> R): R = Nested("dsl").block()

        fun <T> Result<T>.ordinaryDefault(): Any? = getOrDefault(defaultValue = "default")
        fun Result<Int>.ordinaryElse(): Any = getOrElse<Any, Int>(onFailure = { "else" })
        fun Result<Int>.outerDefault(): Any = nested { getOrDefault(defaultValue = marker) }
        fun Result<Int>.lexicalDefault(): String {
            fun Result<Int>.getOrDefault(defaultValue: String): String = defaultValue
            return getOrDefault(defaultValue = "local")
        }
        fun Result<Int>.lexicalElse(): String {
            fun Result<Int>.getOrElse(onFailure: (Throwable) -> String): String = "local"
            return getOrElse { "other" }
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let names = Set(["getOrDefault", "getOrElse"].map(ctx.interner.intern))
        let userBindings = sema.bindings.callBindings.filter { isUserSourceExpr($0.key, in: ctx) }
        let calls = userBindings.values.compactMap { binding -> SemanticSymbol? in
            guard let declaration = sema.symbols.symbol(binding.chosenCallee),
                  names.contains(declaration.name)
            else { return nil }
            return declaration
        }
        #expect(calls.filter { $0.fqName.first == ctx.interner.intern("kotlin") }.count == 3)
        #expect(calls.filter { $0.flags.contains(.localFunction) }.count == 2)
    }

    @Test func implicitResultCallsRejectUnknownArgumentLabels() throws {
        _ = try semaContext(from: """
        fun Result<Int>.invalid() {
            getOrDefault(wrong = -1)
            getOrElse(wrong = { _: Throwable -> -1 })
        }
        """, expecting: [.error("KSWIFTK-SEMA-0002", count: 2)], includeStdlib: true)
    }

    @Test func testGetOrDefaultResolvesGenericSourceExtension() throws {
        let ctx = try semaContext(from: """
        fun widened(value: Result<Int>): Any =
            value.getOrDefault(defaultValue = "fallback")
        fun explicit(value: Result<Int>): Any =
            value.getOrDefault<Any, Int>("fallback")
        fun safe(value: Result<Int>?): Int? = value?.getOrDefault(-1)
        fun <T> Result<T>.implicit(): Any? = getOrDefault("fallback")
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "getOrDefault"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(calls.count == 4)
        for call in calls {
            #expect(call.substitutedTypeArguments.count == 2)
            #expect(call.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: call.chosenCallee))
            #expect(signature.receiverType != nil)
            #expect(signature.classTypeParameterCount == 0)
        }
    }

    @Test func getOrElseSelectsGenericInlineExtensionForNamedAndSafeCalls() throws {
        let ctx = try semaContext(from: """
        fun fallback(error: Throwable): String = "fallback"
        fun widened(value: Result<Int>): Any = value.getOrElse(onFailure = ::fallback)
        fun safe(value: Result<Int>?): Int? = value?.getOrElse { 7 }
        fun nonLocal(value: Result<Int>): Int {
            value.getOrElse { return 17 }
            return 31
        }
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "getOrElse"].map(ctx.interner.intern)
        let calls = sema.bindings.callBindings.values.filter {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        }
        #expect(calls.count == 3)
        for call in calls {
            #expect(call.substitutedTypeArguments.count == 2)
            #expect(call.parameterMapping == [0: 0])
            let signature = try #require(sema.symbols.functionSignature(for: call.chosenCallee))
            #expect(signature.receiverType != nil)
            #expect(signature.classTypeParameterCount == 0)
        }
    }

    /// KUU-4180: same `<R, T : R>` shape through an explicit `this`
    /// receiver, which takes the member-call path directly.
    @Test func testExplicitReceiverGetOrElseAllowsSupertypeFallback() throws {
        let source = """
        class CompletedExceptionally(val cause: Throwable)

        fun <T> Result<T>.toState(): Any? = this.getOrElse { CompletedExceptionally(it) }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        #expect(!ctx.diagnostics.hasError, "Unexpected diagnostics: \(ctx.diagnostics.diagnostics)")
    }
}

/// KUU-4042: `Result.fold`'s shared `R` must be inferred from both transform
/// results. The failure transform is analysed with `R` still open, so
/// `err.fold({ it + 1 }, { it.message })` joins `Int` and `String?` instead of
/// pinning `R` to the success transform's `Int` and failing with a return
/// type mismatch on `it.message`.
@Suite
struct ResultFoldLambdaInferenceTests {
    @Test func testFoldJoinsBothTransformReturnTypes() throws {
        let source = """
        fun main() {
            val err: Result<Int> = Result.failure(IllegalStateException("e1"))
            println(err.fold({ it + 1 }, { it.message }))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func testFoldNamedArgumentsJoinBothTransformReturnTypes() throws {
        let source = """
        fun main() {
            val err: Result<Int> = Result.failure(IllegalStateException("e1"))
            println(err.fold(onSuccess = { it + 1 }, onFailure = { it.message }))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    @Test func testFoldDeclaresOfficialArgumentLabels() throws {
        let ctx = try semaContext(from: """
        fun folded(value: Result<Int>): Any =
            value.fold(onSuccess = { it + 1 }, onFailure = { "fallback" })
        """, includeStdlib: true)
        let sema = try #require(ctx.sema)
        let foldName = ["kotlin", "fold"].map(ctx.interner.intern)
        let binding = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.fqName == foldName
        })
        let signature = try #require(sema.symbols.functionSignature(for: binding.chosenCallee))
        let labels = signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0)?.name
        }.map(ctx.interner.resolve)
        #expect(labels == ["onSuccess", "onFailure"])
    }

    @Test func foldBindsInlineExtensionWithReorderedNamedArguments() throws {
        let ctx = try semaContext(from: """
        fun folded(value: Result<Int>?): Int? =
            value?.fold(onFailure = { -1 }, onSuccess = { it + 1 })
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let name = ["kotlin", "fold"].map(ctx.interner.intern)
        let call = try #require(sema.bindings.callBindings.values.first {
            sema.symbols.symbol($0.chosenCallee)?.fqName == name
        })
        #expect(call.parameterMapping == [0: 1, 1: 0])
        #expect(call.substitutedTypeArguments == [sema.types.intType, sema.types.intType])
        let signature = try #require(sema.symbols.functionSignature(for: call.chosenCallee))
        let labels = signature.valueParameterSymbols.compactMap {
            sema.symbols.symbol($0)?.name
        }.map(ctx.interner.resolve)
        #expect(labels == ["onSuccess", "onFailure"])
        #expect(signature.valueParameterAllowsNonLocalReturn == [true, true])
    }

    @Test func testFoldStillRejectsTransformReturnOutsideExpectedType() throws {
        let source = """
        fun main() {
            val err: Result<Int> = Result.failure(IllegalStateException("e1"))
            val folded: Int = err.fold({ "s" }, { "t" })
            println(folded)
        }
        """

        let ctx = try semaContext(from: source, expecting: [.anySeverity("KSWIFTK-SEMA-0469", atLeast: true)], includeStdlib: true)

        assertHasDiagnostic("KSWIFTK-SEMA-0469", in: ctx)
    }

    /// The same shared-variable shape on a user-declared generic call:
    /// an earlier lambda's inferred type must not seed a variable that only
    /// occurs in the next lambda's return position.
    @Test func testGenericCallJoinsSharedLambdaReturnVariable() throws {
        let source = """
        fun <R> myFold(x: Int, ok: (Int) -> R, fail: (Throwable) -> R): R = ok(x)
        fun main() {
            println(myFold(3, { it + 1 }, { it.message }))
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }

    /// `R` occurring in the accumulator lambda's input position must still be
    /// pinned by the seed argument, exactly like `Iterable.fold`.
    @Test func testAccumulatorLambdaStillPinsSharedInputVariable() throws {
        let source = """
        fun <A, R> accumulate(seed: R, values: List<A>, op: (R, A) -> R): R = seed
        fun main() {
            println(accumulate(0, listOf(1, 2)) { acc, e -> acc + e })
        }
        """

        let ctx = try semaContext(from: source, includeStdlib: true)

        let errors = ctx.errorDiagnostics
        #expect(errors.isEmpty, "\(errors)")
    }
}
#endif

@Suite
struct ResultInlineObserverExtensionTests {
    @Test func observersPreserveGenericResultAndInlineCallbackContract() throws {
        let ctx = try semaContext(from: """
        fun observe(value: Int) {}
        fun <T> success(value: Result<T>): Result<T> = value.onSuccess<T>(action = {})
        fun failure(value: Result<Int>?): Result<Int>? =
            value?.onFailure(action = { println(it.message) })
        fun reference(value: Result<Int>): Result<Int> = value.onSuccess(action = ::observe)
        """, includeStdlib: true)
        #expect(ctx.errorDiagnostics.isEmpty)
        let sema = try #require(ctx.sema)
        let names = Set(["onSuccess", "onFailure"].map { ["kotlin", $0].map(ctx.interner.intern) })
        let calls = sema.bindings.callBindings.values.filter { binding in
            sema.symbols.symbol(binding.chosenCallee).map { names.contains($0.fqName) } == true
        }
        #expect(calls.count == 3)
        for call in calls {
            let signature = try #require(sema.symbols.functionSignature(for: call.chosenCallee))
            #expect(signature.receiverType == signature.returnType)
            #expect(signature.classTypeParameterCount == 0)
            #expect(signature.valueParameterAllowsNonLocalReturn == [true])
            #expect(call.substitutedTypeArguments.count == 1)
            #expect(call.parameterMapping == [0: 0])
            let parameter = try #require(signature.valueParameterSymbols.first)
            #expect(sema.symbols.symbol(parameter).map { ctx.interner.resolve($0.name) } == "action")
        }
    }
}
