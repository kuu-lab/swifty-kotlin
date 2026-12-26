private fun signedRanges(b: Byte, s: Short, i: Int, l: Long, endB: Byte, endS: Short, endI: Int, endL: Long) {
    val abendB: IntRange = b..endB
    println(abendB.toList())
    val abendS: IntRange = b..endS
    println("${abendS.toList()}")
    val abendI: IntRange = b..endI
    println("${abendI.toList()}")
    val abendL: LongRange = b..endL
    println("${abendL.toList()}")
    val asendB: IntRange = s..endB
    println("${asendB.toList()}")
    val asendS: IntRange = s..endS
    println("${asendS.toList()}")
    val asendI: IntRange = s..endI
    println("${asendI.toList()}")
    val asendL: LongRange = s..endL
    println("${asendL.toList()}")
    val aiendB: IntRange = i..endB
    println("${aiendB.toList()}")
    val aiendS: IntRange = i..endS
    println("${aiendS.toList()}")
    val aiendI: IntRange = i.rangeTo(other = endI)
    val biendI: IntRange = i.rangeUntil(other = endI)
    println("${aiendI.toList()}:${biendI.toList()}")
    val aiendL: LongRange = i..endL
    println("${aiendL.toList()}")
    val alendB: LongRange = l..endB
    println("${alendB.toList()}")
    val alendS: LongRange = l..endS
    println("${alendS.toList()}")
    val alendI: LongRange = l..endI
    println("${alendI.toList()}")
    val alendL: LongRange = l..endL
    println("${alendL.toList()}")
}
private fun chars(first: Char, end: Char) {
    val closed: CharRange = first.rangeTo(other = end)
    println(closed.toList())
}
private fun floating(first: Double, end: Double) {
    val range: ClosedFloatingPointRange<Double> = first..end
    println(range.contains(2.5))
}
private fun <T : Comparable<T>> generic(first: T, end: T): ClosedRange<T> = first..end
fun main() {
    signedRanges(1, 1, 1, 1L, 3, 3, 3, 3L)
    chars('a', 'c')
    floating(1.5, 3.5)
    println(generic("a", "c").contains("b"))
    println(listOf(0..2, 2..1).map { it.toList() })
    val edge: IntRange = 2147483647 - 1..2147483647
    for (value in edge) println(value)
    println((1..<(-2147483647 - 1)).isEmpty())
}
