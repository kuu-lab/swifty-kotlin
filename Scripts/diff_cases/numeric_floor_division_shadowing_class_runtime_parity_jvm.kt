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

private val operatorOutput = StringBuilder()

private fun observeOperatorLine(value: Any?) {
    val text = value.toString()
    operatorOutput.append(text).append('\n')
    println(text)
}

private fun observeOperatorFragment(value: String) {
    operatorOutput.append(value)
    print(value)
}

operator fun Char.plus(other: Char): Int = this.code + other.code + 17
operator fun Char.times(other: Int): Int = this.code * other + 7
operator fun Char.div(other: Int): Int = this.code / other + 11
operator fun Char.rem(other: Int): Int = this.code % other + 13
operator fun Int.plus(other: Char): Int = this + other.code + 19
operator fun Char.plus(other: String): Int = this.code + other.length
class Action
operator fun Action.plus(other: Action) { observeOperatorFragment("U") }
data class Vec(val x: Int) { operator fun times(n: Int) = Vec(x * n) }
operator fun Int.times(v: Vec) = v * this
operator inline fun <reified T: Number> T.minus(other: T): T = this
inline fun <reified T: Number> subtract(a: T, b: T): T = a - b
fun left(): Char { observeOperatorFragment("L"); return 'a' }
fun right(): Int { observeOperatorFragment("R"); return 2 }
private fun caseResolvedBinaryOperators() {
    observeOperatorLine('a' + 'b')
    observeOperatorLine('a'.plus('b'))
    observeOperatorLine('a' * 2)
    observeOperatorLine('a'.times(2))
    observeOperatorLine('a' / 2)
    observeOperatorLine('a'.div(2))
    observeOperatorLine('a' % 2)
    observeOperatorLine('a'.rem(2))
    observeOperatorLine(2 + 'a')
    observeOperatorLine(2.plus('a'))
    observeOperatorLine('a' + "bc")
    observeOperatorLine('a'.plus("bc"))
    observeOperatorLine(3 * Vec(4))
    observeOperatorLine(3.times(Vec(4)))
    observeOperatorLine(subtract(3, 1))
    observeOperatorLine(subtract(3L, 1L))
    observeOperatorLine(left() * right())
    observeOperatorLine('a' + 2)
    observeOperatorLine('a' - 'b')
    observeOperatorLine(2 + 3)
    observeOperatorLine(7.5 / 2.5)
    Action() + Action()
    observeOperatorLine("")
    Action().plus(Action())
    observeOperatorLine("")
    check(operatorOutput.toString() == listOf(
        "212", "212", "201", "201", "59", "59",
        "14", "14", "118", "118", "99", "99",
        "Vec(x=12)", "Vec(x=12)", "3", "3", "LR201", "c",
        "-1", "5", "3.0", "U", "U"
    ).joinToString(separator = "\n", postfix = "\n"))
}

fun main() {
    println("[floor_division_shadowing]")
    caseFloorDivisionShadowing()
    println("[resolved_binary_operators]")
    caseResolvedBinaryOperators()
}
