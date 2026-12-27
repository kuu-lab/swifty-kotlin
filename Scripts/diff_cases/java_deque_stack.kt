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
    println("[artifact_java_array_deque]")
    caseArtifactJavaArrayDeque()
    println("[linked_list_endpoint_properties]")
    caseLinkedListEndpointProperties()
    println("[java_util_stack]")
    caseJavaUtilStack()
}
