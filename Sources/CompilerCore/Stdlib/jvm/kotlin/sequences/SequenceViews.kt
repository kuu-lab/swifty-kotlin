@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

import kotlin.jvm.internal.__jvmAtomicFlag
import kotlin.jvm.internal.__jvmCompareFlag

public fun <T> Iterator<T>.asSequence(): Sequence<T> {
    val source = this
    return object: Sequence<T> {
        override fun iterator(): Iterator<T> = source
    }.constrainOnce()
}
private fun newUsedFlag(): Any = __jvmAtomicFlag()

private fun claimUsedFlag(flag: Any): Boolean = __jvmCompareFlag(flag, false, true)

private class ConstrainedOnceSequence<T>(private val source: Sequence<T>) : Sequence<T> {
    private val used = newUsedFlag()

    override fun iterator(): Iterator<T> {
        if (!claimUsedFlag(used)) throw IllegalStateException("This sequence can be consumed only once.")
        return source.iterator()
    }
}

public fun <T> Sequence<T>.constrainOnce(): Sequence<T> =
    if (this is ConstrainedOnceSequence<T>) this else ConstrainedOnceSequence(this)
