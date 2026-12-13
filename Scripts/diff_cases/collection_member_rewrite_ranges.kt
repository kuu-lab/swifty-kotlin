fun main() {
    val empty = 4..1
    val nonEmpty = 1..4
    val unsignedEmpty = 4uL..1uL
    val unsignedNonEmpty = 1uL..4uL

    println(empty.isEmpty())
    println(nonEmpty.isEmpty())
    println(empty.count())
    println(nonEmpty.count())
    println(unsignedEmpty.isEmpty())
    println(unsignedNonEmpty.isEmpty())
    println(unsignedEmpty.count())
    println(unsignedNonEmpty.count())
}
