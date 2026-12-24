package kotlin.jdk7

import kotlin.jvm.internal.__jvmCloseAutoCloseable

@PublishedApi
internal fun AutoCloseable?.closeFinally(cause: Throwable?) {
    if (this == null) return
    if (cause == null) {
        __jvmCloseAutoCloseable(this)
    } else {
        try {
            __jvmCloseAutoCloseable(this)
        } catch (closeFailure: Throwable) {
            if (cause !== closeFailure) cause.addSuppressed(closeFailure)
        }
    }
}
