@JvmInline
value class TaggedValue(val value: Int)

object SameNameOwner {
    fun yield(value: Int): Int = value + 10
}

class InitialProbeFailure : Iterator<Int> {
    override fun hasNext(): Boolean { throw IllegalArgumentException("probe") }
    override fun next(): Int = 0
}

fun main() {
    println(sequence<Int> { yield(2); yield(3) }.toList())
    println(sequence<TaggedValue> { yield(TaggedValue(5)); yield(TaggedValue(6)) }.map { it.value }.toList())
    println(sequence<Int> { yield(SameNameOwner.yield(4)) }.toList())
    println(sequence<Int> {
        try {
            yieldAll(InitialProbeFailure())
        } catch (error: IllegalArgumentException) {
            yield(7)
        }
    }.toList())
}
