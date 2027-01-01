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

fun unicode(name: String, text: String, needle: String, ch: Char) {
    val last = text.length - 1
    println("$name ${text.length} ${needle.length}")
    for (start in listOf(0, 1, text.length / 2, last, text.length)) {
        for (ignoreCase in listOf(false, true)) {
            println(
                "$name $start $ignoreCase " +
                    "${text.indexOf(needle, start, ignoreCase)} ${text.indexOf(ch, start, ignoreCase)} " +
                    "${text.lastIndexOf(needle, start, ignoreCase)} ${text.lastIndexOf(ch, start, ignoreCase)} " +
                    "${text.indexOfAny(charArrayOf(ch, '漢'), start, ignoreCase)} " +
                    "${text.lastIndexOfAny(charArrayOf(ch, '漢'), start, ignoreCase)} " +
                    "${text.startsWith(needle, start, ignoreCase)}"
            )
        }
    }
    println(
        "$name ${text.indexOf(needle)} ${text.indexOf(ch)} ${text.lastIndexOf(needle)} ${text.lastIndexOf(ch)} " +
            "${text.contains(needle)} ${text.contains(ch)} ${text.startsWith(needle)} ${text.startsWith(ch)} " +
            "${text.endsWith(needle)} ${text.endsWith(ch)}"
    )
    val built = StringBuilder().append(text).toString()
    val joined = text + needle
    println("$name ${built.indexOf(needle)} ${joined.lastIndexOf(needle)} ${joined.endsWith(needle)} ${joined.indexOf(ch, 1)}")
}

fun unicodeCases() {
    unicode("japanese", "日本語テキストと日本語テキスト", "テキスト", '語')
    unicode("precomposed", "caf\u00e9 caf\u00e9", "f\u00e9", '\u00c9')
    unicode("decomposed", "cafe\u0301 cafe\u0301", "e\u0301", '\u0301')
    unicode("mixedForms", "\u00e9e\u0301\u00e9", "e\u0301", 'e')
    unicode("emojiBefore", "\uD83D\uDE00abc\uD83D\uDE00abc", "abc", 'b')
    unicode("emojiInside", "xa\uD83D\uDE00by a\uD83D\uDE00b", "a\uD83D\uDE00b", 'b')
    unicode("lowStart", "x\uD83D\uDE00y\uD83D\uDE00y", "\uDE00y", '\uDE00')
    unicode("highEnd", "x\uD83D\uDE00y\uD83D\uDE00y", "x\uD83D", '\uD83D')
    unicode("widths", "a\u00e9あ\uD83D\uDE00a\u00e9あ\uD83D\uDE00", "\u00e9あ\uD83D\uDE00", 'あ')
}

fun main() {
    unicodeCases()
    val repeated: CharSequence = "abababaca"
    for (start in listOf(Int.MIN_VALUE, 0, 1, 3, 4, Int.MAX_VALUE)) {
        println("overlap $start ${repeated.indexOf("aba", start)} ${repeated.lastIndexOf("aba", start)}")
        println("prefix $start ${repeated.indexOf("ababaca", start)} ${repeated.lastIndexOf("ababaca", start)}")
        println("empty $start ${repeated.indexOf("", start)} ${repeated.lastIndexOf("", start)}")
    }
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
