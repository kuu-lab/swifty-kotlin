package kotlin.sequences

import kotlin.random.Random

@SinceKotlin("1.4")
public fun <T> Sequence<T>.shuffled(random: Random): Sequence<T> = sequence {
    val buffer = this@shuffled.toMutableList()
    while (buffer.isNotEmpty()) {
        val index = random.nextInt(buffer.size)
        val last = buffer.removeAt(buffer.size - 1)
        if (index < buffer.size) {
            val selected = buffer[index]
            buffer[index] = last
            yield(selected)
        } else {
            yield(last)
        }
    }
}
