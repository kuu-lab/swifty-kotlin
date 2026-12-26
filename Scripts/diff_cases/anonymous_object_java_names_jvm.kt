// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the original JVM-only anonymous class naming contract.
// DIFF_JVM_RUNTIME_PARITY: standalone-class

interface I { fun f(): String }
fun main() {
    val o = object : I { override fun f() = "x" }
    println("'${o.javaClass.simpleName}'")
    println("'${o.javaClass.name}'")
    check(o.javaClass.simpleName == "")
    check(o.javaClass.name == "HelloKt\$main\$o\$1")
}
