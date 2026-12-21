// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the Swift JVM class verifier and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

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
private fun caseFloatingPredicateGenericBounds() {
    checkResult(doubleValue(Double.NEGATIVE_INFINITY), true)
    checkResult(floatValue(Float.MIN_VALUE), true)
}

fun main() {
    println("[contextual_integer_overflow]")
    caseContextualIntegerOverflow()
    println("[floating_predicate_boundaries]")
    caseFloatingPredicateBoundaries()
    println("[floating_predicate_generic_bounds]")
    caseFloatingPredicateGenericBounds()
}
