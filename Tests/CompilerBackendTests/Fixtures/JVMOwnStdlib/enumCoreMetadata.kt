enum class Color { RED, BLUE;
    override fun toString(): String = "color:$name"
}
private fun <E : Enum<E>> names(value: E): String = "${value.name}:${value.ordinal}"
fun main() {
    println(names(Color.BLUE))
    println(Color.RED.compareTo(Color.BLUE))
    println(Color.valueOf("RED"))
    println(Color.values().toList())
    println(Color.entries.toList())
    val copy = Color.values()
    copy[0] = Color.BLUE
    println(Color.values()[0] === Color.RED)
    println(Color.RED.hashCode() == Color.RED.hashCode())
    println(Color.RED.equals(Color.BLUE))
    try { Color.valueOf("missing") } catch (_: IllegalArgumentException) { println("missing") }
}
