private fun contentEqualsInfix(x: CharSequence?, y: CharSequence?): Boolean = x contentEquals y
fun main() {
    val a: String? = "hello"
    val d: String? = null
    println(contentEqualsInfix(a, StringBuilder("hello")))
    println(contentEqualsInfix(a, d))
    println(contentEqualsInfix(d, null))
}
