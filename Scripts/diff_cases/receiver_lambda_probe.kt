// KSWIFTK_EXECUTION_TEST: module=ReceiverLambdaProbe artifact=fresh surfaces=artifact
// DIFF_JVM
fun probe(): Int.() -> String = { "OK" }

fun box(): String {
    val f = probe()
    return 1.f()
}

fun main() {
    println(box())
}
