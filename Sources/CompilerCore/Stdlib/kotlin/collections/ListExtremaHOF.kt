package kotlin.collections

public inline fun <T, R : Comparable<R>> List<T>.maxBy(selector: (T) -> R): T {
    if (size == 0) throw NoSuchElementException()
    if (size == 1) return this[0]
    var bestElem = this[0]
    var bestKey = selector(bestElem)
    var i = 1
    while (i < size) {
        val elem = this[i]
        val key = selector(elem)
        if (bestKey < key) { bestElem = elem; bestKey = key }
        i++
    }
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.maxByOrNull(selector: (T) -> R): T? {
    if (size == 0) return null
    if (size == 1) return this[0]
    var bestElem = this[0]
    var bestKey = selector(bestElem)
    var i = 1
    while (i < size) {
        val elem = this[i]
        val key = selector(elem)
        if (bestKey < key) { bestElem = elem; bestKey = key }
        i++
    }
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.minBy(selector: (T) -> R): T {
    if (size == 0) throw NoSuchElementException()
    if (size == 1) return this[0]
    var bestElem = this[0]
    var bestKey = selector(bestElem)
    var i = 1
    while (i < size) {
        val elem = this[i]
        val key = selector(elem)
        if (bestKey > key) { bestElem = elem; bestKey = key }
        i++
    }
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.minByOrNull(selector: (T) -> R): T? {
    if (size == 0) return null
    if (size == 1) return this[0]
    var bestElem = this[0]
    var bestKey = selector(bestElem)
    var i = 1
    while (i < size) {
        val elem = this[i]
        val key = selector(elem)
        if (bestKey > key) { bestElem = elem; bestKey = key }
        i++
    }
    return bestElem
}

public inline fun <T> List<T>.maxWith(comparator: Comparator<in T>): T {
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var best = elements.next()
    while (elements.hasNext()) {
        val element = elements.next()
        if (comparator.compare(best, element) < 0) best = element
    }
    return best
}

public inline fun <T> List<T>.maxWithOrNull(comparator: Comparator<in T>): T? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var best = elements.next()
    while (elements.hasNext()) {
        val element = elements.next()
        if (comparator.compare(best, element) < 0) best = element
    }
    return best
}

public inline fun <T> List<T>.minWith(comparator: Comparator<in T>): T {
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var best = elements.next()
    while (elements.hasNext()) {
        val element = elements.next()
        if (comparator.compare(best, element) > 0) best = element
    }
    return best
}

public inline fun <T> List<T>.minWithOrNull(comparator: Comparator<in T>): T? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var best = elements.next()
    while (elements.hasNext()) {
        val element = elements.next()
        if (comparator.compare(best, element) > 0) best = element
    }
    return best
}

public inline fun <T, R> List<T>.maxOfWith(comparator: Comparator<R>, selector: (T) -> R): R {
    if (size == 0) throw NoSuchElementException()
    var bestValue = selector(this[0])
    var i = 1
    while (i < size) {
        val value = selector(this[i])
        if (comparator.compare(bestValue, value) < 0) bestValue = value
        i++
    }
    return bestValue
}

public inline fun <T, R> List<T>.maxOfWithOrNull(comparator: Comparator<R>, selector: (T) -> R): R? {
    if (size == 0) return null
    var bestValue = selector(this[0])
    var i = 1
    while (i < size) {
        val value = selector(this[i])
        if (comparator.compare(bestValue, value) < 0) bestValue = value
        i++
    }
    return bestValue
}

public inline fun <T, R> List<T>.minOfWith(comparator: Comparator<R>, selector: (T) -> R): R {
    if (size == 0) throw NoSuchElementException()
    var bestValue = selector(this[0])
    var i = 1
    while (i < size) {
        val value = selector(this[i])
        if (comparator.compare(bestValue, value) > 0) bestValue = value
        i++
    }
    return bestValue
}

public inline fun <T, R> List<T>.minOfWithOrNull(comparator: Comparator<R>, selector: (T) -> R): R? {
    if (size == 0) return null
    var bestValue = selector(this[0])
    var i = 1
    while (i < size) {
        val value = selector(this[i])
        if (comparator.compare(bestValue, value) > 0) bestValue = value
        i++
    }
    return bestValue
}
