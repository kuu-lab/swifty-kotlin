@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public operator fun <T> Sequence<T>.contains(element: T): Boolean {
    for (candidate in this) if (candidate == element) return true
    return false
}
