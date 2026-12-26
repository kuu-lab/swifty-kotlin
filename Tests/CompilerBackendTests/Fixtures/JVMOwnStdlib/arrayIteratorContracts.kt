private fun probe(values: Array<String?>) {
    val i = values.iterator()
    println(i.hasNext())
    if (i.hasNext()) {
        println(i.next())
        if (i.hasNext()) {
            values[1] = "mutated"
            println(i.next())
        }
    }
    println(i.hasNext())
    repeat(2) {
        try { println(i.next()) }
        catch (e: NoSuchElementException) { println(e.message) }
    }
}
fun main() {
    probe(arrayOf("a", null))
    probe(arrayOf(null))
    probe(emptyArray())
}
