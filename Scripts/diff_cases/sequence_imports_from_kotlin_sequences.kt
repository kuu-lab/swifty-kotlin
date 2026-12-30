import kotlin.sequences.contains
import kotlin.sequences.groupBy
import kotlin.sequences.indexOfFirst
import kotlin.sequences.indexOfLast
import kotlin.sequences.joinToString
import kotlin.sequences.max
import kotlin.sequences.maxBy
import kotlin.sequences.maxByOrNull
import kotlin.sequences.maxOf
import kotlin.sequences.maxOfOrNull
import kotlin.sequences.maxOfWith
import kotlin.sequences.maxOfWithOrNull
import kotlin.sequences.maxOrNull
import kotlin.sequences.min
import kotlin.sequences.minBy
import kotlin.sequences.minByOrNull
import kotlin.sequences.minOf
import kotlin.sequences.minOfOrNull
import kotlin.sequences.minOfWith
import kotlin.sequences.minOfWithOrNull
import kotlin.sequences.minOrNull
import kotlin.sequences.partition
import kotlin.sequences.sumBy
import kotlin.sequences.sumByDouble

@Suppress("DEPRECATION", "DEPRECATION_ERROR")
fun main() {
    val s = sequenceOf(3, 1, 2)
    val reverse = compareByDescending<Int> { it }
    println(s.contains(2))
    println(s.groupBy { it % 2 })
    println(s.indexOfFirst { it == 1 })
    println(s.indexOfLast { it == 1 })
    println(s.joinToString("|"))
    println(s.maxOrNull())
    println(s.minOrNull())
    println(s.maxBy { -it })
    println(s.maxByOrNull { -it })
    println(s.minBy { -it })
    println(s.minByOrNull { -it })
    println(s.maxOf { it * 2 })
    println(s.maxOfOrNull { it * 2 })
    println(s.maxOfWith(reverse) { it })
    println(s.maxOfWithOrNull(reverse) { it })
    println(s.minOf { it * 2 })
    println(s.minOfOrNull { it * 2 })
    println(s.minOfWith(reverse) { it })
    println(s.minOfWithOrNull(reverse) { it })
    println(s.partition { it > 1 })
    println(sequenceOf(1.5, 2.5).max())
    println(sequenceOf(1.5, 2.5).min())
    println(sequenceOf("a" to 1, "b" to 2).toMap())
}
