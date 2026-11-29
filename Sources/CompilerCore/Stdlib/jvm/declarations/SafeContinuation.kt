package kotlin.coroutines

class SafeContinuation<in T>(
    private val delegate: Continuation<T>,
    initialResult: Any?,
) : Continuation<T> {
    constructor(delegate: Continuation<T>) : this(delegate, null)

    override val context: CoroutineContext
        get() = delegate.context

    override fun resumeWith(result: Result<T>) {}

    fun getOrThrow(): Any? = null
}
