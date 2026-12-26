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

operator fun UByte.unaryMinus(): Int = 11
operator fun UShort.unaryMinus(): Int = 12
operator fun UInt.unaryMinus(): Int = 13
operator fun ULong.unaryMinus(): Int = 14
operator fun UByte.unaryPlus(): Int = 21
operator fun UShort.unaryPlus(): Int = 22
operator fun UInt.unaryPlus(): Int = 23
operator fun ULong.unaryPlus(): Int = 24

fun unaryOracleOperand(): UInt {
    println("operand")
    return 1u
}

fun unaryOracleUnsigned() {
    val ub: UByte = 1u
    val us: UShort = 1u
    val ui: UInt = 1u
    val ul: ULong = 1uL
    println(-ub)
    println(-us)
    println(-ui)
    println(-ul)
    println(-1u)
    println(-1uL)
    println(-unaryOracleOperand())
    println(+ub)
    println(+us)
    println(+ui)
    println(+ul)
    println(+1u)
    println(+1uL)
    println(-1)
    println(-1L)
    println(-1.5f)
    println(-1.5)
    println(0u - 1u)
    println(0uL - 1uL)
}

data class UnaryOracleVector(val x: Int) { operator fun unaryMinus() = UnaryOracleVector(-x) }
class UnaryOracleAction
operator fun UnaryOracleAction.not() { print("U") }
class UnaryOracleToken(val number: Int)
inline operator fun UnaryOracleToken.unaryMinus(): Int { print("I"); return -this.number }
fun unaryOracleToken(): UnaryOracleToken { print("T"); return UnaryOracleToken(3) }
private fun caseResolvedUnaryOperatorsPreserveUnsignedExtensionsAndControls() {
    unaryOracleUnsigned()
    println((-UnaryOracleVector(4)).x); println(UnaryOracleVector(4).unaryMinus().x)
    println(-unaryOracleToken()); println(unaryOracleToken().unaryMinus())
    !UnaryOracleAction(); println()
    println(1u.unaryMinus()); println(1u.unaryPlus())
    println(!false); println(-2147483648)
}

fun main() {
    println("[resolved_unary_operators_preserve_unsigned_extensions_and_controls]")
    caseResolvedUnaryOperatorsPreserveUnsignedExtensionsAndControls()
    println("[floor_division_shadowing]")
    caseFloorDivisionShadowing()
    println("[resolved_binary_operators]")
    caseResolvedBinaryOperators()
}
