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
public fun <T> Sequence<T>.asIterable(): Iterable<T> {
    val source = this
    return object: Iterable<T> {
        override fun iterator(): Iterator<T> = source.iterator()
    }
}
private class ConstrainedOnceSequence<T>(private val source: Sequence<T>) : Sequence<T> {
    private val used = __jvmAtomicFlag()

    override fun iterator(): Iterator<T> {
        if (!__jvmCompareFlag(used, false, true)) throw IllegalStateException("This sequence can be consumed only once.")
        return source.iterator()
    }
}

public fun <T> Sequence<T>.constrainOnce(): Sequence<T> =
    if (this is ConstrainedOnceSequence<T>) this else ConstrainedOnceSequence(this)
