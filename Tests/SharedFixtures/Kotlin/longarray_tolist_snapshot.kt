fun main() {
    val src = longArrayOf(Long.MIN_VALUE, 0L, Long.MAX_VALUE)
    val view = src.asList()
    val copy = src.toList()
    src[0] = -7L
    println(copy)
    println(view)
    println(copy.first() == Long.MIN_VALUE)
    println(copy.contains(Long.MIN_VALUE))
    println(copy.sortedDescending())
    val only = longArrayOf(Long.MIN_VALUE)
    val singleton = only.toList()
    only[0] = 42L
    println(singleton)
    println(singleton.first() == Long.MIN_VALUE)
    println(longArrayOf().toList())
}
