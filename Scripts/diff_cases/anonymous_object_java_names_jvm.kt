// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the original JVM-only anonymous class naming contract.
// DIFF_JVM_RUNTIME_PARITY: standalone-class

interface I { fun f(): String }
private val topLevelNameProbe: I = object : I { override fun f() = "top-level" }
private class AnonymousNameOwner {
    val memberNameProbe: I = object : I { override fun f() = "member" }
    fun methodNameProbe(): I {
        val methodLocal = object : I { override fun f() = "method" }
        return methodLocal
    }
}
fun main() {
    val o = object : I { override fun f() = "x" }
    println("'${o.javaClass.simpleName}'")
    println("'${o.javaClass.name}'")
    check(o.javaClass.simpleName == "")
    check(o.javaClass.name == "HelloKt\$main\$o\$1")
    println(topLevelNameProbe.javaClass.name)
    println(topLevelNameProbe.javaClass.simpleName)
    val owner = AnonymousNameOwner()
    println(owner.memberNameProbe.javaClass.name)
    println(owner.memberNameProbe.javaClass.simpleName)
    val methodValue = owner.methodNameProbe()
    println(methodValue.javaClass.name)
    println(methodValue.javaClass.simpleName)
}
