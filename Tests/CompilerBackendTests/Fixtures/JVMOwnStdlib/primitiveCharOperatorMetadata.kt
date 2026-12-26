const val plusConst: Char = 'a' + 1
const val minusConst: Char = 'b' - 1
const val deltaConst: Int = '\uFFFF' - '\u0000'
private fun row(first: Char, second: Char, n: Int) {
    val plus: Char = first.plus(other = n)
    val minus: Char = first.minus(other = n)
    val delta: Int = first.minus(other = second)
    val comparison: Int = first.compareTo(other = second)
    println("${plus.hashCode()}:${minus.hashCode()}:$delta:$comparison")
}
fun main() {
    println("$plusConst:$minusConst:$deltaConst")
    row('a', 'c', 2)
    row('\u0000', '\uFFFF', 1)
    row('\uFFFF', '\u0000', 1)
    row('\uD800', '\uD800', -2147483647 - 1)
    row('\uDFFF', '\uD800', 2147483647)
    val plus: (Char, Int) -> Char = Char::plus
    val minus: (Char, Int) -> Char = Char::minus
    val delta: (Char, Char) -> Int = Char::minus
    println("${plus('a', 1)}:${minus('b', 1)}:${delta('c', 'a')}")
    var current = '\u0000'
    var count = 0
    var failures = 0
    while (count < 65536) {
        if ((current + 1) - 1 != current || current - '\u0000' != count) failures++
        current++
        count++
    }
    println(failures)
}
