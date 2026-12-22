// DIFF_JVM
// DIFF_SKIP_NATIVE: Preserve the Swift JVM class verifier and both runtime pairings.
// DIFF_JVM_RUNTIME_PARITY: class

fun Double.isInfinite(): Boolean = false
fun Float.isFinite(): Boolean = false
class Custom { fun isInfinite(): Boolean = true }
private fun caseFloatingPredicateShadowing() {
    val doublePredicate = Double.POSITIVE_INFINITY.isInfinite()
    check(doublePredicate == false)
    println(doublePredicate)
    val floatPredicate = 1.0f.isFinite()
    check(floatPredicate == false)
    println(floatPredicate)
    val memberPredicate = Custom().isInfinite()
    check(memberPredicate == true)
    println(memberPredicate)
    val value: Double? = Double.POSITIVE_INFINITY
    val nullablePredicate = value?.isInfinite()
    check(nullablePredicate == false)
    println(nullablePredicate)
}

fun main() {
    println("[floating_predicate_shadowing]")
    caseFloatingPredicateShadowing()
}
