@file:kotlin.jvm.JvmName("ArraysKt")

package kotlin.collections

public inline fun <T> Array<out T>.takeWhile(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    for (element in this) {
        if (!predicate(element)) break
        result.add(element)
    }
    return result
}

public inline fun <T> Array<out T>.dropWhile(predicate: (T) -> Boolean): List<T> {
    val result = mutableListOf<T>()
    var dropping = true
    for (element in this) {
        if (dropping && predicate(element)) continue
        dropping = false
        result.add(element)
    }
    return result
}
