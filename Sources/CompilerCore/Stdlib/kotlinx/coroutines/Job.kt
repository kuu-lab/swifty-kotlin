package kotlinx.coroutines

import kotlin.coroutines.CoroutineContext
import kotlin.internal.KsSymbolName

public interface Job : CoroutineContext.Element {
    // KUU-1386: `Job`/`Job.Key` evaluates to a runtime key singleton (same
    // pattern as CoroutineName.Key), so `job.key == Job` is true and
    // `ctx[Job]`/`ctx.minusKey(Job)` resolve the context's stored job handle.
    @KsSymbolName("kk_job_key")
    public companion object Key : CoroutineContext.Key<Job>

    // KUU-1386: raw coroutine handles (launch/async results) have no vtable for
    // the Kotlin `key`/Element defaults — bridge them like CoroutineName does.
    @KsSymbolName("kk_job_key_get")
    public override val key: CoroutineContext.Key<*>

    @KsSymbolName("kk_context_get")
    public override operator fun <E : CoroutineContext.Element> get(key: CoroutineContext.Key<E>): E?

    @KsSymbolName("kk_context_fold")
    public override fun <R> fold(initial: R, operation: (R, CoroutineContext.Element) -> R): R

    @KsSymbolName("kk_context_minusKey")
    public override fun minusKey(key: CoroutineContext.Key<*>): CoroutineContext

    @KsSymbolName("kk_job_is_active")
    public val isActive: Boolean

    @KsSymbolName("kk_job_is_completed")
    public val isCompleted: Boolean

    @KsSymbolName("kk_job_is_cancelled")
    public val isCancelled: Boolean

    @KsSymbolName("__kk_job_parent")
    public val parent: Job?

    @KsSymbolName("kk_job_start")
    public fun start(): Boolean

    @Deprecated("Binary compatibility bridge", level = DeprecationLevel.HIDDEN)
    @KsSymbolName("__kk_job_cancel_checked")
    public fun cancel()

    public fun cancel(cause: CancellationException? = null) {
        __kkJobCancel(this, cause)
    }

    @KsSymbolName("kk_job_join")
    public suspend fun join()

    // Preserve the historical binary slot. Kotlin source uses join().
    @Deprecated("Binary compatibility bridge; use join()", level = DeprecationLevel.HIDDEN)
    @KsSymbolName("kk_job_await_completion")
    public suspend fun awaitCompletion()

    // Keep the historical binary interface slot, not a source-callable member.
    @Deprecated("Binary compatibility bridge; use CompletableJob or CompletableDeferred", level = DeprecationLevel.HIDDEN)
    @KsSymbolName("__kk_job_complete_exceptionally_checked")
    public fun completeExceptionally(exception: Any?): Boolean

    // KUU-1386: kotlinx Job declares this @InternalCoroutinesApi member and
    // JobSupport inherits it; raw coroutine handles resolve it through the
    // same kk_* bridges as the other members so `j as JobSupport` receivers
    // keep working end to end.
    @KsSymbolName("kk_job_attach_child")
    public fun attachChild(child: ChildJob): ChildHandle

    // kotlinx declares these as Job members, so callers use them without an
    // import; the default bodies dispatch through the same runtime bridge the
    // former top-level extensions used.
    public fun invokeOnCompletion(handler: CompletionHandler): DisposableHandle =
        invokeOnCompletion(false, true, handler)

    public fun invokeOnCompletion(
        onCancelling: Boolean,
        invokeImmediately: Boolean = true,
        handler: CompletionHandler
    ): DisposableHandle {
        val id = __kkJobInvokeOnCompletion(this, onCancelling, invokeImmediately, handler)
        if (id == 0) return NonDisposableHandle
        return DisposableHandle { __kkJobDisposeCompletionHandler(this, id) }
    }

    // Raw job handles provide this getter at the same final interface slot.
    public val children: Sequence<Job>
        get() = __kkJobChildren(this).asSequence()
}

public interface ChildJob : Job {
    // KUU-1386: kotlinx's JobSupport.parentCancelled is `cancelImpl(parentJob)`
    // — the cause resolves lazily through ParentJob.getChildJobCancellationCause
    // inside the runtime, so an active parent throws IllegalStateException
    // before the child is cancelled.
    @KsSymbolName("kk_job_parent_cancelled")
    public fun parentCancelled(parentJob: ParentJob)
}

public interface ParentJob : Job {
    // KUU-1386: kotlinx's JobSupport.getChildJobCancellationCause throws
    // IllegalStateException while the job is still active (Incomplete); only a
    // finishing or completed job has a child-cancellation cause. The throwing
    // bridge reports that through the outThrown channel.
    @KsSymbolName("kk_job_get_child_cancellation_cause")
    public fun getChildJobCancellationCause(): CancellationException
}

public interface ChildHandle : DisposableHandle {
    @KsSymbolName("kk_child_handle_parent")
    public val parent: Job?

    @KsSymbolName("kk_child_handle_dispose")
    public override fun dispose()

    @KsSymbolName("kk_child_handle_child_cancelled")
    public fun childCancelled(cause: Throwable): Boolean
}

@KsSymbolName("kk_job_new")
internal external fun __kkJobNew(): Job

@KsSymbolName("kk_supervisor_job_new")
internal external fun __kkSupervisorJobNew(): Job

@KsSymbolName("__kk_job_attach_to_parent")
internal external fun __kkJobAttachToParent(job: Job, parent: Job?)

@KsSymbolName("__kk_job_cancel_with_cause_checked")
internal external fun __kkJobCancel(job: Job, cause: CancellationException?)

public fun Job(parent: Job? = null): CompletableJob = CompletableJobImpl(__kkJobNew(), parent)

public fun SupervisorJob(parent: Job? = null): CompletableJob = CompletableJobImpl(__kkSupervisorJobNew(), parent)

public fun Job.complete(): Boolean = __kkJobComplete(this, Unit)

public fun Job.ensureActive() {
    if (!isActive) throw getCancellationException()
}

public val CoroutineContext.isActive: Boolean
    get() = __kkContextIsActive(this)

@KsSymbolName("kk_context_is_active")
internal external fun __kkContextIsActive(context: CoroutineContext): Boolean

public fun CoroutineContext.ensureActive() {
    __kkContextGetJob(this)?.ensureActive()
}

public fun CoroutineContext.cancel(cause: CancellationException? = null) {
    val job = __kkContextGetJob(this)
    if (job != null) __kkJobCancel(job, cause)
}

public fun Job.cancel(message: String, cause: Throwable? = null): Unit =
    cancel(CancellationException(message, cause))

@KsSymbolName("kk_job_get_cancellation_exception")
internal external fun __kkJobGetCancellationException(job: Job): CancellationException

@KsSymbolName("__kk_job_invoke_on_completion_checked")
internal external fun __kkJobInvokeOnCompletion(
    job: Job,
    onCancelling: Boolean,
    invokeImmediately: Boolean,
    handler: (Throwable?) -> Unit
): Int

@KsSymbolName("__kk_job_dispose_handle")
internal external fun __kkJobDisposeCompletionHandler(job: Job, handlerID: Int)

@KsSymbolName("__kk_job_children")
internal external fun __kkJobChildren(job: Job): List<Job>

@KsSymbolName("kk_context_get_job")
internal external fun __kkContextJobHandle(context: CoroutineContext): Long

@KsSymbolName("kk_context_get_job")
internal external fun __kkContextJob(context: CoroutineContext): Job

internal fun __kkContextGetJob(context: CoroutineContext): Job? =
    if (__kkContextJobHandle(context) == 0L) null else __kkContextJob(context)

public val CoroutineContext.job: Job
    get() = __kkContextGetJob(this) ?: error("Current context doesn't contain Job in it: $this")

public fun Job.getCancellationException(): CancellationException = __kkJobGetCancellationException(this)

public fun Job.cancelChildren(cause: CancellationException? = null) {
    for (child in children) {
        child.cancel(cause)
    }
}

// `invokeOnCompletion` lives on the Job interface (see above) to match the
// upstream kotlinx.coroutines API shape — callers use it without an import.

// Cancel first so `join()` waits for the job to actually finish winding down
// instead of suspending on a still-running job.
public suspend fun Job.cancelAndJoin() {
    cancel()
    join()
}

public suspend fun Job.cancelAndJoin(cause: CancellationException?) {
    cancel(cause)
    join()
}
