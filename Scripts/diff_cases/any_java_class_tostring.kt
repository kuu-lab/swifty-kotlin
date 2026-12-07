// KSWIFTK_EXECUTION_TEST: module=KUU2189JavaClassToString artifact=fresh stderr=any
// DIFF_JVM
fun main() {
    val text = "x"
    println(text.javaClass.kotlin.toString())
    println(text.javaClass.toString())
}
