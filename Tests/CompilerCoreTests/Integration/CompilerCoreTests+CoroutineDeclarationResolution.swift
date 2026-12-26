#if canImport(Testing)
@testable import CompilerCore
import Foundation
import TestStdlibCache
import Testing
@testable import CompilerTestSupport

extension CompilerCoreTests {
    /// KUU-4274: sources vendored into `kotlinx.coroutines` redeclare
    /// classifiers the bundled-stdlib artifact also exports (`CoroutineScope`,
    /// `CoroutineStart`, `Job`, `launch`, ...). The imported twin must not win
    /// qualifier or classifier-scope member resolution: enum entries and the
    /// `launch(start:)` argument have to bind the source-side `CoroutineStart`,
    /// otherwise initializer checks report KSWIFTK-SEMA-0468 and overload
    /// resolution reports KSWIFTK-SEMA-0002 (KUU-4275 is the same shape at
    /// `UnbiasedSelectBuilderImpl.initSelectResult`).
    @Test func testCoroutinesSourceDeclsShadowImportedStdlibArtifact() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kotlinx.coroutines

        import kotlin.coroutines.*

        interface CoroutineScope {
            val coroutineContext: CoroutineContext
        }

        fun CoroutineScope(context: CoroutineContext): CoroutineScope =
            object : CoroutineScope {
                override val coroutineContext: CoroutineContext get() = context
            }

        enum class CoroutineStart {
            DEFAULT, LAZY, ATOMIC, UNDISPATCHED;
            val isLazy: Boolean get() = this == LAZY
        }

        interface Job : CoroutineContext.Element {
            companion object Key : CoroutineContext.Key<Job>
            override val key: CoroutineContext.Key<*> get() = Key
        }

        object NonCancellable : Job {
            override val key: CoroutineContext.Key<*> get() = Job.Key
        }

        fun localNonCancellable(): Job = NonCancellable

        fun CoroutineScope.launch(
            context: CoroutineContext = EmptyCoroutineContext,
            start: CoroutineStart = CoroutineStart.DEFAULT,
            block: suspend CoroutineScope.() -> Unit
        ): Job = TODO()

        class Probe(val context: CoroutineContext) {
            fun getResult(): Any? {
                CoroutineScope(context).launch(start = CoroutineStart.UNDISPATCHED) {
                    println("x")
                }
                return null
            }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        assertNoDiagnostic("KSWIFTK-SEMA-0468", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
        let sema = try #require(ctx.sema)
        let pkg = ["kotlinx", "coroutines"].map(ctx.interner.intern)
        let sourceSingleton = try #require(sema.symbols.lookupAll(fqName: pkg + [ctx.interner.intern("NonCancellable")]).first {
            let file = sema.symbols.sourceFileID(for: $0)
            return file.map { ctx.sourceManager.origin(of: $0) == .user } == true
        })
        #expect(sema.symbols.symbol(sourceSingleton)?.kind == .object)
        #expect(sema.symbols.externalLinkName(for: sourceSingleton) == nil)
    }

    /// KUU-4249: the same vendored-source scenario leaves an imported
    /// `kotlinx.coroutines` extension twin next to the source declaration.
    /// `EmptyCoroutineContext.ensureActive()` collects both through raw
    /// scope lookup, which bypasses the shadowing filter applied by
    /// `cachedScopeLookup`, so overload resolution reports
    /// KSWIFTK-SEMA-0003. A source extension whose erased signature differs
    /// must keep coexisting with the imported twin as a normal overload.
    @Test func testCoroutinesSourceExtensionShadowsImportedStdlibTwin() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kotlinx.coroutines

        import kotlin.coroutines.CoroutineContext
        import kotlin.coroutines.EmptyCoroutineContext

        fun CoroutineContext.ensureActive() {
        }

        fun CoroutineContext.ensureActive(reason: String) {
        }

        class Probe {
            fun run() {
                EmptyCoroutineContext.ensureActive()
                EmptyCoroutineContext.ensureActive("cancelled")
            }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }

    /// KUU-4185: vendored `kotlinx.coroutines` sources declare
    /// `expect class CancellationException` while the bundled artifact
    /// exports a typealias at the same FQName. A source extension whose
    /// parameter names the expect decl must still shadow the imported twin
    /// whose serialized signature went through the alias target, otherwise
    /// `cancel(null)` inside `CoroutineContext.cancel()` reports
    /// KSWIFTK-SEMA-0003 (Job.kt:570).
    @Test func testCoroutinesExpectClassShadowsAliasedStdlibTwin() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kotlinx.coroutines

        import kotlin.coroutines.CoroutineContext

        expect class CancellationException(message: String?) : IllegalStateException {
            constructor(message: String?, cause: Throwable?) : this(message)
        }

        actual typealias CancellationException = kotlin.coroutines.cancellation.CancellationException

        fun CoroutineContext.cancel(cause: CancellationException? = null) {
        }

        fun CoroutineContext.cancel(): Unit = cancel(null)
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
    }

    /// KUU-4240: the synthetic coroutine launcher stubs register
    /// `kotlinx.coroutines.yield()` alongside vendored-source declarations of
    /// the same FQName and erased signature, so `yield()` inside
    /// `flowScope`/`launch`/`collect` nesting reports KSWIFTK-SEMA-0003
    /// (Combine.kt:30). The source declaration must shadow the synthetic
    /// stand-in while a differently-shaped source overload keeps coexisting.
    @Test func testCoroutinesSourceYieldShadowsSyntheticStub() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kotlinx.coroutines

        suspend fun yield(): Unit {
        }

        suspend fun yield(unused: Int): Unit {
        }

        suspend fun probe() {
            yield()
            yield(1)
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0003", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }
}

extension CompilerCoreTests {
    /// Upstream kotlinx.coroutines declares `invokeOnCompletion` on the `Job`
    /// interface, so callers use it after importing only `kotlinx.coroutines.Job`.
    /// The bundled stdlib used to expose it as a top-level extension instead,
    /// which left Ktor's `ByteChannelUtils.attachJob` unresolved
    /// (KSWIFTK-SEMA-0024). It must resolve as a member.
    @Test func testJobInvokeOnCompletionResolvesAsMemberWithoutImport() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        import kotlinx.coroutines.Job

        fun attach(job: Job) {
            job.invokeOnCompletion { }
            job.invokeOnCompletion(onCancelling = true) { }
        }
        """, includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0024", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }
}

extension CompilerCoreTests {
    /// KUU-4252: vendored Flow declarations shadow their imported stdlib twins
    /// while the trailing lambda selects the suspend-function collect overload.
    @Test func testVendoredFlowCollectTrailingLambdaResolves() throws {
        TestStdlibCache.shared.prepare()
        let ctx = try semaContext(from: """
        package kotlinx.coroutines.flow

        public interface Flow<out T>

        public fun interface FlowCollector<in T> {
            public suspend fun emit(value: T)
        }

        public suspend fun <T> Flow<T>.collect(collector: suspend (T) -> Unit) {}

        public suspend fun <T> Flow<T>.collect(collector: FlowCollector<T>) {}

        private class Kuu4252Collector<T> : FlowCollector<T> {
            override suspend fun emit(value: T) {}
        }

        private class Kuu4252Abort(val owner: Any) : Throwable()

        fun <T, R> Flow<T>.kuu4252TransformWhile(
            action: suspend FlowCollector<R>.(T) -> Boolean
        ): Flow<R> {
            val source = this
            return flow {
                val collector = Kuu4252Collector<R>()
                try {
                    source.collect { value ->
                        if (!action(collector, value)) throw Kuu4252Abort(collector)
                    }
                } catch (e: Kuu4252Abort) {
                    if (e.owner !== collector) throw e
                }
            }
        }
        """, moduleName: "kotlinx-coroutines-core", includeStdlib: true, allowDefaultStdlibLibrary: true)

        assertNoDiagnostic("KSWIFTK-SEMA-0002", in: ctx)
        #expect(!ctx.diagnostics.hasError, "\(ctx.diagnostics.diagnostics.map(\.message))")
    }
}
#endif
