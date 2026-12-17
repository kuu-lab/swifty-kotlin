private fun indexOfFindsTheFirstOccurrence() {
    val values = sequenceOf(10, 20, 10, 30)
    println(values.indexOf(10))
    println(values.indexOf(20))
    println(values.indexOf(99))
}

private fun singleRejectsInvalidCardinality() {
    try {
        sequenceOf(1, 2).single()
        println("missing-multiple")
    } catch (e: IllegalArgumentException) {
        println("multiple: IAE")
    } catch (e: NoSuchElementException) {
        println("multiple: NSE")
    } catch (e: Exception) {
        println("multiple: Exception")
    } catch (e: Throwable) {
        println("multiple: Throwable")
    }

    try {
        emptySequence<Int>().single()
        println("missing-empty")
    } catch (e: IllegalArgumentException) {
        println("empty: IAE")
    } catch (e: NoSuchElementException) {
        println("empty: NSE")
    } catch (e: Exception) {
        println("empty: Exception")
    } catch (e: Throwable) {
        println("empty: Throwable")
    }
}

private fun plusMinusChooseCollectionAndElementOverloads() {
    println(sequenceOf(1, 2, 2, 3).plus(sequenceOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(listOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(arrayOf(4)).toList())
    println(sequenceOf(1, 2, 2, 3).plus(4).toList())
    println(sequenceOf(1, 2, 2, 3).plusElement(4).toList())
    println(sequenceOf(1, 2, 2, 3).plus(setOf(4)).toList())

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

fun main() {
    indexOfFindsTheFirstOccurrence()
    singleRejectsInvalidCardinality()
    plusMinusChooseCollectionAndElementOverloads()
}
