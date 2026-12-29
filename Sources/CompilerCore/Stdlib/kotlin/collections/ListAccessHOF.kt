package kotlin.collections

import kotlin.random.Random

@SinceKotlin("1.1")
@kotlin.internal.InlineOnly
public inline fun <T> List(size: Int, init: (index: Int) -> T): List<T> =
    MutableList(size, init)

public fun <T> List<T>.getOrNull(index: Int): T? {
    if (index >= 0 && index < size) {
        return this[index]
    }
    return null
}

public inline fun <T> List<T>.getOrElse(index: Int, defaultValue: (Int) -> T): T {
    if (index >= 0 && index < size) {
        return this[index]
    }
    return defaultValue(index)
}

// JVM resolves `elementAt` through `Iterable.elementAt`, whose List branch
// delegates to `get` so bounds errors keep the implementation's own exception
// type and message.
public fun <T> List<T>.elementAt(index: Int): T = this[index]

public fun <T> List<T>.elementAtOrNull(index: Int): T? = getOrNull(index)

public inline fun <T> List<T>.elementAtOrElse(index: Int, defaultValue: (Int) -> T): T {
    if (index >= 0 && index < size) {
        return this[index]
    }
    return defaultValue(index)
}

// List-specific overloads use direct indexed access instead of the linear scan
// needed by Collection<T>. Both are ordinary source-owned extensions.

@SinceKotlin("1.3")
@kotlin.internal.InlineOnly
public inline fun <T> List<T>.random(): T {
    if (isEmpty()) throw NoSuchElementException("Collection is empty.")
    return this[Random.nextInt(size)]
}

@SinceKotlin("1.3")
public fun <T> List<T>.random(random: Random): T {
    if (isEmpty()) throw NoSuchElementException("Collection is empty.")
    return this[random.nextInt(size)]
}

@SinceKotlin("1.4")
@kotlin.internal.InlineOnly
public inline fun <T> List<T>.randomOrNull(): T? {
    if (isEmpty()) return null
    return this[Random.nextInt(size)]
}

@SinceKotlin("1.4")
public fun <T> List<T>.randomOrNull(random: Random): T? {
    if (isEmpty()) return null
    return this[random.nextInt(size)]
}
