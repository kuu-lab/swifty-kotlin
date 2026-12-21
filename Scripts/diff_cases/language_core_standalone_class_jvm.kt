// DIFF_JVM
// DIFF_SKIP_NATIVE: Original JVM class-only launch must have no Kotlin runtime classpath.
// DIFF_JVM_RUNTIME_PARITY: standalone-class

private var standaloneOutput = ""
private fun observeCaseLine(message: Any?) {
    val text = message.toString()
    standaloneOutput += text + "\n"
    println(text)
}
private fun observeCaseFragment(message: Any?) {
    val text = message.toString()
    standaloneOutput += text
    print(text)
}
private fun observeCaseLine() = observeCaseLine("")

fun add(a: Int, b: Int): Int = a + b
fun add(a: Long, b: Long): Long = a + b
fun factorial(n: Int): Int = if (n <= 1) 1 else n * factorial(n - 1)
fun absolute(n: Int): Int {
    if (n < 0) { return -n } else { return n }
}
fun shadow(x: Int): Int { val x = x + 1; return x }
private fun caseVariablesFunctionsRecursionAndBranches() {
    val greeting: String = "M2"
    observeCaseLine(greeting)
    var count: Int = add(2, 3)
    count *= 2
    count -= 1
    count /= 3
    count %= 2
    observeCaseLine(count)
    observeCaseLine(add(4L, 5L))
    observeCaseLine(factorial(6))
    observeCaseLine(absolute(-7))
    observeCaseLine(shadow(2))
    val chosen = if (count == 1) { val x = 10; x + 2 } else { 99 }
    observeCaseLine(chosen)
    if (false) observeCaseLine("wrong")
    if (true) { val count = 100; observeCaseLine(count) }
    observeCaseLine(count)
}

fun twice(x: Double): Double = x * 2.0
private fun caseNumericTypesConversionsOverflowAndNaN() {
    var n = 2147483647
    n += 1
    observeCaseLine(n)
    observeCaseLine(-2147483648)
    observeCaseLine(-7 / 3)
    observeCaseLine(-7 % 3)
    observeCaseLine(9007199254740993L + 2L)
    observeCaseLine(1.5 + 2.25)
    observeCaseLine(1.5f * 2.0f)
    observeCaseLine(3L + 0.5)
    observeCaseLine(twice(2.25))
    observeCaseLine((-7.9).toInt())
    observeCaseLine(2147483648L.toInt())
    observeCaseLine(3.toLong() + 4L)
    observeCaseLine(2.5.toFloat())
    val nan = 0.0 / 0.0
    observeCaseLine(nan < 1.0)
    observeCaseLine(nan <= 1.0)
    observeCaseLine(nan > 1.0)
    observeCaseLine(nan >= 1.0)
    observeCaseLine(nan == nan)
    observeCaseLine(nan != nan)
    observeCaseLine(-0.0)
}

private fun caseLoopsBreakContinueAndRangeBoundaries() {
    var total = 0
    for (i in 1..5) {
        if (i == 2) continue
        total += i
    }
    observeCaseLine(total)
    for (i in 5 downTo 1) { if (i == 2) break; observeCaseFragment(i) }
    observeCaseLine()
    for (i in 0..<3) observeCaseFragment(i)
    observeCaseLine()
    for (i in 4..2) observeCaseLine("wrong")
    for (i in 2 downTo 4) observeCaseLine("wrong")
    for (i in 3..<3) observeCaseLine("wrong")
    var n = 0
    while (n < 5) { n++; if (n == 2) continue; if (n == 4) break; observeCaseFragment(n) }
    observeCaseLine()
    do { n--; observeCaseFragment(n) } while (n > 1)
    observeCaseLine()
    do { val local = 0; observeCaseFragment(local) } while (local > 0)
    observeCaseLine()
    for (i in 2147483646..2147483647) observeCaseLine(i)
    for (i in -2147483647 downTo -2147483648) observeCaseLine(i)
    for (i in 9223372036854775806L..9223372036854775807L) observeCaseLine(i)
    for (i in -9223372036854775807L downTo -9223372036854775807L) observeCaseLine(i)
}

fun pair(a: Int, b: Int): Int = a * 10 + b
fun observed(value: Boolean): Boolean { observeCaseLine("rhs"); return value }
private fun caseSnapshotsShortCircuitAndIncrementResults() {
    var x = 1
    observeCaseLine(pair(x, x++))
    observeCaseLine(x)
    observeCaseLine(++x)
    observeCaseLine(x++)
    observeCaseLine(x)
    observeCaseLine(false && observed(true))
    observeCaseLine(true || observed(false))
    observeCaseLine(true && observed(false))
    observeCaseLine(false || observed(true))
    observeCaseLine(!(1 < 2))
    val a = "same"
    val b = "same"
    observeCaseLine(a == b)
    observeCaseLine(a != "other")
}

fun main() {
    println("[variables_functions_recursion_and_branches]")
    standaloneOutput = ""
    caseVariablesFunctionsRecursionAndBranches()
    if (!standaloneOutput.equals("M2\n1\n9\n720\n7\n3\n12\n100\n1\n")) throw IllegalStateException("Unexpected variables_functions_recursion_and_branches output")
    println("[numeric_types_conversions_overflow_and_nan]")
    standaloneOutput = ""
    caseNumericTypesConversionsOverflowAndNaN()
    if (!standaloneOutput.equals("-2147483648\n-2147483648\n-2\n-1\n9007199254740995\n3.75\n3.0\n3.5\n4.5\n-7\n-2147483648\n7\n2.5\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\n-0.0\n")) throw IllegalStateException("Unexpected numeric_types_conversions_overflow_and_nan output")
    println("[loops_break_continue_and_range_boundaries]")
    standaloneOutput = ""
    caseLoopsBreakContinueAndRangeBoundaries()
    if (!standaloneOutput.equals("13\n543\n012\n13\n321\n0\n2147483646\n2147483647\n-2147483647\n-2147483648\n9223372036854775806\n9223372036854775807\n-9223372036854775807\n")) throw IllegalStateException("Unexpected loops_break_continue_and_range_boundaries output")
    println("[snapshots_short_circuit_and_increment_results]")
    standaloneOutput = ""
    caseSnapshotsShortCircuitAndIncrementResults()
    if (!standaloneOutput.equals("11\n2\n3\n3\n4\nfalse\ntrue\nrhs\nfalse\nrhs\ntrue\nfalse\ntrue\ntrue\n")) throw IllegalStateException("Unexpected snapshots_short_circuit_and_increment_results output")
}
