@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

public operator fun <T> Sequence<T>.plus(element: T): Sequence<T> = this.plus(sequenceOf(element))
public operator fun <T> Sequence<T>.plus(elements: Array<out T>): Sequence<T> = this.plus(elements.asSequence())
public operator fun <T> Sequence<T>.plus(elements: Iterable<T>): Sequence<T> = this.plus(elements.asSequence())
public operator fun <T> Sequence<T>.plus(elements: Sequence<T>): Sequence<T> = sequenceOf(this, elements).flatten()

public fun <T> Sequence<T>.joinToString(separator: CharSequence = ", ", prefix: CharSequence = "", postfix: CharSequence = "", limit: Int = -1, truncated: CharSequence = "...", transform: ((T) -> CharSequence)? = null): String = this.asIterable().joinToString(separator, prefix, postfix, limit, truncated, transform)
