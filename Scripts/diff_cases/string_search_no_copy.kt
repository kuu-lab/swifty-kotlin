class Traced(private val s: String) : CharSequence {
    override val length: Int
        get() {
            println("length")
            return s.length
        }
    override fun get(index: Int): Char {
        println("get $index")
        return s[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence = s.subSequence(startIndex, endIndex)
    override fun toString(): String {
        println("toString")
        return s
    }
}

fun probe(name: String, text: String, needle: String, ch: Char) {
    println("$name ${text.indexOf(needle)} ${text.indexOf(ch)} ${text.lastIndexOf(needle)} ${text.lastIndexOf(ch)}")
    for (start in listOf(-1, 0, 2, text.length, text.length + 1)) {
        for (ignoreCase in listOf(false, true)) {
            println(
                "$name $start $ignoreCase " +
                    "${text.indexOf(needle, start, ignoreCase)} ${text.indexOf(ch, start, ignoreCase)} " +
                    "${text.lastIndexOf(needle, start, ignoreCase)} ${text.lastIndexOf(ch, start, ignoreCase)} " +
                    "${text.indexOf("", start, ignoreCase)} ${text.lastIndexOf("", start, ignoreCase)} " +
                    "${text.indexOfAny(charArrayOf(ch, 'z'), start, ignoreCase)} " +
                    "${text.lastIndexOfAny(charArrayOf(ch, 'z'), start, ignoreCase)} " +
                    "${text.startsWith(needle, start, ignoreCase)}"
            )
        }
    }
    for (ignoreCase in listOf(false, true)) {
        println(
            "$name $ignoreCase ${text.contains(needle, ignoreCase)} ${text.contains(ch, ignoreCase)} " +
                "${text.startsWith(needle, ignoreCase)} ${text.startsWith(ch, ignoreCase)} " +
                "${text.endsWith(needle, ignoreCase)} ${text.endsWith(ch, ignoreCase)}"
        )
    }
}

fun main() {
    probe("literal", "abcABCabc", "bc", 'B')
    probe("built", "ab".repeat(4), "BA", 'a')
    probe("unicode", "é\uD83D\uDE00xé\uD83D\uDE00", "\uD83D\uDE00x", 'É')
    probe("lowSurrogate", "a\uD83D\uDE00b", "\uDE00b", '\uD83D')
    probe("empty", "", "a", 'a')
    println("abcabc".substringBefore("c"))
    println("abcabc".substringAfter('b'))
    println("abcabc".substringBeforeLast("b"))
    println("abcabc".substringAfterLast('a'))
    println("abcabc".contains(Traced("ca")))
    println("abcabc".startsWith(Traced("ab")))
    println("abcabc".endsWith(Traced("bc")))
    println("abcabc".startsWith(Traced("ca"), 2))
}
