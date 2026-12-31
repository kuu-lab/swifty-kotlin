// DIFF_WASM
class E(m: String) : Exception(m) {
    val code = 42
}

open class Base(m: String) : RuntimeException(m) {
    val first = "first"
}

class Derived : Base("derived") {
    val second = 7
}

class Outer {
    class Inner : Exception("nested")
}

fun main() {
    val e = E("m")
    println(e.code)
    println(e.message)
    println(e)

    val d = Derived()
    println(d.first)
    println(d.second)
    println(d.message)
    println(d)

    println(Outer.Inner())

    val anonymous = object : IllegalStateException("anonymous") {
        val extra = 5
    }
    anonymous.addSuppressed(E("on anonymous"))
    println(anonymous.message)
    println(anonymous.suppressedExceptions.size)
    println(anonymous.extra)
    println(anonymous is IllegalStateException)

    val withCause = object : IllegalStateException("outer anonymous", anonymous) {
        val observed = message
    }
    println(withCause.observed)
    println(withCause.cause?.message)

    println(RuntimeException("x"))
    println(IllegalArgumentException())

    val outer = RuntimeException("outer", IllegalStateException("inner"))
    println(outer.message)
    println(outer.cause)
    outer.addSuppressed(E("suppressed"))
    println(outer.suppressedExceptions.size)
    println(outer.suppressedExceptions.first().message)
    println(outer.stackTraceToString().substringBefore('\n'))

    try {
        throw E("thrown")
    } catch (caught: E) {
        println(caught.code)
        println(caught.message)
    }
}
