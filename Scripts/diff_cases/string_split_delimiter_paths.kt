fun main() {
    val inputs = listOf("", ",", "a,b,,c,", "abcABC", "one::two;three", "x😀y😀")
    for (input in inputs) {
        println(input.split(','))
        println(input.split(',', limit = 2))
        println(input.split(",", "::", ";"))
        println(input.split("b", ignoreCase = true))
        println(input.split('B', ignoreCase = true))
        println(input.split("", limit = 3))
        println(input.split("😀"))
        println(input.splitToSequence(',').toList())
        println(input.splitToSequence(",", ";").toList())
        println(input.splitToSequence("b", "::", ignoreCase = true, limit = 2).toList())
        println(input.splitToSequence("").toList())
        val sequence: CharSequence = input
        println(sequence.splitToSequence(",", ";").toList())
    }
    val once = "a,b,c".splitToSequence(',')
    println(once.first())
    println(once.toList())
}
