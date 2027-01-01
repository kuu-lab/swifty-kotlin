class Display(val backing: String) : CharSequence {
    override val length get() = backing.length
    override fun get(index: Int) = backing[index]
    override fun subSequence(startIndex: Int, endIndex: Int) = Display(backing.substring(startIndex, endIndex))
    override fun toString() = "display-only-text"
}

fun main() {
    val text = Display("hello world")
    println(text.indexOfAny(listOf("world")))
    println(text.findAnyOf(listOf("world")))
    println(text.lastIndexOfAny(listOf("o")))
    println(text.lastIndexOfAny(listOf("o"), 6))
    println(text.findLastAnyOf(listOf("o")))
    println(text.findLastAnyOf(listOf("o"), 6))
    println(text.contentEquals("hello world"))
    println("hello world".contentEquals(text))
    println(text.contentEquals("HELLO WORLD", ignoreCase = true))
    println("hello".removePrefix(Display("he")))
    println("hello".removeSuffix(Display("lo")))
    println("[hello]".removeSurrounding(Display("["), Display("]")))
    println("hello".removeSurrounding(Display("he"), Display("lo")))
    println("hello".removeSurrounding(Display("h")))
}
