import kotlin.collections.indices as positions
import kotlin.collections.lastIndex as end

class Metered<T>(private val values: List<T>) : List<T> by values {
    var reads = 0
    override val size: Int
        get() {
            reads += 1
            return values.size
        }
}

val Metered<Int>.lastIndex: Int get() = 82
val Metered<Int>.indices: IntRange get() = 3..4

fun Metered<Int>.lastInScope(): Int = lastIndex
fun Metered<Int>.rangeInScope(): IntRange = indices
fun <T> List<T>.endFromScope(): Int = end

fun main() {
    val empty = emptyList<String>()
    println(empty.end)
    println(empty.positions.first)
    println(empty.positions.last)
    val values = Metered(listOf(1, 2, 3))
    println(values.lastIndex)
    println(values.indices.first)
    println(values.lastInScope())
    println(values.rangeInScope().first)
    println(values.reads)
    val list: List<Int> = values
    val collection: Collection<*> = values
    println(list.end)
    println(list.positions.last)
    println(collection.positions.first)
    println(list.endFromScope())
    println(values.reads)
    val last: (List<Int>) -> Int = List<Int>::end
    val range: (Collection<*>) -> IntRange = Collection<*>::positions
    println(last(list))
    println(range(collection).last)
    println(values.reads)
}
