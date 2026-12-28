
import java.util.Collections
import java.util.Random

fun <L : List<Int>> checkedSize(values: L): Int = Collections.checkedList(values, Int::class.java).size

private class SwapTraceList : AbstractMutableList<Int>() {
    private val values = mutableListOf(10, 11, 12)
    val events = mutableListOf<String>()
    override val size: Int get() = values.size
    override fun get(index: Int): Int {
        events.add("G$index")
        return values[index]
    }
    override fun set(index: Int, element: Int): Int {
        events.add("S$index:$element")
        return values.set(index, element)
    }
    override fun add(index: Int, element: Int) = values.add(index, element)
    override fun removeAt(index: Int): Int = values.removeAt(index)
    fun snapshot(): String = values.joinToString(",")
}

@Suppress("UNCHECKED_CAST")
fun main() {
    val emptyList = Collections.emptyList<Int>()
    val emptySet = Collections.emptySet<Int>()
    val emptyMap = Collections.emptyMap<String, Int>()
    println("empty:${emptyList.isEmpty()}:${emptyList === Collections.emptyList<Int>()}:${emptySet.isEmpty()}:${emptyMap.isEmpty()}")
    try { emptyList.add(1) } catch (_: UnsupportedOperationException) { println("empty-list-readonly") }

    val singletonList = Collections.singletonList("one")
    val singletonSet = Collections.singleton("one")
    val singletonMap = Collections.singletonMap("one", 1)
    println("single:${singletonList.joinToString()}:${singletonSet.joinToString()}:${singletonMap["one"]}")
    try { singletonList[0] = "two" } catch (_: UnsupportedOperationException) { println("single-list-readonly") }
    println("copies:${Collections.nCopies(3, "x").joinToString()}")
    try { Collections.nCopies(2, 1).clear() } catch (_: UnsupportedOperationException) { println("copies-readonly") }
    println("copies-random-access:${(Collections.nCopies(0, "x") as Any) is RandomAccess}:${(Collections.nCopies(1, "x") as Any) is RandomAccess}:${(Collections.nCopies<String?>(3, null) as Any) is RandomAccess}")

    val reverse = Collections.reverseOrder<Int>()
    println("reverse-order:${reverse.compare(1, 2)}:${Collections.reverseOrder<Int>(null).compare(1, 2)}")
    val sorted = mutableListOf(4, 1, 3, 2)
    Collections.sort(sorted)
    println("sort:${sorted.joinToString()}:${Collections.binarySearch(sorted, 3)}:${Collections.binarySearch(sorted, 5)}")
    Collections.sort(sorted, reverse)
    println("sort-reverse:${sorted.joinToString()}:${Collections.binarySearch(sorted, 2, reverse)}")
    val nullableSorted = mutableListOf<Int?>(2, null) as MutableList<Int>
    try { Collections.sort(nullableSorted) } catch (_: NullPointerException) { println("natural-null") }
    println("minmax:${Collections.min(listOf(3, 1, 2))}:${Collections.max(listOf(3, 1, 2), reverse)}")
    println("frequency:${Collections.frequency(listOf("a", null, "a"), "a")}:${Collections.frequency(listOf("a", null), null)}")
    println("disjoint:${Collections.disjoint(listOf(1, 2), listOf(3, 4))}:${Collections.disjoint(listOf(1, 2), listOf(2, 3))}")

    val filled = mutableListOf(1, 2, 3)
    Collections.fill(filled, 8)
    println("fill:${filled.joinToString()}")
    Collections.copy(filled, listOf(4, 5))
    println("copy:${filled.joinToString()}")
    val widenedDestination = mutableListOf<Any?>(null, null)
    Collections.copy(widenedDestination, listOf("a", "b"))
    println("copy-widened:${widenedDestination.joinToString()}")
    Collections.swap(filled, 0, 2)
    println("swap:${filled.joinToString()}")

    val swapTrace = SwapTraceList()
    Collections.swap(swapTrace, 0, 2)
    println("swap-trace:${swapTrace.events.joinToString(",")}:${swapTrace.snapshot()}")
    swapTrace.events.clear()
    Collections.swap(swapTrace, 1, 1)
    println("swap-same-trace:${swapTrace.events.joinToString(",")}:${swapTrace.snapshot()}")
    val swapNullable = mutableListOf<Int?>(null, 7)
    Collections.swap(swapNullable, 0, 1)
    println("swap-null:${swapNullable[0]},${swapNullable[1]}")
    try {
        Collections.swap(swapNullable, -1, -1)
        println("swap-invalid:missing")
    } catch (_: IndexOutOfBoundsException) { println("swap-invalid") }
    try {
        Collections.swap(Collections.unmodifiableList(listOf(1)), 0, 0)
        println("swap-readonly:missing")
    } catch (_: UnsupportedOperationException) { println("swap-readonly") }
    Collections.rotate(filled, -1)
    println("rotate:${filled.joinToString()}")
    Collections.reverse(filled)
    println("reverse:${filled.joinToString()}")
    println("replace:${Collections.replaceAll(filled, 5, 7)}:${Collections.replaceAll(filled, 9, 0)}:${filled.joinToString()}")
    println("sublist:${Collections.indexOfSubList(listOf(1, 2, 1, 2), listOf(1, 2))}:${Collections.lastIndexOfSubList(listOf(1, 2, 1, 2), listOf(1, 2))}:${Collections.lastIndexOfSubList(filled, emptyList<Int>())}")

    val set = linkedSetOf("a")
    println("add-all:${Collections.addAll(set, "a", "b")}:${Collections.addAll(set, "c")}:${set.joinToString()}")
    println("add-all-empty-readonly:${Collections.addAll(Collections.emptyList<Int>())}")
    val shuffled = mutableListOf(1, 2, 3, 4, 5)
    Collections.shuffle(shuffled, Random(42))
    println("shuffle:${shuffled.joinToString()}")
    val enumerated = Collections.enumeration(listOf("a", "b"))
    println("enumeration:${enumerated.hasMoreElements()}:${Collections.list(enumerated).joinToString()}:${enumerated.hasMoreElements()}")
    val emptyIterator = Collections.emptyIterator<Int>()
    val emptyListIterator = Collections.emptyListIterator<Int>()
    val emptyEnumeration = Collections.emptyEnumeration<Int>()
    println("empty-iterators:${emptyIterator.hasNext()}:${emptyListIterator.nextIndex()}:${emptyEnumeration.hasMoreElements()}")

    println("empty-iterator-errors:${iteratorError { emptyIterator.remove() }}:${iteratorError { emptyIterator.next() }}:${iteratorError { emptyIterator.remove() }}")
    println("empty-list-iterator-errors:${iteratorError { emptyListIterator.remove() }}:${iteratorError { emptyListIterator.set(7) }}:${iteratorError { emptyListIterator.add(7) }}:${iteratorError { emptyListIterator.next() }}:${iteratorError { emptyListIterator.previous() }}:${iteratorError { emptyListIterator.remove() }}:${iteratorError { emptyListIterator.set(7) }}")
    println("empty-list-iterator-state:${emptyListIterator.hasNext()}:${emptyListIterator.hasPrevious()}:${emptyListIterator.nextIndex()}:${emptyListIterator.previousIndex()}")
    val unmodifiableEmpty = Collections.unmodifiableList(emptyList<Int>())
    val unmodifiableIterator = unmodifiableEmpty.iterator()
    val unmodifiableListIterator = unmodifiableEmpty.listIterator()
    println("unmodifiable-empty-errors:${iteratorError { unmodifiableIterator.remove() }}:${iteratorError { unmodifiableListIterator.remove() }}:${iteratorError { unmodifiableListIterator.set(7) }}:${iteratorError { unmodifiableListIterator.add(7) }}")

    val checked = Collections.checkedList(mutableListOf<String>(), String::class.java)
    checked.add("ok")
    val rawChecked = checked as MutableList<Any?>
    try { rawChecked.add(1) } catch (_: ClassCastException) { println("checked-add") }
    try { rawChecked[0] = 2 } catch (_: ClassCastException) { println("checked-set") }
    val synchronized = Collections.synchronizedList(mutableListOf(1, 2))
    synchronized.add(3)
    synchronized.listIterator().add(0)
    println("synchronized:${synchronized.joinToString()}:${synchronized.subList(0, 2).joinToString()}")

    // KUU-3343: Java collection factory results expose Kotlin's size property.
    val checkedSize = Collections.checkedList(listOf(1), Int::class.java)
    val backing = mutableListOf(1, 2)
    val synchronizedSize = Collections.synchronizedList(backing)
    val unmodifiableSize = Collections.unmodifiableList(backing)
    println("sizes:${checkedSize.size}:${synchronizedSize.size}:${unmodifiableSize.size}:${java.util.LinkedList(backing).size}")
    backing.add(3)
    println("updated-sizes:${synchronizedSize.size}:${unmodifiableSize.size}")
    println("bounded-size:${checkedSize(listOf(1, 2))}")
}

private fun iteratorError(operation: () -> Unit): String {
    return try {
        operation()
        "none"
    } catch (_: IllegalStateException) {
        "IllegalStateException"
    } catch (_: UnsupportedOperationException) {
        "UnsupportedOperationException"
    } catch (_: NoSuchElementException) {
        "NoSuchElementException"
    }
}
