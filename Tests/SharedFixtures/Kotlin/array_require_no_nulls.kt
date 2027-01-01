fun <T : Any> checked(values: Array<T?>): Array<T> = values.requireNoNulls()

fun <T : Any> producer(values: Array<T?>): Array<out T> = values.requireNoNulls()

fun main() {
    val backing = arrayOf<String?>("a", "b")
    val result = checked(backing)
    println(result === backing)
    result[0] = "after"
    println(backing[0])
    backing[1] = "again"
    println(result[1])
    val projected: Array<out String> = producer(backing)
    println(projected === result)
    val empty = emptyArray<String?>()
    println(empty.requireNoNulls() === empty)
    try {
        arrayOf("a", null, "b").requireNoNulls()
        println("accepted")
    } catch (failure: IllegalArgumentException) {
        println("null")
    }
}
