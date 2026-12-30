fun main() {
    var seeds = 0
    val generated = generateSequence { seeds += 1; if (seeds > 3) null else seeds }
    println(generated.take(0).toList())
    println(seeds)

    val failing = generateSequence<Int> { error("generator") }
    println(failing.take(0).toList())

    val source = sequenceOf(1, 2, 3)
    println(source.drop(0) === source)
    println(source.take(0).toList())
    println(source.take(2).toList())
    println(source.drop(2).toList())
    println(listOf(1, 2, 3).asSequence().take(2).drop(1).toList())
}
