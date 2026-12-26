@file:kotlin.jvm.JvmName("SequencesKt")

package kotlin.sequences

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public fun <T> Sequence<T>.allEqual(): Boolean = asIterable().allEqual()

@SinceKotlin("2.4")
@ExperimentalStdlibApi
public inline fun <T, K> Sequence<T>.allEqualBy(selector: (T) -> K): Boolean =
    asIterable().allEqualBy(selector)
