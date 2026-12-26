@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public fun <T, R> Sequence<Pair<T, R>>.unzip(): Pair<List<T>, List<R>> = asIterable().unzip()
