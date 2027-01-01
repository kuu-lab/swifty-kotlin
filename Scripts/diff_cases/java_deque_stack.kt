import java.util.LinkedList
import java.util.ArrayDeque
import java.util.EmptyStackException
import java.util.Stack
import java.util.PriorityQueue

// KUU-1897: native heap ordering, duplicate retention, and queue boundaries.

interface Tagged { fun tag(): Int }
class Work(val cost: Int) : Tagged, Comparable<Work> {
    override fun tag(): Int = cost
    override fun compareTo(other: Work): Int = cost.compareTo(other.cost)
}
data class Job(val cost: Int)

fun <T> drain(queue: PriorityQueue<T>): List<T> {
    val values = mutableListOf<T>()
    while (queue.isNotEmpty()) values.add(queue.remove())
    return values
}

private fun casePriorityQueueHeapAndBoundaryContracts() {
    val natural = PriorityQueue<Int>(1)
    for (value in listOf(3, Int.MIN_VALUE, 1, 3, 0, Int.MAX_VALUE, -1)) natural.add(value)
    println(natural.size)
    println(natural.peek())
    println(natural.element())
    println(drain(natural))
    println(natural.isEmpty())
    println(natural.poll() == null)
    println(natural.peek() == null)
    try { natural.remove() } catch (e: NoSuchElementException) { println("empty-remove") }
    try { natural.element() } catch (e: NoSuchElementException) { println("empty-element") }

    val descending = PriorityQueue<Int>(2, Comparator { a, b -> b.compareTo(a) })
    for (value in listOf(2, 5, 1, 5, 3)) descending.offer(value)
    println(drain(descending))
    val nullOrder: Comparator<Int>? = null
    val nullComparator = PriorityQueue<Int>(nullOrder)
    nullComparator.add(2)
    nullComparator.add(1)
    println(nullComparator.comparator() == null)
    println(drain(nullComparator))

    val works = PriorityQueue<Work>()
    works += Work(9)
    works += Work(2)
    works += Work(2)
    println(works.poll()!!.cost)
    println(works.remove().cost)
    println(works.remove().cost)
    println(works.isEmpty())

    val byCost: Comparator<Job> = compareBy { it.cost }
    val jobs = PriorityQueue<Job>(byCost)
    jobs.add(Job(7))
    jobs.add(Job(1))
    println(jobs.comparator() === byCost)
    println(jobs.remove().cost)
    println(jobs.remove().cost)

    val words = PriorityQueue<String>()
    words.add("z")
    words.add("aa")
    words.add("a")
    println(drain(words))

    for (capacity in listOf(0, -1)) {
        try { PriorityQueue<Int>(capacity) } catch (e: IllegalArgumentException) { println("bad-capacity") }
    }
    val nullable = PriorityQueue<Int?>()
    try { nullable.add(null) } catch (e: NullPointerException) { println("null-element") }
    println(nullable.isEmpty())
    nullable.add(Int.MIN_VALUE)
    nullable.offer(1)
    println(drain(nullable))
    val nullableWords = PriorityQueue<String?>()
    try { nullableWords.offer(null) } catch (e: NullPointerException) { println("null-string") }
    nullableWords.add("a")
    println(nullableWords.remove())
    val nonComparable = PriorityQueue<Any>()
    try { nonComparable.add(Any()) } catch (e: ClassCastException) { println("non-comparable") }
    println(nonComparable.isEmpty())
    val throwing = PriorityQueue<Int>(Comparator { _, _ -> throw IllegalArgumentException("compare") })
    throwing.add(1)
    try { throwing.add(2) } catch (e: IllegalArgumentException) { println(e.message) }
    println(throwing.size)

    val removed = PriorityQueue<Int>()
    for (value in listOf(1, 4, 2, 5, 6, 3, 7)) removed.add(value)
    println(removed.remove(4))
    println(removed.remove(9))
    println(drain(removed))

    val repairUp = PriorityQueue<Int>()
    for (value in listOf(1, 4, 2, 6, 5, 3)) repairUp.add(value)
    println(repairUp.remove(6))
    println(drain(repairUp))

    val iterated = PriorityQueue<Int>()
    for (value in listOf(5, 2, 4, 1, 3, 2)) iterated.add(value)
    val iterator = iterated.iterator()
    var visited = 0
    while (iterator.hasNext()) {
        val value = iterator.next()
        visited += 1
        if (value % 2 == 0) iterator.remove()
    }
    println(visited)
    println(drain(iterated))
    iterated.add(3)
    iterated.clear()
    println(iterated.isEmpty())

    val chars = PriorityQueue<Char>(Comparator { a, b -> a.code.compareTo(b.code) })
    chars.add(256.toChar())
    val charIterator = chars.iterator()
    println(charIterator.next().code)
    charIterator.remove()
    println(chars.isEmpty())
}

private fun casePriorityQueueMinimalReproducer(){val queue=PriorityQueue<Int>();queue.add(3);queue.add(1);println(queue.remove());println(queue.remove())}

fun llvmArtifactHailstone(n: Int): ArrayDeque<Int> {
    val hails = ArrayDeque<Int>()
    hails.addFirst(n)
    return hails
}

private fun caseArtifactJavaArrayDeque() {
    val deque = ArrayDeque<Int>()
    deque.addFirst(2)
    deque.addLast(3)
    println(deque.first)
    println(deque.last)
    println(deque.peekFirst())
    println(deque.peekLast())
    println(deque.offerFirst(1))
    println(deque.offerLast(4))
    println(deque)
    println(deque.pollFirst())
    println(deque.pollLast())
    println(deque)
    println(deque.removeFirstOccurrence(3))
    println(deque.first)
    println(deque.removeLastOccurrence(2))
    println(deque.isEmpty())

    val copied = ArrayDeque<Int>(listOf(5, 6))
    println("${copied.remove()} ${copied.element()} ${copied.peek()}")
    copied.push(4)
    println("${copied.pop()} ${copied.poll()}")
    println(llvmArtifactHailstone(7).first)

    for (capacity in listOf(Int.MIN_VALUE, -1, 0, 1, 16)) {
        println("capacity:$capacity")
        try {
            val sized = ArrayDeque<Int>(capacity)
            println("${sized.size} ${sized.pollFirst()} ${sized.pollLast()}")
            sized.addFirst(2)
            sized.addLast(3)
            println("${sized.pollFirst()} ${sized.pollLast()} ${sized.isEmpty()}")
        } catch (_: IllegalArgumentException) {
            println("rejected")
        }
    }
}

private class LinkedOccurrenceProbe(val value: Int) {
    var calls = 0
    override fun hashCode(): Int = value
    override fun equals(other: Any?): Boolean {
        calls++
        return other is LinkedOccurrenceProbe && value == other.value
    }
}

private fun caseLinkedListOccurrenceEqualityReceiver() {
    for (needleValue in listOf(2, 3)) {
        for (operation in listOf("firstOccurrence", "lastOccurrence")) {
            val first = LinkedOccurrenceProbe(1)
            val second = LinkedOccurrenceProbe(2)
            val duplicate = LinkedOccurrenceProbe(2)
            val needle = LinkedOccurrenceProbe(needleValue)
            val items = listOf(first, second, duplicate)
            val list = LinkedList(items)
            val removed = if (operation == "firstOccurrence") list.removeFirstOccurrence(needle)
                else list.removeLastOccurrence(needle)
            val surviving = items.map { item -> list.any { it === item } }
            println("linked|$operation|$needleValue|$removed|${needle.calls},${first.calls},${second.calls},${duplicate.calls}|${surviving.joinToString(",")}")
        }
    }
}

private fun caseLinkedListEndpointProperties() {
    val list = java.util.LinkedList<String?>()
    list.add(null)
    list.add("tail")
    println("${list.first}:${list.getFirst()}:${list.last}:${list.getLast()}")
    list.removeFirst()
    list.addLast(null)
    println("${list.first}:${list.getFirst()}:${list.last}:${list.getLast()}")
    list.clear()
    for (mode in 0..3) {
        try {
            println(when (mode) { 0 -> list.first; 1 -> list.getFirst(); 2 -> list.last; else -> list.getLast() })
        } catch (_: NoSuchElementException) { println("$mode:empty") }
    }
}

private fun resolveLocalDepth(scopes: Stack<MutableMap<String, Boolean>>, name: String): Int {
    for (i in (scopes.size - 1) downTo 0) {
        if (scopes[i].containsKey(name)) return scopes.size - 1 - i
    }
    return -1
}

/*
 * KUU-2013: nullable, non-destructive LinkedList tail access.
 * Upstream Stack2.kt: https://github.com/DmitryTsyvtsyn/Kotlin-Algorithms-and-Design-Patterns/blob/1f89f062a056e24cc289ffdd0c6e23cadf8df887/src/main/kotlin/structures/Stack2.kt
 * Upstream Stack2Test.kt: https://github.com/DmitryTsyvtsyn/Kotlin-Algorithms-and-Design-Patterns/blob/1f89f062a056e24cc289ffdd0c6e23cadf8df887/src/test/kotlin/structures/Stack2Test.kt
 * The first four output lines preserve the issue's exact minimal reproducer.
 * Stack2 below preserves the upstream operations, with peek returning T? to
 * express the native nullable API rather than Java's platform return type.
 * KUU-2022 tracks the unchanged upstream platform-type return compatibility.
 */

private class Stack2<T> {
    private val data = LinkedList<T>()

    val isEmpty: Boolean
        get() = data.size == 0

    val size: Int
        get() = data.size

    fun push(item: T) {
        data.add(item)
    }

    fun pop(): T {
        if (isEmpty) throw IllegalArgumentException("Stack is empty!")
        return data.removeLast()
    }

    fun peek(): T? {
        if (isEmpty) throw IllegalArgumentException("Stack is empty!")
        return data.peekLast()
    }

    fun clear() {
        data.clear()
    }
}

private fun case_kuu2013_linked_list_peek_last() {
    val q=LinkedList<String>(); println(q.peekLast()); q.add("a"); q.add("b"); println(q.peekLast()); println(q.size); q.clear(); println(q.peekLast())

    val strings = LinkedList<String>()
    val emptyString: String? = strings.peekLast()
    println("string-empty:$emptyString:${strings.size}")
    strings.add("head")
    val singleString: String? = strings.peekLast()
    println("string-single:$singleString:${strings.size}")
    strings.add("tail")
    val tailString: String? = strings.peekLast()
    println("string-tail:${tailString?.length}:${strings.peekLast()}:${strings.size}:${strings.first}")
    println("string-pop:${strings.removeLast()}:${strings.peekLast()}:${strings.size}")
    strings.clear()
    println("string-clear:${strings.peekLast()}:${strings.size}")

    val ints = LinkedList<Int>()
    val emptyInt: Int? = ints.peekLast()
    println("int-empty:$emptyInt:${ints.size}")
    ints.add(7)
    val singleInt: Int? = ints.peekLast()
    println("int-single:${singleInt!! + 1}:${ints.size}")
    ints.add(42)
    val tailInt: Int? = ints.peekLast()
    println("int-tail:${tailInt!! + 1}:${ints.peekLast()}:${ints.size}:${ints.first}")
    println("int-pop:${ints.removeLast()}:${ints.peekLast()}:${ints.size}")
    ints.clear()
    println("int-clear:${ints.peekLast()}:${ints.size}")

    val nullableInts = LinkedList<Int?>()
    println("nullable-int-empty:${nullableInts.peekLast()}:${nullableInts.size}")
    nullableInts.add(null)
    println("nullable-int-single:${nullableInts.peekLast()}:${nullableInts.size}")
    nullableInts.add(9)
    val nullableIntTail: Int? = nullableInts.peekLast()
    println("nullable-int-value:${nullableIntTail!! + 1}:${nullableInts.size}")
    nullableInts.add(null)
    println("nullable-int-tail:${nullableInts.peekLast()}:${nullableInts.peekLast()}:${nullableInts.size}")
    println("nullable-int-pop:${nullableInts.removeLast()}:${nullableInts.peekLast()}:${nullableInts.size}")
    nullableInts.clear()
    println("nullable-int-clear:${nullableInts.peekLast()}:${nullableInts.size}")

    val nullableStrings = LinkedList<String?>()
    println("nullable-string-empty:${nullableStrings.peekLast()}:${nullableStrings.size}")
    nullableStrings.add("a")
    val nullableStringTail: String? = nullableStrings.peekLast()
    println("nullable-string-single:${nullableStringTail?.length}:${nullableStrings.size}")
    nullableStrings.add(null)
    println("nullable-string-tail:${nullableStrings.peekLast()}:${nullableStrings.peekLast()}:${nullableStrings.size}:${nullableStrings.first}")
    nullableStrings.clear()
    println("nullable-string-clear:${nullableStrings.peekLast()}:${nullableStrings.size}")

    // Preserve Stack2Test's push/pop/peek/clear assertions and check empty guards.
    val stack = Stack2<Int>()
    stack.push(1)
    stack.push(2)
    stack.push(3)
    check(!stack.isEmpty)
    check(stack.size == 3)
    check(stack.pop() == 3)
    check(stack.pop() == 2)
    check(stack.pop() == 1)
    check(stack.isEmpty)
    check(stack.size == 0)
    stack.push(10)
    stack.push(20)
    stack.push(30)
    check(stack.size == 3)
    check(stack.peek() == 30)
    check(stack.peek() == 30)
    check(stack.size == 3)
    stack.clear()
    check(stack.isEmpty)
    check(stack.size == 0)
    try {
        stack.peek()
        error("Empty peek must throw")
    } catch (exception: IllegalArgumentException) {
        println("stack-peek:${exception.message}")
    }
    try {
        stack.pop()
        error("Empty pop must throw")
    } catch (exception: IllegalArgumentException) {
        println("stack-pop:${exception.message}")
    }
    println("stack:${stack.isEmpty}:${stack.size}")
}

// KUU-2022: Java peekLast preserves platform returns and nullable elements.
fun <T> tail(q: LinkedList<T>): T = q.peekLast()
private fun case_kuu2022_linked_list_platform_return() { val q = LinkedList<Int>(); q.add(7); println(tail(q))
    println("int:${q.peekLast() + 1}:${q.size}")
    println("unary:${-q.peekLast()}")
    val booleans = LinkedList<Boolean>()
    booleans.add(false)
    println("bool:${!booleans.peekLast()}:${booleans.peekLast() && true}:${false || booleans.peekLast()}")
    if (booleans.peekLast()) println("unexpected-condition") else println("condition:false")
    when { booleans.peekLast() -> println("unexpected-when"); else -> println("when:false") }
    val longs = LinkedList<Long>()
    longs.add(2147483648L)
    println("long:${longs.peekLast() + 1L}")
    val doubles = LinkedList<Double>()
    doubles.add(1.5)
    println("double:${doubles.peekLast() + 0.5}")
    val strings = LinkedList<String>()
    println("empty:${strings.peekLast()}:${strings.size}")
    println(strings.peekLast())
    print(strings.peekLast()); println()
    println("concat:" + LinkedList<Int>().peekLast())
    println(listOf<Int?>(1) + LinkedList<Int>().peekLast())
    strings.add("hello")
    val value: String = strings.peekLast()
    println("string:${value.length}:${tail(strings)}:${strings.size}")
    strings.clear()
    val empty: String? = tail(strings)
    println("clear:$empty:${strings.size}")
    val nullable = LinkedList<Int?>()
    println("nullable-empty:${tail(nullable)}")
    nullable.add(9)
    val number: Int? = tail(nullable)
    println("nullable-value:$number:${nullable.size}")
    nullable.add(null)
    println("nullable-null:${tail(nullable)}:${nullable.peekLast()}:${nullable.size}")
    checkPlatformNulls()
    val nullableStrings = LinkedList<String?>()
    nullableStrings.add(null)
    println("nullable-string:${tail(nullableStrings)}:${nullableStrings.size}")
}

fun concrete(q: LinkedList<String>): String = q.peekLast()
fun <T : Any> bounded(q: LinkedList<T>): T = q.peekLast()
fun consume(value: String) { println("unexpected-consume") }
fun checkPlatformNulls() {
    val empty = LinkedList<String>()
    try { val value: String = empty.peekLast(); println("unexpected-local") }
    catch (e: NullPointerException) { println("npe:local") }
    try { concrete(empty); println("unexpected-return") }
    catch (e: NullPointerException) { println("npe:return") }
    try { bounded(empty); println("unexpected-bound") }
    catch (e: NullPointerException) { println("npe:bound") }
    try { consume(empty.peekLast()); println("unexpected-argument") }
    catch (e: NullPointerException) { println("npe:argument") }
    val function: (String) -> Unit = { println("unexpected-function") }
    try { function(empty.peekLast()) }
    catch (e: NullPointerException) { println("npe:function") }
    val emptyInts = LinkedList<Int>()
    try { println(-emptyInts.peekLast()) }
    catch (e: NullPointerException) { println("npe:unary") }
    val emptyBooleans = LinkedList<Boolean>()
    try { println(emptyBooleans.peekLast() && true) }
    catch (e: NullPointerException) { println("npe:boolean") }
    try { println(!emptyBooleans.peekLast()) }
    catch (e: NullPointerException) { println("npe:boolean-not") }
    try { if (emptyBooleans.peekLast()) println("unexpected-condition") }
    catch (e: NullPointerException) { println("npe:condition") }
    try { when { emptyBooleans.peekLast() -> println("unexpected-when"); else -> println("unexpected-else") } }
    catch (e: NullPointerException) { println("npe:when") }
    println("short-circuit:${false && emptyBooleans.peekLast()}:${true || emptyBooleans.peekLast()}")
}

private fun caseJavaUtilStack() {
    val stack = Stack<String>()
    check(stack.push("a") == "a")
    stack.push("b")
    println(stack.pop())
    println(stack.peek())
    println(stack.size)
    println(stack.isEmpty())
    println(stack.pop())
    println(stack.isEmpty())

    val empty = Stack<String>()
    try {
        empty.pop()
        println("pop:missing")
    } catch (_: EmptyStackException) {
        println("pop:empty")
    }
    try {
        empty.peek()
        println("peek:missing")
    } catch (_: EmptyStackException) {
        println("peek:empty")
    }

    val scopes = Stack<MutableMap<String, Boolean>>()
    scopes.push(mutableMapOf("root" to true))
    scopes.push(mutableMapOf("parent" to true))
    scopes.push(mutableMapOf("current" to true))
    println(resolveLocalDepth(scopes, "root"))
    println(resolveLocalDepth(scopes, "parent"))
    println(resolveLocalDepth(scopes, "current"))
}

fun main() {
    println("[kuu2013_linked_list_peek_last]")
    case_kuu2013_linked_list_peek_last()
    println("[kuu2022_linked_list_platform_return]")
    case_kuu2022_linked_list_platform_return()
    println("[artifact_java_array_deque]")
    caseArtifactJavaArrayDeque()
    println("[linked_list_endpoint_properties]")
    caseLinkedListEndpointProperties()
    caseLinkedListOccurrenceEqualityReceiver()
    println("[java_util_stack]")
    caseJavaUtilStack()
    println("[priority_queue_minimal]")
    casePriorityQueueMinimalReproducer()
    println("[priority_queue_heap_boundary_contracts]")
    casePriorityQueueHeapAndBoundaryContracts()
}
