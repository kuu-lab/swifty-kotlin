fun main() {
    println(arrayOf("x", "3").firstNotNullOf { it.toIntOrNull() })

    val trace = mutableListOf<String>()
    val values: Array<out String?> = arrayOf(null, "skip", "yes", "forbidden")
    val found = values.firstNotNullOf { value ->
        trace.add(value ?: "null")
        if (value == "forbidden") throw IllegalStateException("not short-circuited")
        if (value == null || value.length != 3) return@firstNotNullOf null
        value + "!"
    }
    println(found)
    println(trace)

    try {
        arrayOf("x", "y").firstNotNullOf { it.toIntOrNull() }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println(e.message)
    }

    try {
        emptyArray<Int>().firstNotNullOf<Int, Int> { throw IllegalStateException("empty array invoked transform") }
        println("unexpected")
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}
