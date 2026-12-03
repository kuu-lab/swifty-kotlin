// DIFF_JVM
@Deprecated("compatibility", level = DeprecationLevel.HIDDEN)
fun Token(value: Int): Token = Token(value + 100)

class Token(val value: Int)

fun main() {
    println(Token(7).value)
}
