package kotlinx.coroutines

import kotlin.coroutines.CoroutineContext
import kotlin.internal.KsSymbolName

// Keep the runtime's combined function-value argument, including its captures.
@KsSymbolName("kk_exception_handler_create")
public external fun CoroutineExceptionHandler(
    handler: (CoroutineContext, Throwable) -> Unit
): CoroutineExceptionHandler
