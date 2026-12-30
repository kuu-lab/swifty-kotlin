fun byNumber(n: Int): Any =
    when (n) {
        0 -> mapOf<String, Int>("zero" to 0)
        1 -> mapOf<String, List<Int>>("one" to listOf(1))
        2 -> Pair<String, Int>("two", 2)
        3 -> object : Comparable<Map.Entry<String, Int>> {
            override fun compareTo(other: Map.Entry<String, Int>): Int = 0
            override fun toString(): String = "comparable"
        }.toString()
        4, 5, -> listOf(1, 2).fold<Int, Int>(0) { total, item -> total + item }
        else -> mapOf<String, Int>()
    }

fun smaller(n: Int, limit: Int): Boolean =
    when (n) {
        0 -> n < limit
        1 -> limit > n
        else -> n < limit && limit > 0
    }

fun kind(value: Any): String =
    when (value) {
        is Map<*, *>, is List<*> -> "container"
        else -> "other"
    }

fun subjectless(n: Int): Any =
    when {
        n < 0 -> emptyMap<String, Int>()
        else -> Pair<Int, Int>(n, n)
    }

fun join(a: Any, b: Int): String = "$a|$b"

fun main() {
    for (n in 0..6) println(byNumber(n))
    for (n in 0..2) println(smaller(n, 2))
    println(kind(mapOf<String, Int>()))
    println(kind(1))
    println(subjectless(-1))
    println(subjectless(3))
    println(join(when (1) { else -> mapOf<String, Int>() }, 2))
}
