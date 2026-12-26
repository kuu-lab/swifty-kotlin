package kotlin.coroutines.cancellation

import kotlin.internal.KsSymbolName

// KSwiftK compatibility API for cancelling the current runtime job/scope.
public suspend fun cancel(message: String): Unit = cancelCurrent(message, null)

public suspend fun cancel(message: String, cause: Any?): Unit = cancelCurrent(message, cause)

@KsSymbolName("kk_coroutine_cancel_current")
private external fun cancelCurrent(message: String, cause: Any?): Unit
