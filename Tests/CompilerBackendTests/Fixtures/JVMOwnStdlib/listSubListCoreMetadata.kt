fun main() {
    val values: List<String?> = listOf("a", null, "a", "b")
    println(values.lastIndexOf(element = "a"))
    println(values.lastIndexOf(element = null))
    println(values.lastIndexOf(element = "missing"))
    val slice: List<String?> = values.subList(fromIndex = 1, toIndex = 3)
    println(slice)
    val ref: (Int, Int) -> List<String?> = values::subList
    println(ref(1, 1))
    try { values.subList(fromIndex = 3, toIndex = 1) } catch (_: IllegalArgumentException) { println("bounds") }
    val mutable: MutableList<Int> = mutableListOf(1, 2, 3, 4)
    val view: MutableList<Int> = mutable.subList(fromIndex = 1, toIndex = 3)
    view[0] = 9
    println(mutable)
    view.add(7)
    println(mutable)
    mutable[1] = 8
    println(view)
}
