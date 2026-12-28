import java.util.LinkedList
import java.util.ArrayDeque
import java.util.EmptyStackException
import java.util.Stack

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
    println("[java_util_stack]")
    caseJavaUtilStack()
}
