fun main() {
    val values: MutableList<String?> = mutableListOf("a", "b")
    values.add(index = 1, element = null)
    println(values)
    println(values.addAll(index = 2, elements = listOf("x", "y")))
    println(values)
    println(values.addAll(index = 0, elements = emptyList()))
    println(values)
    val add: (Int, String?) -> Unit = values::add
    add(0, "first")
    val bulk: (Int, Collection<String?>) -> Boolean = values::addAll
    println(bulk(values.size, listOf(null)))
    println(values)
    try { values.add(index = -1, element = "bad") } catch (_: IndexOutOfBoundsException) { println("bounds") }
    try { values.addAll(index = values.size + 1, elements = emptyList()) } catch (_: IndexOutOfBoundsException) { println("bulk bounds") }
}
