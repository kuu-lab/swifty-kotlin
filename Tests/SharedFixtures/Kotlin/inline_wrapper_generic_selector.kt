inline fun leastBy(selector: (Int) -> Int): Int? = listOf(3, 1, 2).minByOrNull(selector)

inline fun greatestBy(selector: (Int) -> Long): Int? = listOf(3, 1, 2).maxByOrNull(selector)

fun plainLeastBy(selector: (Int) -> Int): Int? = listOf(3, 1, 2).minByOrNull(selector)

inline fun leastKey(selector: (Int) -> Int): Int = listOf(3, 1, 2).minOf(selector) + 100

inline fun greatestKey(selector: (Int) -> Double): Double = listOf(3, 1, 2).maxOf(selector) + 0.5

inline fun piped(transform: (Int) -> Int): Int = 5.let(transform) + 1

inline fun leastByName(selector: (Int) -> String): Int? = listOf(3, 1, 2).minByOrNull(selector)

inline fun pipedNullable(t: (Int) -> Int?): Int? = 5.let(t)

fun forwardedPipedNullable(t: (Int) -> Int?): Int? = pipedNullable(t)

fun forwardedLeastBy(selector: (Int) -> Int): Int? = leastBy(selector)

fun forwardedGreatestBy(selector: (Int) -> Long): Int? = greatestBy(selector)

fun forwardedLeastKey(selector: (Int) -> Int): Int = leastKey(selector)

fun forwardedGreatestKey(selector: (Int) -> Double): Double = greatestKey(selector)

fun forwardedPiped(transform: (Int) -> Int): Int = piped(transform)

fun main() {
    println(leastBy { -it })
    println(greatestBy { -it.toLong() })
    println(plainLeastBy { -it })
    println(listOf(3, 1, 2).minByOrNull { -it })
    println(leastKey { it * 10 })
    println(greatestKey { it * 1.5 })
    println(piped { it * 2 })
    val negate: (Int) -> Int = { -it }
    println(leastBy(negate))
    println(leastKey(negate))
    println(piped(negate))
    println(forwardedLeastBy { -it })
    println(forwardedGreatestBy { -it.toLong() })
    println(forwardedLeastKey { it * 10 })
    println(forwardedGreatestKey { it * 1.5 })
    println(forwardedPiped { it * 2 })
    println(leastByName { "k${5 - it}" })
    println(forwardedPipedNullable { null })
    println(forwardedPipedNullable { it * 3 })
}
