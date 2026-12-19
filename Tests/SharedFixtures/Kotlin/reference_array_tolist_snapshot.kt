fun main() {
    val array = arrayOf<String?>("first", null, "last")
    val view = array.asList()
    val snapshot = array.toList()
    array[0] = "changed"
    array[1] = "set"
    println(view)
    println(snapshot)
    val lone = arrayOf<String?>(null)
    val one = lone.toList()
    val oneView = lone.asList()
    lone[0] = "after"
    println(one)
    println(oneView)
    println(emptyArray<String?>().toList())
}
