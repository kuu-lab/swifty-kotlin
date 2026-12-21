// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the original JVM class-file runtime lane.
// DIFF_JVM_RUNTIME_PARITY: class

// Keep this in its own file: the sibling floorDiv suite has a private
// overload that must not be in lexical scope here.

private fun Long.floorDiv(value: Int): Int = value + 100

private fun caseFloorDivisionShadowing() {
    val observed = mutableListOf<String>()
    fun observe(value: Any?) {
        observed.add(value.toString())
        println(value)
    }
    val number = 7L
    val integerDivisor = 3
    val longDivisor = -3L
    observe(number.floorDiv(integerDivisor))
    observe(number.floorDiv(value = integerDivisor))
    observe(number.floorDiv(longDivisor))
    observe(number / integerDivisor)
    check(observed == listOf("103", "103", "-3", "2")) { observed.toString() }
}

fun main() {
    println("[floor_division_shadowing]")
    caseFloorDivisionShadowing()
}
