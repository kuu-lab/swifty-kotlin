private fun match(value: Int): String? = if (value >= 3) "ref" + value else null

private fun exitsInline(): String {
    arrayOf("continue", "stop").firstNotNullOfOrNull {
        if (it == "stop") return "left outer function"
        null
    }
    return "unexpected"
}

fun main() {
    val trace = mutableListOf<String>()
    val values: Array<out String?> = arrayOf(null, "skip", "yes", "forbidden")
    val threshold = 3
    val suffix = "!"
    val found = values.firstNotNullOfOrNull { value ->
        trace.add(value ?: "null")
        if (value == "forbidden") throw IllegalStateException("not short-circuited")
        if (value == null || value.length != threshold) return@firstNotNullOfOrNull null
        value + suffix
    }
    println(found)
    println(trace)

    var visits = 0
    println(arrayOf(1, 2).firstNotNullOfOrNull { value ->
        visits += value
        null
    })
    println(visits)
    println(emptyArray<Int>().firstNotNullOfOrNull { throw IllegalStateException("empty array invoked transform") })

    val marker = IllegalStateException("preserve me")
    try {
        arrayOf(1, 2, 3).firstNotNullOfOrNull { value ->
            if (value == 2) throw marker
            null
        }
    } catch (caught: IllegalStateException) {
        println(caught === marker)
    }
    println(arrayOf(1, 3, 5).firstNotNullOfOrNull(::match))
    println(arrayOf(1, 2).firstNotNullOfOrNull { value -> if (value == 1) null else Long.MIN_VALUE })
    println(exitsInline())
}
