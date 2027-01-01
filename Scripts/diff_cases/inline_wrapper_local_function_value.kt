inline fun apply(f: (Int) -> Int): Int = f(7) * 2
inline fun outer(noinline g: (Int) -> Int): Int = apply(g) + apply { g(it) }
inline fun applyLong(f: (Long) -> Long): Long = f(Long.MIN_VALUE) + 1L
inline fun applyDouble(f: (Double) -> Double): Double = f(1.5) * 2.0
inline fun applyChar(f: (Char) -> Char): Char = f('a')
inline fun applyBool(f: (Boolean) -> Boolean): Boolean = f(false)
inline fun twice(f: (Int) -> Int): Int = apply(f) + apply { f(it) + 1 }

inline fun <T> applySeven(value: T, op: (T, T, T, T, T, T, T) -> T): T =
    op(value, value, value, value, value, value, value)

fun doubleSeven(op: (Double, Double, Double, Double, Double, Double, Double) -> Double): Double =
    applySeven(3.5, op) + 2.0

fun floatSeven(op: (Float, Float, Float, Float, Float, Float, Float) -> Float): Float =
    applySeven(2.5f, op) + 3.0f

fun textSeven(op: (String, String, String, String, String, String, String) -> String): String =
    applySeven("a", op)

fun sumSeven(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int) = a + b + c + d + e + f + g

fun chooseSeven(add: Int, direct: Boolean): (Int, Int, Int, Int, Int, Int, Int) -> Int {
    if (direct) return ::sumSeven
    return { a, b, c, d, e, f, g -> sumSeven(a, b, c, d, e, f, g) + add }
}

class NominalSeven {
    operator fun invoke(a: Int, b: Int, c: Int, d: Int, e: Int, f: Int, g: Int) = g - a
}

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
    val capture = 2.0
    println(doubleSeven { a, _, _, _, _, _, g -> a + g + capture })
    println(floatSeven { a, _, _, _, _, _, g -> a + g })
    println(textSeven { a, _, _, _, _, _, g -> a + g })
    println(chooseSeven(8, true)(1, 2, 3, 4, 5, 6, 7))
    println(chooseSeven(8, false)(1, 2, 3, 4, 5, 6, 7))
    println(NominalSeven()(1, 2, 3, 4, 5, 6, 7))
}
