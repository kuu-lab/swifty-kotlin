fun main() {
    val windows = sequenceOf(1, 2, 3).windowed(2) {
        println("transform $it")
        it.sum()
    }.iterator()
    println(windows.hasNext())
    println("before next")
    println(windows.next())
    println(windows.next())
    println(windows.hasNext())
    println(sequenceOf(1, 2, 3, 4, 5).windowed(3, 2, true) { it.toString() }.toList())
    println(sequenceOf(1, 2, 3, 4, 5).windowed(3, 1).toList())
    println(sequenceOf(1, 2, 3, 4, 5).windowed(4, 3, true).toList())
    println(sequenceOf(1, 2).windowed(2) { null }.toList())
    println(emptySequence<Int>().windowed(2) { it.size }.toList())
}
