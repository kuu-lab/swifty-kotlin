fun firstKey(): Int {
    listOf(1, 2, 3).groupingBy { return it }.eachCount()
    return 0
}

fun main() {
    println(firstKey())
}
