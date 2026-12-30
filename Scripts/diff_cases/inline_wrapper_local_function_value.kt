inline fun apply(f: (Int) -> Int): Int = f(7) * 2
inline fun outer(noinline g: (Int) -> Int): Int = apply(g) + apply { g(it) }
inline fun applyLong(f: (Long) -> Long): Long = f(Long.MIN_VALUE) + 1L
inline fun applyDouble(f: (Double) -> Double): Double = f(1.5) * 2.0
inline fun applyChar(f: (Char) -> Char): Char = f('a')
inline fun applyBool(f: (Boolean) -> Boolean): Boolean = f(false)
inline fun twice(f: (Int) -> Int): Int = apply(f) + apply { f(it) + 1 }

fun main() {
    println(apply { it + 1 })
    println(outer { it + 1 })
    println(applyLong { it })
    println(applyDouble { it + 0.25 })
    println(applyChar { it + 1 })
    println(applyBool { !it })
    println(twice { it * 10 })
    val k = 5
    println(apply { it * k })
}
