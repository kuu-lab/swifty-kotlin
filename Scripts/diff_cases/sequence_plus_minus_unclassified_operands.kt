class Ints(private val values: List<Int>) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

class IntSequence(private val values: List<Int>) : Sequence<Int> {
    override fun iterator(): Iterator<Int> = values.iterator()
}

fun main() {
    val arrayBacked: Iterable<Int> = arrayOf(2).asIterable()
    println((sequenceOf(1, 2, 3) - arrayBacked).toList())
    println((sequenceOf(1, 2, 3) + arrayBacked).toList())
    println((sequenceOf(1, 2, 3) - intArrayOf(2).asIterable()).toList())
    println((sequenceOf(1, 2, 3) - Ints(listOf(2))).toList())
    println((sequenceOf(1, 2, 3) + Ints(listOf(4))).toList())
    println((sequenceOf(1, 2, 3) - IntSequence(listOf(2))).toList())
    println((sequenceOf(1, 2, 3) + IntSequence(listOf(4))).toList())

    var removed = 2
    val changing = object : Iterable<Int> {
        override fun iterator(): Iterator<Int> = listOf(removed).iterator()
    }
    val remaining = sequenceOf(1, 2, 3).minus(elements = changing)
    println(remaining.toList())
    removed = 3
    println(remaining.toList())

    val array = arrayOf(2, 3)
    val appended = sequenceOf(1).plus<Int>(elements = array)
    array[0] = 4
    println(appended.toList())

    val first = sequenceOf(1)
    val second = sequenceOf(2)
    val nested = arrayOf<Sequence<Int>>(first)
    val cursor = emptySequence<Sequence<Int>>().plus<Sequence<Int>>(elements = nested).iterator()
    println(cursor.hasNext())
    nested[0] = second
    println(cursor.next() === second)

    println((sequenceOf<Any>(1) + listOf(2).toString()).toList())
    println(sequenceOf(1).plus(2).plusElement(3).minusElement(2).minus(1).toList())

    println((sequenceOf(1, 2, 3) - arrayOf(2)).toList())
    println((sequenceOf(1) + arrayOf(4, 5)).toList())
    println((sequenceOf<Array<Int>>() + arrayOf(1)).toList().size)

    val typedSequence: Sequence<Int> = IntSequence(listOf(2))
    println((sequenceOf(1, 2, 3) - typedSequence).toList())
    println((sequenceOf(1, 2, 3) + typedSequence).toList())

    val mutable = mutableListOf(2)
    val withMutable = sequenceOf(1, 2, 3) + mutable
    val withoutMutable = sequenceOf(1, 2, 3) - mutable
    mutable[0] = 3
    println(withMutable.toList())
    println(withoutMutable.toList())
}
