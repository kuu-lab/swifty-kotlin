@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

import kotlin.contracts.InvocationKind
import kotlin.contracts.contract

public fun <T> Sequence<T>.elementAt(index: Int): T {
    if (index < 0) throw IndexOutOfBoundsException("Sequence doesn't contain element at index $index.")
    var position = 0
    for (element in this) {
        if (position == index) return element
        position++
    }
    throw IndexOutOfBoundsException("Sequence doesn't contain element at index $index.")
}

public fun <T> Sequence<T>.elementAtOrNull(index: Int): T? {
    if (index < 0) return null
    var position = 0
    for (element in this) { if (position == index) return element; position++ }
    return null
}

public fun <T> Sequence<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    contract { callsInPlace(defaultValue, InvocationKind.AT_MOST_ONCE) }
    if (index < 0) return defaultValue(index)
    val iterator = iterator()
    var count = 0
    while (iterator.hasNext()) {
        val element = iterator.next()
        if (index == count++) return element
    }
    return defaultValue(index)
}
