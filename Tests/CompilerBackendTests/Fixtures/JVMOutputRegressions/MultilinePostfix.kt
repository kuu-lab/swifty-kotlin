class Box(var value: Int)

fun main() {
    val box: Any = Box(1)
    println("before")
    (box as Box).value = 3
    val value = when (box.value) {
        3 -> "matched"
        else -> "different"
    }.uppercase()
    println(value)
    println(box.value == 3
        && value == "MATCHED")
    println(box.value)
}