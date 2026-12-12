#if canImport(Testing)
@testable import CompilerCore
import Testing
@testable import CompilerTestSupport

@Suite
struct CompanionMemberExtensionImportTests {
    private let declaration = """
        package sample.library
        class Token(val x: Int) {
            companion object {
                inline fun Token.wrapCause(w: (Int) -> Int = { it }): Int = w(x)
            }
        }
        """

    @Test func testImportedCompanionMemberExtensionResolvesAndLowers() throws {
        let usage = """
            package sample.usage
            import sample.library.Token
            import sample.library.Token.Companion.wrapCause

            fun use(t: Token): Int = t.wrapCause()
            fun useWithArgument(t: Token): Int = t.wrapCause { it + 1 }
            """
        let ctx = try kirContext(from: [declaration, usage], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    @Test func testUnimportedCompanionMemberExtensionIsNotGloballyVisible() throws {
        let usage = """
            package sample.usage
            import sample.library.Token

            fun use(t: Token): Int = t.wrapCause()
            """
        let ctx = try semaContext(from: [declaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0024", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0024", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }

    @Test(arguments: [false, true])
    func companionExtensionPropertyRequiresImport(imported: Bool) throws {
        let declaration = """
        package sample.library
        class Token {
            companion object {
                val Int.doubled: Int get() = this * 2
            }
        }
        """
        let usage = """
        package sample.usage
        \(imported ? "import sample.library.Token.Companion.doubled" : "import sample.library.*")
        fun use(): Int = 3.doubled
        """
        try withTemporaryFiles(contents: [declaration, usage]) { paths in
            let ctx = makeCompilationContext(inputs: paths, includeStdlib: false)
            try runSema(ctx)
            #expect(ctx.diagnostics.hasError == !imported, "Got: \(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func companionArgumentProvidesExtensionPropertyReceiver() throws {
        let source = """
        class Token {
            companion object {
                val Int.doubled: Int get() = this * 2
            }
        }
        fun <T, R> inScope(receiver: T, block: T.() -> R): R = receiver.block()
        fun use(): Int = inScope(Token) { 3.doubled }
        """
        _ = try SemaFixture(surface: "companion argument receiver", includeStdlib: true).make(source: source)
    }

    @Test
    func importedCompanionExtensionPreservesFBoundedClassType() throws {
        let declaration = """
        package sample
        interface Copyable<T> where T : Throwable, T : Copyable<T> {
            fun createCopy(): T?
        }
        internal val CLOSED = Tok(null)
        internal class Tok(private val origin: Throwable?) {
            companion object {
                inline fun Tok.wrapCause(wrap: (Throwable) -> Throwable): Throwable? {
                    return when (origin) {
                        null -> null
                        is Copyable<*> -> origin.createCopy()
                        else -> wrap(origin)
                    }
                }
            }
        }
        """
        let usage = """
        package sample
        import sample.Tok.Companion.wrapCause

        class Bar {
            fun copy(): Throwable? {
                val x: Tok = CLOSED
                return x.wrapCause { it }
            }
        }
        """
        let ctx = try semaContext(from: [declaration, usage], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let call = try #require(memberCallExprIDs(
            named: "wrapCause",
            in: ast,
            path: ctx.inputPath(1),
            ctx: ctx,
            interner: ctx.interner
        ).first)
        #expect(sema.bindings.callBinding(for: call)?.chosenCallee != nil)
    }

    @Test
    func importedCloseTokenCompanionExtensionsPreserveOwnerType() throws {
        let closeToken = """
        package io.ktor.utils.io
        import kotlinx.coroutines.CancellationException
        import kotlinx.coroutines.CopyableThrowable
        import kotlinx.coroutines.ExperimentalCoroutinesApi

        internal fun newCloseToken() = CloseToken(null)
        internal val CLOSED = CloseToken(null)
        internal val CLOSED_FROM_FUNCTION = newCloseToken()
        internal fun requireCloseToken(): CloseToken = CLOSED_FROM_FUNCTION
        internal open class ClosedByteChannelException(cause: Throwable? = null) : Throwable(cause)
        internal class ClosedReadChannelException(cause: Throwable? = null) : ClosedByteChannelException(cause)
        internal class ClosedWriteChannelException(cause: Throwable? = null) : ClosedByteChannelException(cause)

        @OptIn(ExperimentalCoroutinesApi::class)
        internal class CloseToken(private val origin: Throwable?) {
            companion object {
                inline fun CloseToken.wrapCause(
                    wrap: (Throwable) -> Throwable = ::ClosedByteChannelException
                ): Throwable? {
                    return when (origin) {
                        null -> null
                        is CopyableThrowable<*> -> origin.createCopy()
                        is CancellationException -> CancellationException(origin.message, origin)
                        else -> wrap(origin)
                    }
                }

                inline fun CloseToken.throwOrNull(wrap: (Throwable) -> Throwable): Unit? =
                    wrapCause(wrap)?.let { throw it }
            }
        }
        """
        let byteChannel = """
        package io.ktor.utils.io
        import io.ktor.utils.io.CloseToken.Companion.throwOrNull
        import io.ktor.utils.io.CloseToken.Companion.wrapCause
        import kotlinx.atomicfu.atomic

        class ByteChannel {
            private val _closedCause = atomic<CloseToken?>(null)

            fun readBufferCause(): Unit? = _closedCause.value?.throwOrNull(::ClosedReadChannelException)

            fun closedCause(): Throwable? = _closedCause.value?.wrapCause()

            fun close() {
                if (!_closedCause.compareAndSet(expect = null, update = CLOSED)) return
            }
        }
        """
        let sinkByteWriteChannel = """
        package io.ktor.utils.io
        import io.ktor.utils.io.CloseToken.Companion.wrapCause
        import kotlinx.atomicfu.atomic

        class SinkByteWriteChannel {
            private val closed = atomic<CloseToken?>(null)

            fun closedCause(): Throwable? = closed.value?.wrapCause()

            fun close() {
                if (!closed.compareAndSet(expect = null, update = CLOSED)) return
            }

            fun cancel(cause: Throwable?) {
                val token = if (cause == null) CLOSED else CloseToken(cause)
                if (!closed.compareAndSet(expect = null, update = token)) return
            }
        }
        """
        let ctx = try semaContext(from: [byteChannel, closeToken, sinkByteWriteChannel], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")
    }

    private let companionExtensionDeclaration = """
        package sample.library
        class Box<T> {
            companion object
        }
        fun <T> Box.Companion.make(v: T): Box<T> = Box()
        """

    private func callableReferenceExprID(
        named name: String,
        in ast: ASTModule,
        path: String,
        ctx: CompilationContext
    ) -> ExprID? {
        allExprIDs(in: ast, path: path, ctx: ctx) { _, expr in
            guard case let .callableRef(_, member, _) = expr else { return false }
            return ctx.interner.resolve(member) == name
        }.first
    }

    @Test
    func importedCompanionExtensionCallableReferenceBindsSingleton() throws {
        let usage = """
            package sample.usage
            import sample.library.Box
            import sample.library.Box.Companion.make

            fun use(): Box<Int> {
                val f: (Int) -> Box<Int> = ::make
                return f(1)
            }
            """
        let ctx = try kirContext(from: [companionExtensionDeclaration, usage], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(callableReferenceExprID(
            named: "make",
            in: ast,
            path: ctx.inputPath(1),
            ctx: ctx
        ))
        let binding = try #require(sema.bindings.callableReferenceBinding(for: reference))
        let dispatchReceiver = try #require(binding.dispatchReceiverSymbol)
        #expect(sema.symbols.symbol(dispatchReceiver)?.kind == .object)

        let referenceType = try #require(sema.bindings.exprType(for: reference))
        guard case let .functionType(function) = sema.types.kind(of: referenceType) else {
            Issue.record("Expected a function type for the callable reference.")
            return
        }
        #expect(function.receiver == nil)
        #expect(function.params.count == 1)
    }

    @Test
    func importedCompanionExtensionCallableReferenceSupportsAlias() throws {
        let usage = """
            package sample.usage
            import sample.library.Box
            import sample.library.Box.Companion.make as buildBox

            fun use(): Box<Int> {
                val f: (Int) -> Box<Int> = ::buildBox
                return f(1)
            }
            """
        let ctx = try kirContext(from: [companionExtensionDeclaration, usage], includeStdlib: true)
        #expect(!ctx.diagnostics.hasError, "Got: \(ctx.diagnostics.diagnostics)")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let reference = try #require(callableReferenceExprID(
            named: "buildBox",
            in: ast,
            path: ctx.inputPath(1),
            ctx: ctx
        ))
        #expect(sema.bindings.callableReferenceBinding(for: reference)?.dispatchReceiverSymbol != nil)
    }

    @Test
    func unimportedCompanionExtensionCallableReferenceIsRejected() throws {
        let usage = """
            package sample.usage
            import sample.library.Box

            fun use(): Box<Int> {
                val f: (Int) -> Box<Int> = ::make
                return f(1)
            }
            """
        let ctx = try semaContext(from: [companionExtensionDeclaration, usage], expecting: [.anySeverity("KSWIFTK-SEMA-0022", atLeast: true)], includeStdlib: true)
        assertHasDiagnostic("KSWIFTK-SEMA-0022", in: diagnosticsForPath(ctx.inputPath(1), in: ctx))
    }
}

@Suite
struct CompanionNestedConstructorResolutionTests {
    @Test func companionCallIncludesNestedGenericConstructorAlongsideFactory() throws {
        let ctx = try semaContext(from: """
        class A {
            companion object {
                fun Choice(f: (String) -> Int): Int = 1
                fun make(xs: List<Int>, f: (String) -> Int): Choice<Int> = Choice(xs, f)
            }
            class Choice<T>(val xs: List<T>, val f: (String) -> Int, val marker: Int = 0)
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        let classSymbol = try #require(ctx.symbol("A.Choice"))

        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
        #expect(sema.symbols.parentSymbol(for: binding.chosenCallee) == classSymbol)
        #expect(sema.bindings.exprType(for: call) == sema.types.make(.classType(ClassType(
            classSymbol: classSymbol,
            args: [.invariant(sema.types.intType)],
            nullability: .nonNull
        ))))
    }

    @Test func localCallableShadowsSameNamedNestedConstructor() throws {
        let ctx = try semaContext(from: """
        class A {
            companion object {
                fun make(xs: List<Int>, f: (String) -> Int): String {
                    fun Choice(xs: List<Int>, f: (String) -> Int): String = "local"
                    return Choice(xs, f)
                }
            }
            class Choice<T>(val xs: List<T>, val f: (String) -> Int)
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))

        #expect(chosen.kind == .function)
        #expect(chosen.flags.contains(.localFunction))
    }

    @Test func inaccessibleNestedConstructorYieldsToApplicableCompanionFunction() throws {
        let ctx = try semaContext(from: """
        class A {
            companion object {
                fun Choice(value: Number): String = "factory"
                fun make(): String = Choice(1)
            }
            class Choice private constructor(val value: Int)
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.kind == .function)
    }

    @Test func abstractNestedClassDoesNotHideApplicableCompanionFunction() throws {
        let ctx = makeContextFromSource("""
        class A {
            companion object {
                fun Choice(value: Number): String = "factory"
                fun make(): String = Choice(1)
            }
            abstract class Choice(val value: Int)
        }
        """, includeStdlib: true)

        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-ABSTRACT" }, "Unexpected diagnostics: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0002" }, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.kind == .function)
    }

    @Test func hiddenDeprecatedFactoryDoesNotSuppressMatchingConstructor() throws {
        let ctx = try semaContext(from: """
        class A {
            companion object {
                @Deprecated("hidden compatibility factory", level = DeprecationLevel.HIDDEN)
                fun Choice(xs: List<Int>, f: (String) -> Int, marker: Int = 0): Choice? = null
                fun make(xs: List<Int>, f: (String) -> Int): Choice = Choice(xs, f)
            }
            class Choice(val xs: List<Int>, val f: (String) -> Int, val marker: Int = 0)
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")
        #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-DEPRECATED" })

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
    }

    @Test func typeAliasStillResolvesItsUnderlyingConstructor() throws {
        let ctx = try semaContext(from: """
        package sample
        class Box(val value: Int)
        typealias Alias = Box
        fun make(): Box = Alias(1)
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Alias", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        #expect(sema.symbols.symbol(binding.chosenCallee)?.kind == .constructor)
    }

    @Test func applicableCompanionFunctionRemainsAConstructorCompetingCandidate() throws {
        let ctx = try semaContext(from: """
        class A {
            companion object {
                fun Choice(value: String): String = value
                fun make(): String = Choice("factory")
            }
            class Choice(val value: Int)
        }
        """, includeStdlib: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "Unexpected diagnostics: \(errors)")

        let sema = try #require(ctx.sema)
        let ast = try #require(ctx.ast)
        let call = try #require(nameRefCallExprID(named: "Choice", in: ast, interner: ctx.interner))
        let binding = try #require(sema.bindings.callBinding(for: call))
        let chosen = try #require(sema.symbols.symbol(binding.chosenCallee))
        #expect(chosen.kind == .function)
    }

    @Test func ambiguousCompanionOverloadsRemainAmbiguousWithNestedConstructor() throws {
        let ctx = makeContextFromSource("""
        interface Left
        interface Right
        class Both : Left, Right
        class A {
            companion object {
                fun Choice(value: Left): String = "left"
                fun Choice(value: Right): String = "right"
                fun make(value: Both) = Choice(value)
            }
            class Choice(value: Any)
        }
        """, includeStdlib: true)

        try runSema(ctx)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.filter { $0.code == "KSWIFTK-SEMA-0003" }.count == 1, "Expected ambiguity: \(errors)")
        #expect(!errors.contains { $0.code == "KSWIFTK-SEMA-0002" }, "Unexpected diagnostics: \(errors)")
    }
}
#endif
