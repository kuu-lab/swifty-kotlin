package kotlinx.coroutines

import kotlin.coroutines.CoroutineContext
import kotlin.internal.KsSymbolName

// Bind this source object to the existing raw runtime Job singleton.
// Custom getters avoid stored fields on that handle; initialization registers
// interface dispatch without allocating another object or running the base ctor.
@KsSymbolName("kk_non_cancellable_instance")
public object NonCancellable : AbstractCoroutineContextElement(Job), Job {
    override val key: CoroutineContext.Key<*> get() = Job
    override val isActive: Boolean get() = true
    override val isCompleted: Boolean get() = false
    override val isCancelled: Boolean get() = false
    override fun toString(): String = "NonCancellable"
}

public val NonCancellable.Key: CoroutineContext.Key<Job>
    get() = Job

/** Upstream `NonCancellable.parent` is always `null`. */
public val NonCancellable.parent: Job?
    get() = null

/** Upstream `NonCancellable.children` is always empty. */
public val NonCancellable.children: Sequence<Job>
    get() = emptySequence()
