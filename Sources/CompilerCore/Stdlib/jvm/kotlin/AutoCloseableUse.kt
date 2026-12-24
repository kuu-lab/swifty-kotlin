package kotlin

import kotlin.contracts.InvocationKind
import kotlin.contracts.contract
import kotlin.jdk7.closeFinally

public inline fun <T : AutoCloseable?, R> T.use(block: (T) -> R): R {
    contract { callsInPlace(block, InvocationKind.EXACTLY_ONCE) }
    var primary: Throwable? = null
    try {
        return block(this)
    } catch (failure: Throwable) {
        primary = failure
        throw failure
    } finally {
        this.closeFinally(primary)
    }
}
