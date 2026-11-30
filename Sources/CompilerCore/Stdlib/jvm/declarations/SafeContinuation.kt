package kotlin.coroutines

internal class SafeContinuation<in T> internal constructor(
    private val delegate: Continuation<T>,
    initialResult: Any?,
) : Continuation<T> {
    internal constructor(delegate: Continuation<T>) : this(delegate, null)

    override val context: CoroutineContext
        get() = delegate.context

    override fun resumeWith(result: Result<T>) {}

    internal fun getOrThrow(): Any? = null
}
