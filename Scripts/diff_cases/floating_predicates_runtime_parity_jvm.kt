// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the Swift JVM class verifier and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow

private enum class Classification(val nan: Boolean, val infinite: Boolean, val finite: Boolean) {
    NAN(true, false, false),
    INFINITE(false, true, false),
    FINITE(false, false, true)
}

private fun checkPredicates(nan: Boolean, infinite: Boolean, finite: Boolean, expected: Classification) {
    check(nan == expected.nan && infinite == expected.infinite && finite == expected.finite)
    println(nan)
    println(infinite)
    println(finite)
}

private fun doubles(value: Double, expected: Classification) =
    checkPredicates(value.isNaN(), value.isInfinite(), value.isFinite(), expected)

private fun floats(value: Float, expected: Classification) =
    checkPredicates(value.isNaN(), value.isInfinite(), value.isFinite(), expected)

private fun <T> checkResult(actual: T, expected: T) {
    check(actual == expected)
    println(actual)
}

var reads = 0
fun source(present: Boolean): Double? { reads++; return if (present) Double.POSITIVE_INFINITY else null }
fun floatSource(present: Boolean): Float? { reads++; return if (present) Float.NaN else null }
private val outputNumericBoundary = mutableListOf<String>()

private fun observeNumericBoundary(value: Any?) {
    val text = value.toString()
    outputNumericBoundary.add(text)
    println(text)
}

private fun checkNumericBoundary(vararg expected: String) {
    check(outputNumericBoundary == expected.toList())
}


fun contextualIntegerOverflow(): Long = 2147483647 + 1
private fun caseContextualIntegerOverflow() {
    outputNumericBoundary.clear()
    val sum: Long = 2147483647 + 1
    val product: Long = 100000 * 100000
    observeNumericBoundary(sum)
    observeNumericBoundary(contextualIntegerOverflow())
    observeNumericBoundary(product)
    observeNumericBoundary(2147483647L + 1L)
    observeNumericBoundary(Long.MAX_VALUE + 1L)
    observeNumericBoundary(Long.MIN_VALUE - 1L)
    observeNumericBoundary('a' - 'b')
    observeNumericBoundary('a' + 2)
    observeNumericBoundary('a' - 2)
    observeNumericBoundary(2 + 3)
    observeNumericBoundary(7.5 / 2.5)
    checkNumericBoundary(
        "-2147483648", "-2147483648", "1410065408", "2147483648",
        "-9223372036854775808", "9223372036854775807", "-1", "c",
        "_", "5", "3.0"
    )
}

private fun caseFloatingPredicateBoundaries() {
    doubles(Double.NaN, Classification.NAN)
    doubles(Double.POSITIVE_INFINITY, Classification.INFINITE)
    doubles(Double.NEGATIVE_INFINITY, Classification.INFINITE)
    doubles(0.0, Classification.FINITE)
    doubles(-0.0, Classification.FINITE)
    doubles(Double.MAX_VALUE, Classification.FINITE)
    doubles(Double.MIN_VALUE, Classification.FINITE)
    floats(Float.NaN, Classification.NAN)
    floats(Float.POSITIVE_INFINITY, Classification.INFINITE)
    floats(Float.NEGATIVE_INFINITY, Classification.INFINITE)
    floats(0.0f, Classification.FINITE)
    floats(-0.0f, Classification.FINITE)
    floats(Float.MAX_VALUE, Classification.FINITE)
    floats(Float.MIN_VALUE, Classification.FINITE)
    checkResult(source(true)?.isInfinite(), true)
    checkResult(source(false)?.isInfinite(), null)
    checkResult(source(true)?.isFinite(), false)
    checkResult(source(false)?.isFinite(), null)
    checkResult(floatSource(true)?.isNaN(), true)
    checkResult(floatSource(false)?.isNaN(), null)
    checkResult(reads, 6)
}

fun <T : Double> doubleValue(value: T): Boolean = value.isInfinite()
fun <T : Float> floatValue(value: T): Boolean = value.isFinite()
private val outputComparableOperatorsUseSignedCompareToResults = StringBuilder()

private fun observeComparableOperatorsUseSignedCompareToResults(value: Any?) {
    val text = value.toString()
    outputComparableOperatorsUseSignedCompareToResults.append(text).append('\n')
    println(text)
}

private fun observeComparableOperatorsUseSignedCompareToResultsFragment(value: Any?) {
    val text = value.toString()
    outputComparableOperatorsUseSignedCompareToResults.append(text)
    print(text)
}

class Rank(val n: Int): Comparable<Rank> {
    override fun compareTo(other: Rank): Int = (n - other.n) * 11
}
class Direct(val n: Int) {
    operator fun compareTo(other: Direct): Int = (n - other.n) * 13
}
class Extension(val n: Int)
operator inline fun Extension.compareTo(other: Extension): Int = (n - other.n) * 17
fun <T: Comparable<T>> compare(a: T, b: T) {
    observeComparableOperatorsUseSignedCompareToResults(a < b); observeComparableOperatorsUseSignedCompareToResults(a <= b); observeComparableOperatorsUseSignedCompareToResults(a > b); observeComparableOperatorsUseSignedCompareToResults(a >= b)
}
fun signedComparisonLeft(): Rank { observeComparableOperatorsUseSignedCompareToResultsFragment("L"); return Rank(1) }
fun signedComparisonRight(): Rank { observeComparableOperatorsUseSignedCompareToResultsFragment("R"); return Rank(2) }
private fun caseComparableOperatorsUseSignedCompareToResults() {
    compare(1, 2); compare("b", "a"); compare(Rank(3), Rank(3))
    observeComparableOperatorsUseSignedCompareToResults(Direct(1) < Direct(2)); observeComparableOperatorsUseSignedCompareToResults(Extension(2) > Extension(1))
    observeComparableOperatorsUseSignedCompareToResults(signedComparisonLeft() < signedComparisonRight())
    observeComparableOperatorsUseSignedCompareToResults(1 < 2); observeComparableOperatorsUseSignedCompareToResults("b" > "a")
    val nan = 0.0 / 0.0
    observeComparableOperatorsUseSignedCompareToResults(nan < 1.0); observeComparableOperatorsUseSignedCompareToResults(nan >= 1.0); observeComparableOperatorsUseSignedCompareToResults(nan != nan)
}

private val outputOwnStdlibMathPowers = StringBuilder()

private fun observeOwnStdlibMathPowers(value: Any?) {
    val text = value.toString()
    outputOwnStdlibMathPowers.append(text).append('\n')
    println(text)
}

private fun caseOwnStdlibMathPowers() {
    observeOwnStdlibMathPowers(2.0.pow(3.0)); observeOwnStdlibMathPowers(2.0.pow(-3))
    observeOwnStdlibMathPowers(4.0f.pow(0.5f)); observeOwnStdlibMathPowers(2.0f.pow(-2))
    observeOwnStdlibMathPowers((-2.0).pow(3)); observeOwnStdlibMathPowers((-2.0f).pow(3))
    val invalid = (-2.0).pow(0.5)
    observeOwnStdlibMathPowers(invalid != invalid)
    observeOwnStdlibMathPowers(1.0 / (-0.0).pow(3)); observeOwnStdlibMathPowers(1.0f / (-0.0f).pow(3))
    observeOwnStdlibMathPowers(0.0.pow(0)); observeOwnStdlibMathPowers(1.0.pow(2147483647))
}

private val outputOwnStdlibMathMinMax = StringBuilder()

private fun observeOwnStdlibMathMinMax(value: Any?) {
    val text = value.toString()
    outputOwnStdlibMathMinMax.append(text).append('\n')
    println(text)
}

private fun caseOwnStdlibMathMinMax() {
    observeOwnStdlibMathMinMax(min(7, 3))
    observeOwnStdlibMathMinMax(max(7, 3))
    observeOwnStdlibMathMinMax(min(-9223372036854775807L, 7L))
    observeOwnStdlibMathMinMax(max(-9223372036854775807L, 7L))
    observeOwnStdlibMathMinMax(min(2.5, 1.25))
    observeOwnStdlibMathMinMax(max(2.5f, 1.25f))
    val minNaN = min((0.0 / 0.0), 1.0)
    val maxNaN = max(1.0, (0.0 / 0.0))
    observeOwnStdlibMathMinMax(minNaN != minNaN)
    observeOwnStdlibMathMinMax(maxNaN != maxNaN)
    observeOwnStdlibMathMinMax(1.0 / min(-0.0, 0.0))
    observeOwnStdlibMathMinMax(1.0 / max(-0.0, 0.0))
    val floatNaN = min((0.0f / 0.0f), 1.0f)
    observeOwnStdlibMathMinMax(floatNaN != floatNaN)
    observeOwnStdlibMathMinMax(1.0f / max(-0.0f, 0.0f))
}

private val outputOwnStdlibNaNPredicates = StringBuilder()

private fun observeOwnStdlibNaNPredicates(value: Any?) {
    val text = value.toString()
    outputOwnStdlibNaNPredicates.append(text).append('\n')
    println(text)
}

private fun caseOwnStdlibNaNPredicates() {
    observeOwnStdlibNaNPredicates((0.0 / 0.0).isNaN())
    observeOwnStdlibNaNPredicates((0.0f / 0.0f).isNaN())
    observeOwnStdlibNaNPredicates((1.0 / 0.0).isNaN())
    observeOwnStdlibNaNPredicates((-1.0f / 0.0f).isNaN())
    observeOwnStdlibNaNPredicates(0.0.isNaN())
    observeOwnStdlibNaNPredicates((-0.0f).isNaN())
    observeOwnStdlibNaNPredicates(Double.NaN.isNaN())
    observeOwnStdlibNaNPredicates(Float.Companion.NaN.isNaN())
    observeOwnStdlibNaNPredicates(Double.POSITIVE_INFINITY)
    observeOwnStdlibNaNPredicates(Float.NEGATIVE_INFINITY)
    observeOwnStdlibNaNPredicates(Double.MIN_VALUE > 0.0)
    observeOwnStdlibNaNPredicates(Float.MIN_VALUE > 0.0f)
    observeOwnStdlibNaNPredicates(Double.MAX_VALUE > Double.MIN_VALUE)
    observeOwnStdlibNaNPredicates(Float.MAX_VALUE > Float.MIN_VALUE)
    observeOwnStdlibNaNPredicates(Double.SIZE_BITS)
    observeOwnStdlibNaNPredicates(Float.SIZE_BYTES)
}

private fun caseFloatingPredicateGenericBounds() {
    checkResult(doubleValue(Double.NEGATIVE_INFINITY), true)
    checkResult(floatValue(Float.MIN_VALUE), true)
}

private fun clampFloatBounds(value: Float, low: Float, high: Float): Float =
    value.coerceIn(minimumValue = low, maximumValue = high)
private fun Float.coerceIn(label: String): String = "$label:$this"
private fun caseFloatCoercion() {
    println(clampFloatBounds(-3f, -2f, 2f))
    println(clampFloatBounds(3f, -2f, 2f))
    println(clampFloatBounds(Float.NaN, -2f, 2f).isNaN())
    println(clampFloatBounds(-0.0f, 0.0f, 3f).toRawBits())
    println(clampFloatBounds(1.0f, Float.NaN, 3f))
    println(clampFloatBounds(2f, Float.NEGATIVE_INFINITY, Float.POSITIVE_INFINITY))
    try { println(clampFloatBounds(1f, 3f, 2f)) } catch (_: IllegalArgumentException) { println("primitive inverted") }
    println(3f.coerceIn(label = "lexical"))
}

fun main() {
    println("[contextual_integer_overflow]")
    caseContextualIntegerOverflow()
    println("[floating_predicate_boundaries]")
    caseFloatingPredicateBoundaries()
    println("[comparable_operators_use_signed_compare_to_results]")
    outputComparableOperatorsUseSignedCompareToResults.setLength(0)
    caseComparableOperatorsUseSignedCompareToResults()
    check(outputComparableOperatorsUseSignedCompareToResults.toString() == listOf(
        "true", "true", "false", "false", "false",
        "false", "true", "true", "false", "true",
        "false", "true", "true", "true", "LRtrue",
        "true", "true", "false", "false", "true"
    ).joinToString("\n", postfix = "\n"))
    println("[own_stdlib_math_powers]")
    outputOwnStdlibMathPowers.setLength(0)
    caseOwnStdlibMathPowers()
    check(outputOwnStdlibMathPowers.toString() == listOf(
        "8.0", "0.125", "2.0", "0.25", "-8.0",
        "-8.0", "true", "-Infinity", "-Infinity", "1.0",
        "1.0"
    ).joinToString("\n", postfix = "\n"))
    println("[own_stdlib_math_min_max]")
    outputOwnStdlibMathMinMax.setLength(0)
    caseOwnStdlibMathMinMax()
    check(outputOwnStdlibMathMinMax.toString() == listOf(
        "3", "7", "-9223372036854775807", "7", "1.25",
        "2.5", "true", "true", "-Infinity", "Infinity",
        "true", "Infinity"
    ).joinToString("\n", postfix = "\n"))
    println("[own_stdlib_na_npredicates]")
    outputOwnStdlibNaNPredicates.setLength(0)
    caseOwnStdlibNaNPredicates()
    check(outputOwnStdlibNaNPredicates.toString() == listOf(
        "true", "true", "false", "false", "false",
        "false", "true", "true", "Infinity", "-Infinity",
        "true", "true", "true", "true", "64",
        "4"
    ).joinToString("\n", postfix = "\n"))
    println("[floating_predicate_generic_bounds]")
    caseFloatingPredicateGenericBounds()
    println("[float_bounds_coercion]")
    caseFloatCoercion()
}
