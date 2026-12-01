private fun defaultFrom(n: Int): Int = n * 3 + 2

tailrec fun Int.rotate(n: Int, left: Int, right: Int = defaultFrom(n)): Int = when (n) {
    0 -> this * 100 + left * 10 + right
    2 -> (this + 1).rotate(n - 1, right, left)
    else -> (this + 1).rotate(n - 1, left)
}

tailrec fun swap(n: Int, a: Int, b: Int): Int =
    if (n == 0) a * 10 + b else swap(n - 1, b, a)

tailrec fun mixed(n: Int): Int = when {
    n <= 0 -> 0
    n % 2 == 0 -> mixed(n - 1)
    else -> 1 + mixed(n - 1)
}

fun main() {
    println(6.rotate(2, 1, 4))
    println(swap(1, 2, 7))
    println(swap(2, 2, 7))
    println(mixed(6))
}
