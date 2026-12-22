@file:kotlin.jvm.JvmName("SequencesKt")
package kotlin.sequences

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
