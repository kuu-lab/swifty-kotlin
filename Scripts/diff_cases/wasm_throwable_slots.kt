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

private fun checkStringIndex(text: String, index: Int) {
    try {
        println(text[index].code)
    } catch (failure: StringIndexOutOfBoundsException) {
        println("StringIndexOutOfBoundsException")
        println(failure.message)
    }
}

private fun checkStringBounds(text: String) {
    checkStringIndex(text, -1)
    checkStringIndex(text, text.length)
    checkStringIndex(text, Int.MAX_VALUE)
}

private fun caseStringIndexOutOfBounds() {
    println("[string_index_out_of_bounds]")
    checkStringBounds("abc")
    checkStringBounds("𝄞")
    val isolated = 0xD800.toChar().toString()
    checkStringBounds(isolated)
    checkStringBounds("")
    checkStringIndex("abc", 1)
    checkStringIndex("𝄞", 0)
    checkStringIndex("𝄞", 1)
    checkStringIndex(isolated, 0)
    checkStringIndex("a𝄞z", Int.MIN_VALUE)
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
    caseStringIndexOutOfBounds()
}
