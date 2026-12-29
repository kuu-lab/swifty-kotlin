// DIFF_WASM
@Suppress("UNCHECKED_CAST")
fun asStringArray(value: Any): Array<String> = value as Array<String>

@Suppress("UNCHECKED_CAST")
fun stringArraySizeOrNull(value: Any): Int? = (value as? Array<String>)?.size

fun varargSize(vararg values: String): Int = asStringArray(values).size

fun main() {
    println(varargSize("a", "b"))
    println(asStringArray(arrayOf("c")).size)
    println(asStringArray(listOf("d", "e", "f").toTypedArray()).size)

    println(stringArraySizeOrNull(arrayOf("g")))
    println(stringArraySizeOrNull(listOf("h")))

    try {
        ArrayList<Int>(-1)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
    val list = ArrayList<Int>(4)
    list.add(1)
    println(list)

    val error = RuntimeException("outer", IllegalStateException("inner"))
    val trace = error.stackTraceToString()
    println(trace.contains("java.lang.RuntimeException: outer"))
    println(trace.contains("Caused by: java.lang.IllegalStateException: inner"))
    error.printStackTrace()
}
