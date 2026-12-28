package kotlin.collections

public inline fun <T, R : Comparable<R>> List<T>.maxBy(selector: (T) -> R): T {
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var bestElem = elements.next()
    if (!elements.hasNext()) return bestElem
    var bestKey = selector(bestElem)
    do {
        val elem = elements.next()
        val key = selector(elem)
        if (bestKey < key) { bestElem = elem; bestKey = key }
    } while (elements.hasNext())
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.maxByOrNull(selector: (T) -> R): T? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var bestElem = elements.next()
    if (!elements.hasNext()) return bestElem
    var bestKey = selector(bestElem)
    do {
        val elem = elements.next()
        val key = selector(elem)
        if (bestKey < key) { bestElem = elem; bestKey = key }
    } while (elements.hasNext())
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.minBy(selector: (T) -> R): T {
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var bestElem = elements.next()
    if (!elements.hasNext()) return bestElem
    var bestKey = selector(bestElem)
    do {
        val elem = elements.next()
        val key = selector(elem)
        if (bestKey > key) { bestElem = elem; bestKey = key }
    } while (elements.hasNext())
    return bestElem
}

public inline fun <T, R : Comparable<R>> List<T>.minByOrNull(selector: (T) -> R): T? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var bestElem = elements.next()
    if (!elements.hasNext()) return bestElem
    var bestKey = selector(bestElem)
    do {
        val elem = elements.next()
        val key = selector(elem)
        if (bestKey > key) { bestElem = elem; bestKey = key }
    } while (elements.hasNext())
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
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var bestValue = selector(elements.next())
    while (elements.hasNext()) {
        val value = selector(elements.next())
        if (comparator.compare(bestValue, value) < 0) bestValue = value
    }
    return bestValue
}

public inline fun <T, R> List<T>.maxOfWithOrNull(comparator: Comparator<R>, selector: (T) -> R): R? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var bestValue = selector(elements.next())
    while (elements.hasNext()) {
        val value = selector(elements.next())
        if (comparator.compare(bestValue, value) < 0) bestValue = value
    }
    return bestValue
}

public inline fun <T, R> List<T>.minOfWith(comparator: Comparator<R>, selector: (T) -> R): R {
    val elements = iterator()
    if (!elements.hasNext()) throw NoSuchElementException()
    var bestValue = selector(elements.next())
    while (elements.hasNext()) {
        val value = selector(elements.next())
        if (comparator.compare(bestValue, value) > 0) bestValue = value
    }
    return bestValue
}

public inline fun <T, R> List<T>.minOfWithOrNull(comparator: Comparator<R>, selector: (T) -> R): R? {
    val elements = iterator()
    if (!elements.hasNext()) return null
    var bestValue = selector(elements.next())
    while (elements.hasNext()) {
        val value = selector(elements.next())
        if (comparator.compare(bestValue, value) > 0) bestValue = value
    }
    return bestValue
}
