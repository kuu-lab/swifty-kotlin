fun main() {
    var pulls = 0
    val firstTwo = generateSequence(1) { value ->
        pulls += 1
        value + 1
    }.take(2)
    println("take-before:" + pulls)
    println(firstTwo.toList())
    println("take-after:" + pulls)

    println(generateSequence(1) { it + 1 }.drop(2).take(2).toList())

    val takeLimit = 4
    var takePredicateCalls = 0
    val takenWhile = generateSequence(1) { it + 1 }.takeWhile {
        takePredicateCalls += 1
        it < takeLimit
    }
    println("takeWhile-before:" + takePredicateCalls)
    println(takenWhile.toList())
    println("takeWhile-after:" + takePredicateCalls)

    val dropLimit = 4
    var dropPredicateCalls = 0
    val droppedWhile = generateSequence(1) { it + 1 }.dropWhile {
        dropPredicateCalls += 1
        it < dropLimit
    }.take(2)
    println("dropWhile-before:" + dropPredicateCalls)
    println(droppedWhile.toList())
    println("dropWhile-after:" + dropPredicateCalls)

    try {
        generateSequence(1) { it + 1 }.take(-1).toList()
    } catch (error: IllegalArgumentException) {
        println("take-negative:" + error.message)
    }
    try {
        generateSequence(1) { it + 1 }.drop(-1).toList()
    } catch (error: IllegalArgumentException) {
        println("drop-negative:" + error.message)
    }

    val takeFailure = IllegalStateException("take predicate")
    try {
        generateSequence(1) { it + 1 }.takeWhile {
            if (it == 2) throw takeFailure
            true
        }.toList()
    } catch (error: IllegalStateException) {
        println("takeWhile-exception:" + error.message)
    }

    val dropFailure = IllegalStateException("drop predicate")
    try {
        generateSequence(1) { it + 1 }.dropWhile {
            if (it == 2) throw dropFailure
            true
        }.toList()
    } catch (error: IllegalStateException) {
        println("dropWhile-exception:" + error.message)
    }
}
