class LiveChars(var text: String) : CharSequence {
    override val length: Int get() = text.length
    override fun get(index: Int): Char {
        println("get $index")
        return text[index]
    }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence {
        println("subSequence $startIndex $endIndex")
        return text.substring(startIndex, endIndex)
    }
}

fun main() {
    val created = LiveChars("a,b,c").splitToSequence(",")
    println("created")
    println(created.first())
    println(LiveChars("a,b,c").splitToSequence(',').first())
    println(LiveChars("a,b;").splitToSequence(",", ";").toList())
    println(LiveChars("a,b;").splitToSequence(',', ';').toList())
    println(LiveChars("a,b,c").splitToSequence(",", limit = 2).toList())
    println(LiveChars("ab").splitToSequence("").toList())
    println(LiveChars("").splitToSequence(",").toList())
    println(LiveChars("aXbxc").splitToSequence("x", ignoreCase = true).toList())
    val live = LiveChars("a,b")
    val later = live.splitToSequence(",")
    live.text = "c,d,e"
    println(later.toList())
    println(later.toList())
    try {
        LiveChars("a").splitToSequence(",", limit = -1)
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}
