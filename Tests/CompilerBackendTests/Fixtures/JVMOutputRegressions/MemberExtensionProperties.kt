class Formatter(private val prefix: String) {
    private var stored = 0
    private val String.label get() = prefix + this
    private var String.total: Int
        get() = prefix.length + length
        set(value) { stored = value + length }
    private val String.display get() = label + "=" + total

    fun format(text: String?): String? = text?.display
    fun update(text: String) {
        text.total += 4
        println(stored)
    }
}

fun main() {
    val formatter = Formatter("> ")
    println(formatter.format("abc"))
    println(formatter.format(null))
    formatter.update("abc")
}