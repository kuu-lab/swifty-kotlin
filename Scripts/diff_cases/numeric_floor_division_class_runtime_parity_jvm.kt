// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the original JVM class-file runtime lane.
// DIFF_JVM_RUNTIME_PARITY: class

// Keep this in its own file: the sibling floorDiv suite has a private
// overload that must not be in lexical scope here.

private fun Long.floorDiv(label: String): String = "$label:$this"

private class CustomFloorDiv {
    fun Long.floorDiv(value: Int): Int = value + 40
    fun run(): Int = 5L.floorDiv(3)
}

private var operandOrder = ""
private fun leftOperand(): Long { operandOrder += "L"; print("L"); return -7L }
private fun rightOperand(): Int { operandOrder += "R"; print("R"); return 3 }

private fun caseFloorDivision() {
    val observed = mutableListOf<String>()
    fun observe(value: Any?) {
        observed.add(value.toString())
        println(value)
    }
    val negative = -7L
    val three = 3
    val negativeThree = -3L
    val seven = 7
    val five = 5L
    val longByInt: Long = negative.floorDiv(three)
    val intByLong: Long = seven.floorDiv(negativeThree)
    observe(longByInt)
    observe(intByLong)
    observe(negative.floorDiv(-3))
    observe(negative / three)
    observe(negative % three)
    observe(five.floorDiv("user"))
    observe(CustomFloorDiv().run())
    val intMinimum = Int.MIN_VALUE
    val longMinimum = Long.MIN_VALUE
    val negativeOne = -1
    observe(intMinimum.floorDiv(negativeOne))
    observe(longMinimum.floorDiv(negativeOne))
    try { observe(five.floorDiv(0)) } catch (e: ArithmeticException) { observe("zero divisor") }
    val byteValue: Byte = -7
    val shortValue: Short = -7
    val byteByInt: Int = byteValue.floorDiv(three)
    val shortByInt: Int = shortValue.floorDiv(three)
    observe(byteByInt)
    observe(shortByInt)
    observe(leftOperand().floorDiv(rightOperand()))
    check(operandOrder == "LR") { operandOrder }
    check(observed == listOf("-3", "-3", "2", "-2", "-1", "user:5", "43", "-2147483648", "-9223372036854775808", "zero divisor", "-3", "-3", "-3")) { observed.toString() }
}

fun main() {
    println("[floor_division]")
    caseFloorDivision()
}
