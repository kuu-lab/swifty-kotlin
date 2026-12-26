private class Traced(private val value: String) : CharSequence {
    override val length: Int get() = value.length
    override fun get(index: Int): Char = value[index]
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        println("call:$startIndex:$endIndex")
        return value.subSequence(startIndex, endIndex)
    }
}
private fun probe(sequence: CharSequence) {
    println(sequence.subSequence(startIndex = 1, endIndex = 3))
    println(sequence.subSequence(2, 2).length)
    val bound: (Int, Int) -> CharSequence = sequence::subSequence
    println(bound(0, 1))
}
fun main() {
    val text = "a😀z"
    val part: CharSequence = text.subSequence(1, 3)
    println(part.length)
    println(part)
    probe(text)
    probe(Traced("abcd"))
    val unbound: (String, Int, Int) -> CharSequence = String::subSequence
    println(unbound("abcd", 1, 3))
    try { text.subSequence(3, 1) } catch (_: IndexOutOfBoundsException) { println("bounds") }
}
