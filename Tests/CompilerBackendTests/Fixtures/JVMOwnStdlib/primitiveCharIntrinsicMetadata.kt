const val code: Char = 0xD800.toChar()
const val identity: Char = 'x'.toChar()
fun main() {
    println(code.hashCode())
    println(identity)
    for (value in listOf(-2147483647 - 1, -65537, -65536, -1, 0, 65, 0xD800, 0xFFFF, 0x10000, 2147483647)) {
        val first: Char = value.toChar()
        val second: Char = first.toChar()
        println("${first.hashCode()}:${second.hashCode()}")
    }
    var n = 0
    var checksum = 0
    while (n < 65536) {
        val c: Char = n.toChar()
        checksum += c.toChar().hashCode() xor n
        n++
    }
    println(checksum)
    val convert: (Int) -> Char = Int::toChar
    val retain: (Char) -> Char = Char::toChar
    println(retain(convert(65)))
}
