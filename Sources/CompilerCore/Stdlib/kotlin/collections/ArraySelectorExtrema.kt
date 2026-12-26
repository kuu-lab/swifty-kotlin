package kotlin.collections

public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Array<out T>.minByOrNull(selector: (T) -> R): T? {
    if (size == 0) return null
    if (size == 1) return this[0]
    var bestElement = this[0]
    var bestKey = selector(bestElement)
    var index = 1
    while (index < size) {
        val element = this[index]
        val key = selector(element)
        if (bestKey > key) {
            bestElement = element
            bestKey = key
        }
        index++
    }
    return bestElement
}

public inline fun <T, R : Comparable<@kotlin.jvm.JvmWildcard R>> Array<out T>.maxByOrNull(selector: (T) -> R): T? {
    if (size == 0) return null
    if (size == 1) return this[0]
    var bestElement = this[0]
    var bestKey = selector(bestElement)
    var index = 1
    while (index < size) {
        val element = this[index]
        val key = selector(element)
        if (bestKey < key) {
            bestElement = element
            bestKey = key
        }
        index++
    }
    return bestElement
}
