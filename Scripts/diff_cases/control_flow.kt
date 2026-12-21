private fun iterableloopdefault1F(xs: Iterable<Int>) {
    for (x in xs) {
        println(x)
    }
}

private fun caseIterableInterfaceForLoopIteration() {
    iterableloopdefault1F(listOf(0, 2, 4))
}

private fun iterableloopdefault2Pick(s: String, indices: Iterable<Int>): String {
    val sb = StringBuilder()
    for (i in indices) {
        sb.append(s[i])
    }
    return sb.toString()
}

private fun caseIterableInterfaceForLoopElementIsUnboxedPrimitive() {
    println(iterableloopdefault2Pick("abcdef", listOf(1, 3, 5)))
}

private fun iterableloopdefault3Sum(xs: Collection<Int>): Int {
    var total = 0
    for (x in xs) {
        total += x
    }
    return total
}

private fun caseCollectionInterfaceForLoopIteration() {
    println(iterableloopdefault3Sum(listOf(1, 2, 3)))
    println(iterableloopdefault3Sum(setOf(4, 5)))
}

private fun iterableloopdefault4F(xs: Iterable<Int>) {
    for (x in xs) {
        if (x == 2) continue
        if (x == 4) break
        println(x)
    }
}

private fun caseIterableInterfaceForLoopContinueAndBreak() {
    iterableloopdefault4F(listOf(1, 2, 3, 4, 5))
}

private class iterableloopdefault5Counter(val n: Int) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = iterableloopdefault5CounterIterator(n)
}

private class iterableloopdefault5CounterIterator(val n: Int) : Iterator<Int> {
    var i = 0
    override fun hasNext(): Boolean = i < n
    override fun next(): Int {
        val v = i
        i = i + 1
        return v
    }
}

private fun caseSourceIterableClassForLoopIteration() {
    for (x in iterableloopdefault5Counter(3)) {
        println(x)
    }
}

private class iterableloopdefault6Pairs(val n: Int) : Iterable<Pair<Int, Int>> {
    override fun iterator(): Iterator<Pair<Int, Int>> = iterableloopdefault6PairsIterator(n)
}

private class iterableloopdefault6PairsIterator(val n: Int) : Iterator<Pair<Int, Int>> {
    var i = 0
    override fun hasNext(): Boolean = i < n
    override fun next(): Pair<Int, Int> {
        val v = i
        i = i + 1
        return Pair(v, v * 2)
    }
}

private fun caseSourceIterableClassForLoopDestructuring() {
    for ((a, b) in iterableloopdefault6Pairs(3)) {
        println("" + a + ":" + b)
    }
}

private fun iterableloopdefault7F(ps: Iterable<Pair<Int, String>>) {
    for ((a, b) in ps) {
        println("" + a + b)
    }
}

private fun caseIterableInterfaceForLoopDestructuring() {
    iterableloopdefault7F(listOf(Pair(1, "a"), Pair(2, "b")))
}

fun caseNonLocalReturnFinally(): String {
    val events = mutableListOf<String>()
    fun find(): String {
        listOf(1, 2, 3).forEach { value ->
            if (value == 2) {
                try {
                    return "hit:$value"
                } finally {
                    events += "finally:$value"
                }
            }
            events += "visit:$value"
        }
        return "miss"
    }

    val result = find()
    return "$result|${events.joinToString(",")}"
}

class MemberExtensionForLoopAllOperatorsIt {}
class MemberExtensionForLoopAllOperatorsC {}
class MemberExtensionForLoopAllOperatorsX {
    private var available = true
    operator fun MemberExtensionForLoopAllOperatorsIt.hasNext() = if (available) { available = false; true } else false
    operator fun MemberExtensionForLoopAllOperatorsIt.next() = 5
    operator fun MemberExtensionForLoopAllOperatorsC.iterator(): MemberExtensionForLoopAllOperatorsIt = MemberExtensionForLoopAllOperatorsIt()

    fun test() {
        for (i in MemberExtensionForLoopAllOperatorsC()) {
            memberExtensionForLoopAllOperatorsFoo(i)
        }
    }
}

fun memberExtensionForLoopAllOperatorsFoo(x: Int) { println(x) }

fun memberExtensionForLoopAllOperatorsBox(): String {
    MemberExtensionForLoopAllOperatorsX().test()
    return "OK"
}

private fun caseMemberExtensionForLoopAllOperators() { println(memberExtensionForLoopAllOperatorsBox()) }

class MemberExtensionForLoopNextIt {
    var hasNext = true
    operator fun hasNext() = if (hasNext) { hasNext = false; true } else false
}

class MemberExtensionForLoopNextC {
    operator fun iterator(): MemberExtensionForLoopNextIt = MemberExtensionForLoopNextIt()
}

class MemberExtensionForLoopNextX {
    operator fun MemberExtensionForLoopNextIt.next() = 5

    fun test() {
        for (i in MemberExtensionForLoopNextC()) {
            memberExtensionForLoopNextFoo(i)
        }
    }
}

fun memberExtensionForLoopNextFoo(x: Int) { println(x) }

fun memberExtensionForLoopNextBox(): String {
    MemberExtensionForLoopNextX().test()
    return "OK"
}

private fun caseMemberExtensionForLoopNext() { println(memberExtensionForLoopNextBox()) }

class MemberExtensionForLoopPriorityIt {}
class MemberExtensionForLoopPriorityC {
    operator fun iterator(): MemberExtensionForLoopPriorityIt = MemberExtensionForLoopPriorityIt()
}
class MemberExtensionForLoopPriorityOther
class MemberExtensionForLoopPriorityX {
    private var available = true

    operator fun MemberExtensionForLoopPriorityOther.iterator(): MemberExtensionForLoopPriorityIt = MemberExtensionForLoopPriorityIt()
    operator fun MemberExtensionForLoopPriorityC.iterator(): MemberExtensionForLoopPriorityIt = error("member extension must lose to C.iterator")
    operator fun MemberExtensionForLoopPriorityIt.hasNext() = if (available) { available = false; true } else false
    operator fun MemberExtensionForLoopPriorityIt.next() = 5

    fun testForIn() {
        for (value in MemberExtensionForLoopPriorityC()) println(value)
    }

    fun testExplicitCalls() {
        available = true
        val iterator = MemberExtensionForLoopPriorityOther().iterator()
        check(iterator.hasNext())
        check(iterator.next() == 5)
    }
}

private fun caseMemberExtensionForLoopPriority() {
    val x = MemberExtensionForLoopPriorityX()
    x.testForIn()
    x.testExplicitCalls()
    println("OK")
}

operator fun ClosedRange<Double>.iterator() = object : Iterator<Double> {
    private var cur = start
    override fun hasNext() = cur <= endInclusive
    override fun next(): Double { val n = cur; cur += 0.1; return n }
}

private fun caseClosedRangeDoubleIteratorForIn() {
    var sum = 0.0
    for (value in 0.0..1.0) sum += value
    println(sum)
}

class Values(val value: String)
operator fun Values.iterator(): Iterator<String> = object : Iterator<String> {
    var count = 0
    override fun hasNext(): Boolean = count < 2
    override fun next(): String { count++; return value }
}

abstract class FList<T> {
    abstract val head: T
    abstract val tail: FList<T>
    abstract val empty: Boolean

    companion object {
        val emptyFList = object : FList<Any>() {
            override val head: Any get() = throw UnsupportedOperationException()
            override val tail: FList<Any> get() = this
            override val empty: Boolean get() = true
        }
    }

    operator fun plus(head: T): FList<T> = object : FList<T>() {
        override val head: T get() = head
        override val empty: Boolean get() = false
        override val tail: FList<T> get() = this@FList
    }
}

@Suppress("UNCHECKED_CAST")
fun <T> emptyFList(): FList<T> = FList.emptyFList as FList<T>

fun <T> FList<T>.reverse(where: FList<T> = emptyFList<T>()): FList<T> =
    if (empty) where else tail.reverse(where + head)

operator fun <T> FList<T>.iterator(): Iterator<T> = object : Iterator<T> {
    private var current: FList<T> = this@iterator
    override fun next(): T {
        val result = current.head
        current = current.tail
        return result
    }
    override fun hasNext(): Boolean = !current.empty
}

private fun caseTopLevelExtensionForLoop() {
    var simple = ""
    for (value in Values("Z")) simple += value
    println(simple)

    var result = ""
    for (value in (emptyFList<String>() + "O" + "K").reverse()) result += value
    println(result)
}

fun caseBreakContinueEvaluation(): String {
    val values = mutableListOf<Int>()
    for (value in 1..6) {
        if (value == 2) continue
        if (value == 5) break
        values += value * value
    }
    return values.joinToString(",")
}

fun main() {
    println("[member_extension_for_loop_all_operators]")
    caseMemberExtensionForLoopAllOperators()
    println("[member_extension_for_loop_next]")
    caseMemberExtensionForLoopNext()
    println("[member_extension_for_loop_priority]")
    caseMemberExtensionForLoopPriority()
    println("[closed_range_double_iterator_for_in]")
    caseClosedRangeDoubleIteratorForIn()
    println("[top_level_extension_for_loop]")
    caseTopLevelExtensionForLoop()
    println("[nonlocal_return_finally] ${caseNonLocalReturnFinally()}")
    println("[iterable_interface_for_loop_iteration]")
    caseIterableInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_element_is_unboxed_primitive]")
    caseIterableInterfaceForLoopElementIsUnboxedPrimitive()
    println("[collection_interface_for_loop_iteration]")
    caseCollectionInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_continue_and_break]")
    caseIterableInterfaceForLoopContinueAndBreak()
    println("[source_iterable_class_for_loop_iteration]")
    caseSourceIterableClassForLoopIteration()
    println("[source_iterable_class_for_loop_destructuring]")
    caseSourceIterableClassForLoopDestructuring()
    println("[iterable_interface_for_loop_destructuring]")
    caseIterableInterfaceForLoopDestructuring()
    println("[break_continue] ${caseBreakContinueEvaluation()}")
}
