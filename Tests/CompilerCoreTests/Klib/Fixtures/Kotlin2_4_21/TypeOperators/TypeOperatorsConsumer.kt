import klibtypeops.*

fun main() {
    println(erasedIs("yes"))
    println(erasedIs(23))
    println(typedIs(null))
    println(notIs("yes"))
    println(notIs(null))
    println(cast("checked"))
    try {
        println(cast(23))
    } catch (e: ClassCastException) {
        println("ClassCastException")
    }
    try {
        println(cast(null))
    } catch (e: NullPointerException) {
        println("NullPointerException")
    }
    println(castNullable(null) == null)
    println(safeCast("safe"))
    println(safeCast(null) == null)
    println(erasedSafeCast(23) == null)
    println(assertNotNull("asserted"))
    try {
        println(assertNotNull(null))
    } catch (e: NullPointerException) {
        println("NullPointerException")
    }
    discard("unused", true)
    discard("unused", false)
    println(smartCast("copied"))
    println(smartCast(null))
}
