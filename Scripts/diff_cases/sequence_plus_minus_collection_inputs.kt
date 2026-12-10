fun main() {
    val values = sequenceOf(1, 2, 2)
    println(values.plus(sequenceOf(3)).toList())
    println(values.plus(listOf(3, 4)).toList())
    println(values.plus(arrayOf(3, 4)).toList())
    println(values.plus(3).toList())
    println(values.plusElement(3).toList())
    println(values.plus(setOf(3, 4)).toList())

    println(sequenceOf(1, 2, 2, 3).minus(2).toList())
    println(sequenceOf(1, 2, 2, 3).minusElement(2).toList())
    println(sequenceOf(1, 2, 2, 3).minus(listOf(2)).toList())
    println(sequenceOf(1, 2, 2, 2, 3, 3).minus(listOf(2, 2, 3)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(emptyList<Int>()).toList())
    println(sequenceOf(1, 2, 2, 3).minus(arrayOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(sequenceOf(2)).toList())
    println(sequenceOf(1, 2, 2, 3).minus(setOf(2)).toList())

    val mapping = mapOf("key" to 1)
    println(sequenceOf(mapping).plus(mapping).toList())
    println(sequenceOf(mapping, mapping).minus(mapping).toList())
}
