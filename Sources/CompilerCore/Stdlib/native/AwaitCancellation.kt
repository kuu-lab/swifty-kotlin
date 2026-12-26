package kotlinx.coroutines

import kotlin.internal.KsSymbolName

// Park the caller's continuation on its Job. The runtime resumes it with
// cancellation even when the caller is not the Job's launcher continuation.
@KsSymbolName("kk_await_cancellation")
public external suspend fun awaitCancellation(): Nothing
