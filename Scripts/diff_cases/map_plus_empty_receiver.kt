class LoggingEmptyMap : Map<String, Int> {
    override val size: Int
        get() {
            println("size")
            return 0
        }
    override val entries: Set<Map.Entry<String, Int>>
        get() {
            println("entries")
            return emptySet()
        }
    override val keys: Set<String> get() = emptySet()
    override val values: Collection<Int> get() = emptyList()
    override fun isEmpty(): Boolean {
        println("isEmpty")
        return true
    }
    override fun get(key: String): Int? = null
    override fun containsKey(key: String): Boolean = false
    override fun containsValue(value: Int): Boolean = false
}

fun main() {
    println(LoggingEmptyMap() + listOf("a" to 1, "a" to 2))
    println(LoggingEmptyMap() + arrayOf("b" to 3))
    println(LoggingEmptyMap() + arrayOf<Pair<String, Int>>())
}
