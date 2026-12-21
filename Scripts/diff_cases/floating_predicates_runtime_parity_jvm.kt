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
    println("[floating_predicate_boundaries]")
    caseFloatingPredicateBoundaries()
    println("[floating_predicate_generic_bounds]")
    caseFloatingPredicateGenericBounds()
}
