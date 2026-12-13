@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

@Suite
struct BundledClassifierImportScopeTests {
    @Test(arguments: [
        ("fun probe() = Factory.value()", true),
        ("import java.util.Factory\nfun probe() = Factory.value()", false),
        ("import java.util.*\nfun probe() = Factory.value()", false),
        ("import java.util.Factory as Alias\nfun probe() = Alias.value()", false),
        ("fun probe() = java.util.Factory.value()", false),
        ("package java.util\nfun probe() = Factory.value()", false),
        ("object Factory { fun value(): Int = 9 }; fun probe() = Factory.value()", false),
    ])
    func bundledClassifierRequiresFileScopeVisibility(source: String, rejects: Bool) throws {
        let user = "/tmp/import-user-\(UUID().uuidString).kt"
        let bundled = "/tmp/import-bundled-\(UUID().uuidString).kt"
        let context = makeCompilationContext(inputs: [user, bundled], includeStdlib: false)
        _ = context.sourceManager.addFile(path: user, contents: Data(source.utf8))
        _ = context.sourceManager.addFile(path: bundled, contents: Data("""
        package java.util
        class Factory { companion object { fun value(): Int = 7 } }
        """.utf8), origin: .bundledStdlib)
        try runSema(context)
        #expect(context.diagnostics.hasError == rejects, "\(context.diagnostics.diagnostics)")
    }
}

@Suite
struct BundledInternalTypeVisibilityTests {
    private func context(_ source: String) -> CompilationContext {
        let userPath = "/tmp/visibility-user-\(UUID().uuidString).kt"
        let libraryPath = "/tmp/visibility-bundled-\(UUID().uuidString).kt"
        let ctx = makeCompilationContext(inputs: [userPath, libraryPath], includeStdlib: false)
        _ = ctx.sourceManager.addFile(path: userPath, contents: Data(source.utf8))
        _ = ctx.sourceManager.addFile(
            path: libraryPath,
            contents: Data("""
            package library
            internal interface Hidden
            internal fun own(value: Hidden?): Hidden? = value
            class Owner {
                private class PrivateType
                protected class ProtectedType
                private fun ownPrivate(value: PrivateType?): PrivateType? = value
                protected fun ownProtected(value: ProtectedType?): ProtectedType? = value
            }
            """.utf8),
            origin: .bundledStdlib
        )
        return ctx
    }

    @Test(arguments: [
        "fun main() { val value: library.Hidden? = null }",
        "class Box<T>; fun main() { val value: Box<library.Hidden?>? = null }",
        "fun main() { val value: (() -> library.Hidden?)? = null }",
        "fun inspect(value: library.Hidden?) {}",
        "fun inspect(): library.Hidden? = null",
        "class Box<T>; fun inspect(value: Box<library.Hidden?>?) {}",
        "typealias HiddenAlias = library.Hidden",
        "class Probe { fun inspect(value: library.Hidden?) {} }",
        "class Probe { fun inspect(): library.Hidden? = null }",
        "class Probe { val value: library.Hidden? = null }",
        "class Probe(val value: library.Hidden?)",
        "class Probe<T : library.Hidden>",
        "fun <T : library.Hidden> inspect() {}",
        "class Probe { typealias HiddenAlias = library.Hidden }",
    ])
    func bundledInternalTypesAreRejectedInAnnotations(_ source: String) throws {
        let ctx = context(source)
        try runSema(ctx)
        #expect(ctx.diagnostics.diagnostics.contains {
            $0.severity == .error && $0.code == "KSWIFTK-SEMA-0044" && $0.message.contains("Hidden")
        }, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameModuleInternalTypesAndBundledOwnUseRemainAccessible() throws {
        let ctx = context("""
        internal interface Local
        class Box<T>
        internal fun inspect(value: Box<Local?>?): (() -> Local?)? = null
        internal class Probe(val value: Local?) { fun inspect(): Local? = value }
        """)
        try runSema(ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct BundledStdlibExtensionVisibilityTests {
    @Test(arguments: [false, true])
    func userExtensionPropertySurvivesBundledClassifierImport(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.ChannelResult

        public val ChannelResult<*>.holdsValue: Boolean get() = false

        fun probe(result: ChannelResult<Int>): Boolean = result.holdsValue
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func internalExtensionPropertyReadReportsInvisibleAccess(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.Channel

        fun probe(ch: Channel<Int>): Boolean {
            val result = ch.trySend(1)
            return result.holdsValue
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func internalExtensionVarWriteReportsInvisibleAccess() throws {
        let ctx = try semaContext(
            from: """
        import kotlin.native.ref.WeakReference

        @OptIn(ExperimentalNativeApi::class)
        fun probe() {
            val ref = WeakReference(Any())
            ref.pointer = null
        }
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func publicCompanionExtensionPropertyStillResolves(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.coroutines.channels.Channel

        fun probe(): Int = Channel.CONFLATED
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameModuleInternalExtensionPropertyRemainsAccessible() throws {
        let ctx = try semaContext(
            from: [
            "internal val String.secretTag: Int get() = length",
            "fun probe(): Int = \"ab\".secretTag",
        ],
            emit: .executable,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }

    @Test(arguments: [false, true])
    func bundledInternalBitwiseExtensionDoesNotEnterOverloadSet(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        try withTemporaryFile(contents: """
        fun probe(x: Int): Int = x and 1L
        """) { path in
            let ctx = makeCompilationContext(
                inputs: [path], emit: .executable,
                includeStdlib: true,
                allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
            )
            try runSema(ctx)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0473" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test
    func bundledInternalHelperIsUnresolvedNotInvisible() throws {
        try withTemporaryFile(contents: """
        fun probe(x: Int): Int = x.reverseBytes()
        """) { path in
            let ctx = makeCompilationContext(inputs: [path], emit: .executable, includeStdlib: true)
            try runSema(ctx)
            #expect(!ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                    "\(ctx.diagnostics.diagnostics)")
            #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0024" },
                    "\(ctx.diagnostics.diagnostics)")
        }
    }

    @Test(arguments: [false, true])
    func intInfixAndResolvesWithoutBundledInternal(
        allowDefaultStdlibLibrary: Bool
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        fun probe(a: Int, b: Int): Boolean {
            var zzAttributes = a and b
            if (zzAttributes and 1 == 1) {
                zzAttributes = zzAttributes shr 1
            }
            return zzAttributes and 1 == 1
        }
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
    }
}

@Suite
struct BundledStdlibSourceShadowingTests {
    private let declarations = """
    package kotlinx.coroutines.channels

    import kotlinx.coroutines.*
    import kotlin.coroutines.*

    public interface SendChannel<in E> {
        public suspend fun send(element: E)
    }

    public interface ProducerScope<in E> : CoroutineScope, SendChannel<E> {
        public val channel: SendChannel<E>
    }

    public interface ReceiveChannel<out E>

    public fun <E> CoroutineScope.produce(
        context: CoroutineContext = EmptyCoroutineContext,
        capacity: Int = 0,
        block: suspend ProducerScope<E>.() -> Unit
    ): ReceiveChannel<E> = TODO()

    public fun <E> CoroutineScope.produce(
        context: CoroutineContext = EmptyCoroutineContext,
        capacity: Int = 0,
        start: CoroutineStart = CoroutineStart.DEFAULT,
        onCompletion: CompletionHandler? = null,
        block: suspend ProducerScope<E>.() -> Unit
    ): ReceiveChannel<E> = TODO()
    """

    private let consumer = """
    package kotlinx.coroutines.flow

    import kotlinx.coroutines.*
    import kotlinx.coroutines.channels.*

    internal fun CoroutineScope.fixedPeriodTicker(): ReceiveChannel<Unit> {
        return produce(capacity = 0) {
            channel.send(Unit)
        }
    }
    """

    private let valPositionConsumer = """
    package kotlinx.coroutines.flow

    import kotlinx.coroutines.*
    import kotlinx.coroutines.channels.*

    internal fun CoroutineScope.valPositionTicker(): ReceiveChannel<Unit> {
        val values = produce(capacity = 0) {
            channel.send(Unit)
        }
        return values
    }

    internal fun CoroutineScope.valPositionNoCapacity(): ReceiveChannel<Unit> {
        val values = produce {
            send(Unit)
        }
        return values
    }

    internal fun CoroutineScope.valPositionFullOverload(): ReceiveChannel<Unit> {
        val values = produce(
            context = EmptyCoroutineContext,
            capacity = 0,
            start = CoroutineStart.DEFAULT
        ) {
            channel.send(Unit)
        }
        return values
    }
    """

    private func assertProduceCallsBindSourceDeclared(
        _ ctx: CompilationContext,
        expectedCount: Int
    ) throws {
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var chosenCount = 0
        for index in ast.arena.exprs.indices {
            let call = ExprID(rawValue: Int32(index))
            guard case let .call(callee, _, _, _) = ast.arena.expr(call),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  ctx.interner.resolve(name) == "produce"
            else {
                continue
            }
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(
                !symbol.flags.contains(.importedLibrary),
                "produce resolved to imported symbol \(symbol.fqName)"
            )
            chosenCount += 1
        }
        #expect(chosenCount == expectedCount)
    }

    @Test
    func sourceProduceShadowsBundledStdlibProduce() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [declarations, consumer], allowDefaultStdlibLibrary: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        try assertProduceCallsBindSourceDeclared(ctx, expectedCount: 1)
    }

    private let ensureActiveDeclarations = """
    package kotlinx.coroutines

    import kotlin.coroutines.CoroutineContext

    public fun CoroutineContext.ensureActive() {}
    """

    private let ensureActiveConsumer = """
    package kotlinx.coroutines

    import kotlin.coroutines.CoroutineContext

    fun check(newContext: CoroutineContext) {
        newContext.ensureActive()
    }
    """

    @Test
    func sourceEnsureActiveShadowsBundledStdlibEnsureActive() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [ensureActiveDeclarations, ensureActiveConsumer], allowDefaultStdlibLibrary: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        var chosenCount = 0
        for index in ast.arena.exprs.indices {
            let call = ExprID(rawValue: Int32(index))
            guard case let .memberCall(_, callee, _, _, _) = ast.arena.expr(call),
                  ctx.interner.resolve(callee) == "ensureActive"
            else {
                continue
            }
            let chosen = try #require(sema.bindings.callBinding(for: call)?.chosenCallee)
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(
                !symbol.flags.contains(.importedLibrary),
                "ensureActive resolved to imported symbol \(symbol.fqName)"
            )
            chosenCount += 1
        }
        #expect(chosenCount == 1)
    }

    @Test
    func sourceProduceBindsInValPosition() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: [declarations, valPositionConsumer], allowDefaultStdlibLibrary: true)
        let errors = ctx.diagnostics.diagnostics.filter { $0.severity == .error }
        #expect(errors.isEmpty, "\(errors.map { "\($0.code): \($0.message)" })")

        try assertProduceCallsBindSourceDeclared(ctx, expectedCount: 3)
    }
}

@Suite
struct BundledStdlibWildcardVisibilityTests {
    @Test(arguments: [false, true], ["", "import kotlinx.io.*", "import kotlinx.io"])
    func minOfResolvesToPublicComparisons(
        allowDefaultStdlibLibrary: Bool, importDirective: String
    ) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        \(importDirective)
        val x = minOf(5L, 3L)
        fun probe(): Int = minOf(5, 3)
        """,
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect((ctx.options.stdlibLibraryPath != nil) == allowDefaultStdlibLibrary)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let ast = try #require(ctx.ast)
        let sema = try #require(ctx.sema)
        let hidden = sema.symbols.lookupAll(fqName: ["kotlinx", "io", "minOf"].map(ctx.interner.intern))
        #expect(!hidden.isEmpty)
        #expect(hidden.allSatisfy { sema.symbols.symbol($0)?.visibility == .internal })

        var callTypes: [TypeID] = []
        for (exprID, binding) in sema.bindings.callBindings {
            guard let range = ast.arena.exprRange(exprID),
                  ctx.sourceManager.path(of: range.start.file) == ctx.inputPath(),
                  case let .call(callee, _, _, _) = ast.arena.expr(exprID),
                  case let .nameRef(name, _) = ast.arena.expr(callee),
                  name == KnownCompilerNames(interner: ctx.interner).minOf
            else { continue }
            callTypes.append(try #require(sema.bindings.exprType(for: exprID)))
            let chosen = binding.chosenCallee
            let symbol = try #require(sema.symbols.symbol(chosen))
            #expect(symbol.fqName.map(ctx.interner.resolve) == ["kotlin", "comparisons", "minOf"])
            #expect(symbol.visibility == .public)
            #expect(!hidden.contains(chosen))
        }
        #expect(callTypes.count == 2)
        #expect(callTypes.contains(sema.types.longType))
        #expect(callTypes.contains(sema.types.intType))
    }

    @Test(arguments: [false, true])
    func explicitInternalImportStillReportsInvisibleAccess(allowDefaultStdlibLibrary: Bool) throws {
        if allowDefaultStdlibLibrary { TestStdlibCache.shared.prepare() }
        let ctx = try semaContext(
            from: """
        import kotlinx.io.minOf as internalMin
        fun probe(): Long = internalMin(5L, 3L)
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            includeStdlib: true,
            allowDefaultStdlibLibrary: allowDefaultStdlibLibrary
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }

    @Test
    func sameModuleInternalWildcardImportRemainsAccessible() throws {
        let ctx = try semaContext(
            from: [
            "package helper\ninternal fun minOf(a: Long, b: Long): Long = 42L",
            "import helper.*\nfun probe(): Long = minOf(5L, 3L)",
        ],
            emit: .executable,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let helper = try #require(ctx.symbol("helper.minOf"))
        #expect(sema.bindings.callBindings.values.contains { $0.chosenCallee == helper })
    }

    @Test
    func samePackageInternalStdlibDeclDoesNotShadowWildcardImport() throws {
        let ctx = try semaContext(
            from: [
            """
            package kotlinx.coroutines.flow.internal
            internal open class ChannelFlowImpl<T>
            """,
            """
            package kotlinx.coroutines.flow
            import kotlinx.coroutines.flow.internal.*
            class ChannelAsFlow<T> : ChannelFlowImpl<T>()
            fun take(flow: ChannelFlowImpl<*>): String = "ok"
            """,
        ],
            emit: .executable,
            includeStdlib: true
        )
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics)")
        let sema = try #require(ctx.sema)
        let owner = try #require(ctx.symbol("kotlinx.coroutines.flow.ChannelAsFlow"))
        let supertypes = sema.symbols.directSupertypes(for: owner)
        #expect(supertypes.count == 1)
        let superSymbol = try #require(supertypes.first.flatMap { sema.symbols.symbol($0) })
        #expect(superSymbol.fqName.map(ctx.interner.resolve)
            == ["kotlinx", "coroutines", "flow", "internal", "ChannelFlowImpl"])
    }

    @Test
    func internalStdlibDeclWithoutAlternativeStillReportsInvisibleAccess() throws {
        let ctx = try semaContext(
            from: """
        package kotlinx.coroutines.flow
        class ChannelAsFlow<T> : ChannelFlowImpl<T>()
        """,
            expecting: [.anySeverity("KSWIFTK-SEMA-0044", atLeast: true)],
            emit: .executable,
            includeStdlib: true
        )
        #expect(ctx.diagnostics.diagnostics.contains { $0.code == "KSWIFTK-SEMA-0044" },
                "\(ctx.diagnostics.diagnostics)")
    }
}
