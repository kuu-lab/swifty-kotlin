@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.random.Random

public inline fun <T> Collection<T>.random(): T = random(Random.Default)

public fun <T> Collection<T>.random(random: Random): T {
    if (isEmpty()) throw NoSuchElementException("Collection is empty.")
    return elementAt(random.nextInt(size))
}

public inline fun <T> Collection<T>.randomOrNull(): T? = randomOrNull(Random.Default)

public fun <T> Collection<T>.randomOrNull(random: Random): T? {
    if (isEmpty()) return null
    return elementAt(random.nextInt(size))
}

public fun <T> Iterable<T>.shuffled(): List<T> {
    val result = toMutableList()
    java.util.Collections.shuffle(result)
    return result
}
