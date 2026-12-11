class NotIterable { operator fun iterator(): Int = 1 }
fun main() { for (value in NotIterable()) println(value) }
