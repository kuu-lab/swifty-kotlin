package kotlin.coroutines

import kotlin.internal.KsSymbolName

// Construct the existing runtime continuation without changing the callback
// representation or the throw channel used by Continuation.resumeWith.
@KsSymbolName("kk_coroutine_continuation_factory")
public external fun <T> Continuation(
    context: CoroutineContext,
    resumeWith: (Result<T>) -> Unit
): Continuation<T>
