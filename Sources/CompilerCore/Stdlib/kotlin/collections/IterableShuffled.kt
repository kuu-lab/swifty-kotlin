@file:kotlin.jvm.JvmName("CollectionsKt")

package kotlin.collections

import kotlin.random.Random

public fun <T> Iterable<T>.shuffled(random: Random): List<T> {
    val result = this.toMutableList()
    var i = result.size - 1
    while (i > 0) {
        val j = random.nextInt(i + 1)
        val temporary = result[i]
        result[i] = result[j]
        result[j] = temporary
        i -= 1
    }
    return result
}
