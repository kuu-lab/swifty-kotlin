class Recorded<T>(private val values: List<T>) : List<T> by values {
    var visits = 0

    override fun get(index: Int): T {
        visits = visits * 10 + index + 1
        return values[index]
    }
}

fun <T> lastComponent(values: List<T>): T = values.component5()

fun <T> selected(values: List<T>): T {
    val (first, second, _, fourth, fifth) = values
    println(first)
    println(second == null)
    println(fourth)
    return fifth
}

fun main() {
    val values: List<String?> = listOf("a", null, "c", "d", "e")
    val direct = Recorded(values)
    println(direct.component1())
    println(direct.component2() == null)
    println(direct.component3())
    println(direct.component4())
    println(lastComponent(direct))
    println(direct.visits)
    val destructured = Recorded(values)
    println(selected(destructured))
    println(destructured.visits)
    try {
        println(listOf(1).component2())
    } catch (failure: IndexOutOfBoundsException) {
        println("short")
    }
}
