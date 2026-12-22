@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

// JVM compatibility extensions: the standard Kotlin Iterable API has neither member.
fun <T> Iterable<T>.isEmpty(): Boolean {
    if (this is Collection<*>) return (this as Collection<*>).isEmpty()
    return !iterator().hasNext()
}

fun <T> Iterable<T>.isNotEmpty(): Boolean {
    if (this is Collection<*>) return !(this as Collection<*>).isEmpty()
    return iterator().hasNext()
}
