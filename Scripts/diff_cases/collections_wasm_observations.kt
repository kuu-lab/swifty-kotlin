// DIFF_WASM

private fun reportListState(values: List<Int?>) {
    println(values.isEmpty())
    println(values.size)
}

private fun caseListEmptyAndSize() {
    println("[list_empty_and_size]")
    val empty = listOf<Int?>()
    val readOnly = listOf<Int?>(7, null, 9)
    val mutableEmpty: MutableList<Int?> = arrayListOf<Int?>()
    val mutable: MutableList<Int?> = arrayListOf<Int?>(7, null, 9)
    reportListState(empty)
    reportListState(readOnly)
    reportListState(mutableEmpty)
    reportListState(mutable)
    reportListState(readOnly.subList(0, 0))
    reportListState(readOnly.subList(0, 3))
    reportListState(readOnly.subList(1, 2))
    reportListState(readOnly.subList(3, 3))
    mutableEmpty.add(99)
    reportListState(mutableEmpty)
    mutable.clear()
    reportListState(mutable)
}

private fun caseArrayListRendering() {
    println("[array_list_rendering]")
    println(arrayListOf<Any?>().toString())
    println(arrayListOf<Any?>("hello").toString())
    println(arrayListOf<Any?>(7, null, -9).toString())
    println(arrayListOf<Any?>("hello", null, "hello").toString())
    val mutable = arrayListOf<Any?>(4)
    val mutations: MutableList<Any?> = mutable
    mutations.add("hello")
    println(mutable.toString())
    mutations.clear()
    println(mutable.toString())
    println(arrayListOf<Any?>(arrayListOf("hello"), arrayListOf<String>()).toString())
}

fun main() {
    caseListEmptyAndSize()
    caseArrayListRendering()
}
