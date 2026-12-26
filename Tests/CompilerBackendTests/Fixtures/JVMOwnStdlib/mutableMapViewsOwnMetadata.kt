private fun probe(map: MutableMap<String, Int?>) {
    val keys: MutableSet<String> = map.keys
    val values: MutableCollection<Int?> = map.values
    println(keys.remove("b"))
    println(map)
    println(values.remove(1))
    println(map)
    map["d"] = null
    println(keys)
    println(values)
}
fun main() {
    probe(linkedMapOf("a" to 1, "b" to null, "c" to 1))
    lateinit var keys: MutableSet<String>
    lateinit var values: MutableCollection<Int?>
    val frozen = buildMap<String, Int?> {
        put("x", 5)
        put("y", null)
        keys = this.keys
        values = this.values
        println(values.remove(null))
    }
    println(frozen)
    try { keys.remove("x") } catch (_: UnsupportedOperationException) { println("frozen keys") }
    try { values.clear() } catch (_: UnsupportedOperationException) { println("frozen values") }
}
