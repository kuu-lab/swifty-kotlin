class Holder(val key: (Int) -> Int)

fun <T> pick(a: T, b: T, selector: (T) -> Comparable<*>?): T =
    if (compareValues(selector(a), selector(b)) <= 0) a else b

inline fun <T> sortedThrough(values: List<T>, noinline other: () -> Unit, crossinline selector: (T) -> Int): List<T> {
    other()
    return values.sortedByDescending(selector)
}

fun makeSelector(sign: Int): (Int) -> Int = { sign * it }

inline fun <T, R : Comparable<R>> List<T>.myMin(selector: (T) -> R): T {
    var best = first()
    var key = selector(best)
    for (element in this) {
        val next = selector(element)
        if (next < key) {
            best = element
            key = next
        }
    }
    return best
}

val registry = mutableListOf<(Int) -> Any?>()

fun <R> add(selector: (Int) -> R) {
    registry.add(selector)
}

fun <R> remove(selector: (Int) -> R) {
    registry.remove(selector)
}

fun <R> keep(selector: (Int) -> R): (Int) -> R = selector

fun registration(selector: (Int) -> Int) {
    add(selector)
    add(selector)
    println(registry.size)
    println(registry[0] == registry[1])
    println(registry.contains(selector))
    remove(selector)
    remove(selector)
    println(registry.size)

    val kept = keep(selector)
    println(kept == selector)
    println(selector == kept)
    println(kept.hashCode() == selector.hashCode())
    println(keep(kept) == selector)
    println(setOf(selector, kept, keep(selector)).size)
    println(kept(4))
    println(keep(::makeSelector) == ::makeSelector)
    println(keep(selector) == makeSelector(1))
}

fun churn(selector: (Int) -> Int) {
    val kept = keep(selector)
    val set = hashSetOf<(Int) -> Int>(kept)
    var sum = 0
    for (i in 0 until 500) {
        sum += keep(selector)(i) + listOf(2, 1).sortedBy(selector)[0]
        if (i % 50 == 0) System.gc()
    }
    println(sum)
    println(kept == selector)
    println(set.contains(selector))
    println(set.contains(keep(selector)))
}

fun run(
    selector: (Int) -> Int,
    length: (String) -> Int,
    half: (Int) -> Double,
    letter: (Int) -> Char,
    depth: Int
) {
    if (depth > 0) run(selector, length, half, letter, depth - 1)
    val values = listOf(3, 1, 2)
    println(values.sortedBy(selector))
    println(values.sortedByDescending(selector))
    println(values.sortedWith(compareBy(selector)))
    println(values.minByOrNull(selector))
    println(values.maxByOrNull(selector))
    println(values.maxOfOrNull(selector))
    println(values.maxOf(selector) + 1)
    println(listOf("ccc", "a", "bb").maxBy(length))
    println(listOf("ccc", "a", "bb").sortedBy(length))
    println(values.sortedBy(half))
    println(values.sortedBy(letter))
    println(values.asSequence().sortedBy(selector).toList())
    println(values.toTypedArray().sortedBy(selector))
    val mutable = values.toMutableList()
    mutable.sortBy(selector)
    println(mutable)
    mutable.sortByDescending(selector)
    println(mutable)
    println(pick(3, 1, selector))
    println(values.sortedBy(Holder(selector).key))
    println(values.sortedBy(makeSelector(-1)))
    println(sortedThrough(values, {}, selector))
    println(values.myMin(selector))
}

fun failing(selector: (Int) -> Int) {
    try {
        println(listOf(3, 1, 2).sortedBy(selector))
    } catch (e: IllegalStateException) {
        println(e.message)
    }
}

fun main() {
    run({ -it }, { it.length }, { -it / 2.0 }, { 'z' - it }, 1)
    failing { error("boom $it") }
    registration { it * 2 }
    churn { it + 1 }
}
