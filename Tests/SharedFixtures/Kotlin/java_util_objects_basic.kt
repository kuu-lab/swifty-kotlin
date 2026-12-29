// KUU-3056: the bundled facade should expose java.util.Objects' core helpers.

import java.util.Objects

private class Value(val number: Int) {
    override fun equals(other: Any?): Boolean = other is Value && number == other.number
    override fun hashCode(): Int = number * 10
    override fun toString(): String = "value:$number"
}

private class HashProbe(
    private val label: String,
    private val value: Int,
    private val trace: MutableList<String>,
    private val fail: Boolean = false
) {
    override fun hashCode(): Int {
        trace.add(label)
        if (fail) error("hash stop")
        return value
    }
}

fun main() {
    println(Objects.equals(1, 1))
    println(Objects.equals(1, 1L))
    println(Objects.equals(null, null))
    println(Objects.equals(null, 1))
    println(Objects.equals(Value(2), Value(2)))

    println(Objects.hash(1, 2))
    println(Objects.hash())
    println(Objects.hash(null))
    println(Objects.hash(Value(2)))
    val trace = mutableListOf<String>()
    println(Objects.hash(HashProbe("first", Int.MAX_VALUE, trace), null, HashProbe("last", Int.MIN_VALUE, trace)))
    println(trace)
    trace.clear()
    try { println(Objects.hash(HashProbe("first", 7, trace), HashProbe("throw", 0, trace, true), HashProbe("never", 9, trace))) }
    catch (e: IllegalStateException) { println(e.message) }
    println(trace)

    println(Objects.toString(1))
    println(Objects.toString(null))
    println(Objects.toString(null, "fallback"))
    println(Objects.toString(1, "fallback"))
    println(Objects.toString(Value(2)))

    println(Objects.requireNonNull(1))
    try {
        Objects.requireNonNull(null as String?)
        println("not thrown")
    } catch (failure: NullPointerException) {
        println("requireNonNull:null")
    }
    try {
        Objects.requireNonNull(null as String?, "missing")
        println("not thrown")
    } catch (failure: NullPointerException) {
        println(failure.message)
    }

    println(Objects.isNull(null))
    println(Objects.isNull(1))
    println(Objects.nonNull(null))
    println(Objects.nonNull(1))

    println(Objects.hashCode(null))
    println(Objects.hashCode(1))
    println(Objects.hashCode(Value(2)))

    val same = Value(2)
    val distinct = Value(2)
    var compareCalls = 0
    val compareProbe = Comparator<Value?> { _, _ ->
        compareCalls++
        37
    }
    println("compare-same:${Objects.compare<Value?>(same, same, compareProbe)}:$compareCalls")
    println("compare-distinct:${Objects.compare<Value?>(same, distinct, compareProbe)}:$compareCalls")
    println("compare-null:${Objects.compare<Value?>(null, null, compareProbe)}:$compareCalls")
    println("compare-null-comparator:${Objects.compare<Value?>(same, same, null)}:${Objects.compare<Value?>(null, null, null)}")
    try {
        Objects.compare<Value?>(same, distinct, null)
        println("compare-distinct-null:missing")
    } catch (_: NullPointerException) { println("compare-distinct-null") }
    val throwProbe = Comparator<Value?> { _, _ -> throw IllegalArgumentException("compare-called") }
    println("compare-same-throw:${Objects.compare<Value?>(same, same, throwProbe)}")
    try {
        Objects.compare<Value?>(same, distinct, throwProbe)
        println("compare-throw:missing")
    } catch (e: IllegalArgumentException) { println("compare-throw:${e.message}") }
}
