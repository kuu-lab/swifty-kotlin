package kotlinx.coroutines

import kotlin.concurrent.atomics.AtomicInt
import kotlin.concurrent.atomics.ExperimentalAtomicApi
import kotlin.coroutines.CoroutineContext
import kotlin.coroutines.EmptyCoroutineContext

import kotlin.internal.KsSymbolName

public interface CoroutineScope {
    public val coroutineContext: CoroutineContext
}

private class ContextScope(
    override val coroutineContext: CoroutineContext,
    val handle: Any
) : CoroutineScope

@KsSymbolName("kk_coroutine_scope_new_with_context")
internal external fun __kkCoroutineScopeNewWithContext(context: CoroutineContext): Any

@KsSymbolName("kk_coroutine_current_context")
internal external fun __kkCurrentCoroutineContext(): CoroutineContext

// Keep the ambient runtime job/scope cancellation check used by the internal
// Flow and Select loops. It is not the public receiver-based ensureActive API.
@KsSymbolName("kk_ensure_active")
internal external fun __kkEnsureActive()

@DelicateCoroutinesApi
public object GlobalScope : CoroutineScope {
    override val coroutineContext: CoroutineContext
        get() = EmptyCoroutineContext
}

public fun CoroutineScope(context: CoroutineContext): CoroutineScope {
    val scopeContext = if (__kkContextGetJob(context) == null) context + Job() else context
    return ContextScope(scopeContext, __kkNewScopeHandle(scopeContext))
}

public fun MainScope(): CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

public val CoroutineScope.isActive: Boolean
    get() = coroutineContext.isActive

public fun CoroutineScope.cancel(cause: CancellationException? = null) {
    val job = __kkContextGetJob(coroutineContext)
        ?: error("Scope cannot be cancelled because it does not have a job")
    __kkJobCancel(job, cause)
}

public fun CoroutineScope.ensureActive() {
    coroutineContext.ensureActive()
}

public suspend fun currentCoroutineContext(): CoroutineContext = __kkCurrentCoroutineContext()

@KsSymbolName("__kk_coroutine_scope_is_runtime")
internal external fun __kkScopeIsRuntime(scope: Any): Boolean

@KsSymbolName("__kk_coroutine_scope_context")
internal external fun __kkRuntimeScopeContext(scope: Any): CoroutineContext

// Runtime builder receivers are opaque handles. Source scope objects retain
// their declared (possibly custom) coroutineContext getter.
internal fun CoroutineScope.__kkScopeContext(): CoroutineContext {
    if (__kkScopeIsRuntime(this)) return __kkRuntimeScopeContext(this)
    return coroutineContext
}

internal fun CoroutineScope.__kkScopeHandle(): Any {
    if (__kkScopeIsRuntime(this)) return this
    if (this is ContextScope) return this.handle
    return __kkNewScopeHandle(coroutineContext)
}

private fun __kkNewScopeHandle(context: CoroutineContext): Any {
    val handle = __kkCoroutineScopeNewWithContext(context)
    __kkContextGetJob(context)?.invokeOnCompletion(onCancelling = true) {
        kkCoroutineScopeCancel(handle)
    }
    return handle
}

@KsSymbolName("kk_coroutine_scope_new")
internal external fun kkCoroutineScopeNew(): CoroutineScope

@KsSymbolName("kk_supervisor_scope_new")
internal external fun kkSupervisorScopeNew(): CoroutineScope

@KsSymbolName("kk_coroutine_scope_cancel")
internal external fun kkCoroutineScopeCancel(scope: Any)

@KsSymbolName("kk_coroutine_scope_fail")
internal external fun kkCoroutineScopeFail(scope: Any, exception: Throwable)

@KsSymbolName("kk_coroutine_scope_wait")
internal external fun kkCoroutineScopeWait(scope: Any): Throwable?

// Upstream kotlinx.coroutines declares these builders `<R>`-generic so
// explicit type arguments and the block's result type flow through the
// signature. Sema additionally narrows each call's bound type from its
// block body (coroutineBuilderNarrowedReturnType) for erased paths.
public suspend fun <R> coroutineScope(block: suspend CoroutineScope.() -> R): R {
    val scope = kkCoroutineScopeNew()
    val result: R
    try {
        result = block(scope)
    } catch (e: Throwable) {
        kkCoroutineScopeFail(scope, e)
        val failure = kkCoroutineScopeWait(scope)
        if (failure != null && failure !is CancellationException) {
            throw failure
        }
        throw e
    }
    val failure = kkCoroutineScopeWait(scope)
    if (failure != null) {
        throw failure
    }
    return result
}

public suspend fun <R> supervisorScope(block: suspend CoroutineScope.() -> R): R {
    val scope = kkSupervisorScopeNew()
    val result: R
    try {
        result = block(scope)
    } catch (e: Throwable) {
        kkCoroutineScopeFail(scope, e)
        val failure = kkCoroutineScopeWait(scope)
        if (failure != null && failure !is CancellationException) throw failure
        throw e
    }
    // Supervisor semantics: wait for children but do not propagate their
    // failures; only an exception thrown by the body itself escapes — plus the
    // scope's own cancellation, which kotlinx delivers as a
    // JobCancellationException ("SupervisorCoroutine was cancelled"). Childrens'
    // cancellation results never reach `failure` (filtered inside
    // kk_coroutine_scope_wait), so a CancellationException here can only be the
    // scope's own.
    val failure = kkCoroutineScopeWait(scope)
    if (failure is CancellationException) {
        throw failure
    }
    return result
}

public suspend fun <T> awaitAll(vararg deferreds: Deferred<T>): List<T> =
    deferreds.asList().awaitAll()

@OptIn(InternalCoroutinesApi::class, ExperimentalCoroutinesApi::class, ExperimentalAtomicApi::class)
public suspend fun <T> Collection<Deferred<T>>.awaitAll(): List<T> {
    val items = toList()
    if (items.isEmpty()) return emptyList()
    val remaining = AtomicInt(items.size)
    val observers = mutableListOf<DisposableHandle>()
    try {
        // Only the registering coroutine owns this list. Callbacks can run immediately
        // or concurrently, and race only to resume the same cancellable continuation.
        suspendCancellableCoroutine<Unit> { completion ->
            for (item in items) {
                item.start()
                val handle = item.invokeOnCompletion { cause ->
                    if (cause != null) {
                        val token = completion.tryResumeWithException(cause)
                        if (token != null) completion.completeResume(token)
                    } else if (remaining.fetchAndAdd(-1) == 1) {
                        val token = completion.tryResume(Unit)
                        if (token != null) completion.completeResume(token)
                    }
                }
                observers.add(handle)
            }
        }
    } finally {
        // Stop observing independent siblings on failure or cancellation.
        for (observer in observers) observer.dispose()
    }
    val result = mutableListOf<T>()
    for (item in items) result.add(item.getCompleted())
    return result
}

public suspend fun Collection<Job>.joinAll() {
    val jobs = this
    for (job in jobs) {
        job.join()
    }
}
