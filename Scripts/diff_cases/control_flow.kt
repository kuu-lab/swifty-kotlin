private fun iterableloopdefault1F(xs: Iterable<Int>) {
    for (x in xs) {
        println(x)
    }
}

private fun caseIterableInterfaceForLoopIteration() {
    iterableloopdefault1F(listOf(0, 2, 4))
}

private fun iterableloopdefault2Pick(s: String, indices: Iterable<Int>): String {
    val sb = StringBuilder()
    for (i in indices) {
        sb.append(s[i])
    }
    return sb.toString()
}

private fun caseIterableInterfaceForLoopElementIsUnboxedPrimitive() {
    println(iterableloopdefault2Pick("abcdef", listOf(1, 3, 5)))
}

private fun iterableloopdefault3Sum(xs: Collection<Int>): Int {
    var total = 0
    for (x in xs) {
        total += x
    }
    return total
}

private fun caseCollectionInterfaceForLoopIteration() {
    println(iterableloopdefault3Sum(listOf(1, 2, 3)))
    println(iterableloopdefault3Sum(setOf(4, 5)))
}

private fun iterableloopdefault4F(xs: Iterable<Int>) {
    for (x in xs) {
        if (x == 2) continue
        if (x == 4) break
        println(x)
    }
}

private fun caseIterableInterfaceForLoopContinueAndBreak() {
    iterableloopdefault4F(listOf(1, 2, 3, 4, 5))
}

private class iterableloopdefault5Counter(val n: Int) : Iterable<Int> {
    override fun iterator(): Iterator<Int> = iterableloopdefault5CounterIterator(n)
}

private class iterableloopdefault5CounterIterator(val n: Int) : Iterator<Int> {
    var i = 0
    override fun hasNext(): Boolean = i < n
    override fun next(): Int {
        val v = i
        i = i + 1
        return v
    }
}

private fun caseSourceIterableClassForLoopIteration() {
    for (x in iterableloopdefault5Counter(3)) {
        println(x)
    }
}

private class iterableloopdefault6Pairs(val n: Int) : Iterable<Pair<Int, Int>> {
    override fun iterator(): Iterator<Pair<Int, Int>> = iterableloopdefault6PairsIterator(n)
}

private class iterableloopdefault6PairsIterator(val n: Int) : Iterator<Pair<Int, Int>> {
    var i = 0
    override fun hasNext(): Boolean = i < n
    override fun next(): Pair<Int, Int> {
        val v = i
        i = i + 1
        return Pair(v, v * 2)
    }
}

private fun caseSourceIterableClassForLoopDestructuring() {
    for ((a, b) in iterableloopdefault6Pairs(3)) {
        println("" + a + ":" + b)
    }
}

private fun iterableloopdefault7F(ps: Iterable<Pair<Int, String>>) {
    for ((a, b) in ps) {
        println("" + a + b)
    }
}

private fun caseIterableInterfaceForLoopDestructuring() {
    iterableloopdefault7F(listOf(Pair(1, "a"), Pair(2, "b")))
}

fun caseNonLocalReturnFinally(): String {
    val events = mutableListOf<String>()
    fun find(): String {
        listOf(1, 2, 3).forEach { value ->
            if (value == 2) {
                try {
                    return "hit:$value"
                } finally {
                    events += "finally:$value"
                }
            }
            events += "visit:$value"
        }
        return "miss"
    }

    val result = find()
    return "$result|${events.joinToString(",")}"
}

class MemberExtensionForLoopAllOperatorsIt {}
class MemberExtensionForLoopAllOperatorsC {}
class MemberExtensionForLoopAllOperatorsX {
    private var available = true
    operator fun MemberExtensionForLoopAllOperatorsIt.hasNext() = if (available) { available = false; true } else false
    operator fun MemberExtensionForLoopAllOperatorsIt.next() = 5
    operator fun MemberExtensionForLoopAllOperatorsC.iterator(): MemberExtensionForLoopAllOperatorsIt = MemberExtensionForLoopAllOperatorsIt()

    fun test() {
        for (i in MemberExtensionForLoopAllOperatorsC()) {
            memberExtensionForLoopAllOperatorsFoo(i)
        }
    }
}

fun memberExtensionForLoopAllOperatorsFoo(x: Int) { println(x) }

fun memberExtensionForLoopAllOperatorsBox(): String {
    MemberExtensionForLoopAllOperatorsX().test()
    return "OK"
}

private fun caseMemberExtensionForLoopAllOperators() { println(memberExtensionForLoopAllOperatorsBox()) }

class MemberExtensionForLoopNextIt {
    var hasNext = true
    operator fun hasNext() = if (hasNext) { hasNext = false; true } else false
}

class MemberExtensionForLoopNextC {
    operator fun iterator(): MemberExtensionForLoopNextIt = MemberExtensionForLoopNextIt()
}

class MemberExtensionForLoopNextX {
    operator fun MemberExtensionForLoopNextIt.next() = 5

    fun test() {
        for (i in MemberExtensionForLoopNextC()) {
            memberExtensionForLoopNextFoo(i)
        }
    }
}

fun memberExtensionForLoopNextFoo(x: Int) { println(x) }

fun memberExtensionForLoopNextBox(): String {
    MemberExtensionForLoopNextX().test()
    return "OK"
}

private fun caseMemberExtensionForLoopNext() { println(memberExtensionForLoopNextBox()) }

class MemberExtensionForLoopPriorityIt {}
class MemberExtensionForLoopPriorityC {
    operator fun iterator(): MemberExtensionForLoopPriorityIt = MemberExtensionForLoopPriorityIt()
}
class MemberExtensionForLoopPriorityOther
class MemberExtensionForLoopPriorityX {
    private var available = true

    operator fun MemberExtensionForLoopPriorityOther.iterator(): MemberExtensionForLoopPriorityIt = MemberExtensionForLoopPriorityIt()
    operator fun MemberExtensionForLoopPriorityC.iterator(): MemberExtensionForLoopPriorityIt = error("member extension must lose to C.iterator")
    operator fun MemberExtensionForLoopPriorityIt.hasNext() = if (available) { available = false; true } else false
    operator fun MemberExtensionForLoopPriorityIt.next() = 5

    fun testForIn() {
        for (value in MemberExtensionForLoopPriorityC()) println(value)
    }

    fun testExplicitCalls() {
        available = true
        val iterator = MemberExtensionForLoopPriorityOther().iterator()
        check(iterator.hasNext())
        check(iterator.next() == 5)
    }
}

private fun breakThroughTryFinally(): String {
    var log = "start"
    while (true) {
        try { log += ", try"; break }
        finally { log += ", finally" }
        log += ", after"
    }
    log += ", end"
    return log
}

private fun continueThroughTryFinally(): String {
    var log = "start"
    var remaining = 2
    while (remaining > 0) {
        try { log += ", try"; remaining -= 1; continue }
        finally { log += ", finally" }
        log += ", after"
    }
    log += ", end"
    return log
}

private fun caseBreakContinueFinallyOnce() {
    println(breakThroughTryFinally())
    println(continueThroughTryFinally())
}

private inline fun invokeBlock(block: () -> Unit) { block() }

private fun breakFromInline(): Int {
    var count = 0
    outer@ while (count < 1) {
        invokeBlock { count += 1; break@outer }
        count += 100
    }
    return count
}

private fun continueFromNestedInline(): Int {
    var count = 0
    outer@ while (count < 3) {
        invokeBlock { invokeBlock { count += 1; continue@outer } }
        count += 100
    }
    return count
}

private fun continueThroughFinally(): Int {
    var iteration = 0
    var count = 0
    outer@ while (iteration < 2) {
        invokeBlock {
            try {
                iteration += 1
                count += 1
                continue@outer
            } finally {
                count += 100
            }
        }
        count += 1000
    }
    return count
}

private fun breakThroughFinally(): Int {
    var count = 0
    outer@ while (count < 1) {
        invokeBlock {
            try {
                count += 1
                break@outer
            } finally {
                count += 100
            }
        }
        count += 1000
    }
    return count
}

private fun nestedFinally(): Int {
    var count = 0
    outer@ for (outerIteration in 0..1) {
        invokeBlock {
            try {
                count += 1
                for (innerIteration in 0..1) {
                    invokeBlock {
                        try {
                            count += 10
                            continue
                        } finally {
                            count += 1000
                        }
                    }
                }
                continue@outer
            } finally {
                count += 10000
            }
        }
    }
    return count
}

private fun caseInlineLambdaBreakContinue() {
    println(breakFromInline())
    println(continueFromNestedInline())
    println(continueThroughFinally())
    println(breakThroughFinally())
    println(nestedFinally())
}

private inline fun run2(block: () -> Unit) = block()

private fun caseInlineLambdaContinueCalleeLabels() {
    for (i in 1..3) { run2 { if (i == 2) break } }
    println("done")
    var s = 0
    for (i in 1..3) { run2 { if (i == 2) continue }; s += i }
    println(s)
    outer@ for (i in 1..3) {
        for (j in 1..3) { run2 { if (j == 2) break@outer } }
        println("unreachable")
    }
    println("end")
}

private inline fun invokeNestedInlineBlock(block: () -> Unit) { block() }

private fun countNestedInlineContinues(): Int {
    var count = 0
    for (o in 0..1) {
        invokeNestedInlineBlock {
            for (i in 0..1) {
                invokeNestedInlineBlock { count += 10; continue }
            }
        }
    }
    return count
}

private fun caseNestedInlineLoopLabels() { println(countNestedInlineContinues()) }

private fun caseMemberExtensionForLoopPriority() {
    val x = MemberExtensionForLoopPriorityX()
    x.testForIn()
    x.testExplicitCalls()
    println("OK")
}

operator fun ClosedRange<Double>.iterator() = object : Iterator<Double> {
    private var cur = start
    override fun hasNext() = cur <= endInclusive
    override fun next(): Double { val n = cur; cur += 0.1; return n }
}


private fun caseDeepRecursiveFunctionBasics() {
    println("[deep_recursive_function_basics]")
    val sumTo = DeepRecursiveFunction<Int, Int> {
        if (it <= 0) 0 else it + callRecursive(it - 1)
    }
    val factorial = DeepRecursiveFunction<Int, Int> { n ->
        if (n <= 1) 1 else n * callRecursive(n - 1)
    }
    val step = 3
    val countDown = DeepRecursiveFunction<Int, Int> { n ->
        if (n <= 0) 0 else callRecursive(n - step) + 1
    }
    println(sumTo(10))
    println(factorial(5))
    println(countDown(9))
}

private fun caseDeepRecursiveTrampolineException() {
    println("[deep_recursive_trampoline_exception]")
    val boom = DeepRecursiveFunction<Int, Int> { throw RuntimeException("boom") }
    try {
        boom(0)
    } catch (e: RuntimeException) {
        println("caught")
    }

    val deepBoom = DeepRecursiveFunction<Int, Int> { n ->
        if (n <= 0) throw RuntimeException("deep") else callRecursive(n - 1) + 1
    }
    try {
        deepBoom(64)
    } catch (e: RuntimeException) {
        println("deep-caught")
    }

    val identity = DeepRecursiveFunction<Int, Int> { it }
    val hop = DeepRecursiveFunction<Int, Int> { n ->
        if (n <= 0) 0 else identity.callRecursive(n - 1) + 1
    }
    println(hop(8))
}

private fun caseDeepRecursiveTrampolineSum() {
    println("[deep_recursive_trampoline_sum]")
    val sumTo = DeepRecursiveFunction<Int, Int> {
        if (it <= 0) 0 else it + callRecursive(it - 1)
    }
    println(sumTo(20_000))
}
private fun caseClosedRangeDoubleIteratorForIn() {
    var sum = 0.0
    for (value in 0.0..1.0) sum += value
    println(sum)
}

class Values(val value: String)
operator fun Values.iterator(): Iterator<String> = object : Iterator<String> {
    var count = 0
    override fun hasNext(): Boolean = count < 2
    override fun next(): String { count++; return value }
}

abstract class FList<T> {
    abstract val head: T
    abstract val tail: FList<T>
    abstract val empty: Boolean

    companion object {
        val emptyFList = object : FList<Any>() {
            override val head: Any get() = throw UnsupportedOperationException()
            override val tail: FList<Any> get() = this
            override val empty: Boolean get() = true
        }
    }

    operator fun plus(head: T): FList<T> = object : FList<T>() {
        override val head: T get() = head
        override val empty: Boolean get() = false
        override val tail: FList<T> get() = this@FList
    }
}

@Suppress("UNCHECKED_CAST")
fun <T> emptyFList(): FList<T> = FList.emptyFList as FList<T>

fun <T> FList<T>.reverse(where: FList<T> = emptyFList<T>()): FList<T> =
    if (empty) where else tail.reverse(where + head)

operator fun <T> FList<T>.iterator(): Iterator<T> = object : Iterator<T> {
    private var current: FList<T> = this@iterator
    override fun next(): T {
        val result = current.head
        current = current.tail
        return result
    }
    override fun hasNext(): Boolean = !current.empty
}

private fun caseTopLevelExtensionForLoop() {
    var simple = ""
    for (value in Values("Z")) simple += value
    println(simple)

    var result = ""
    for (value in (emptyFList<String>() + "O" + "K").reverse()) result += value
    println(result)
}

private fun caseMigratedCompilesSynchronizedBlocks() {
    val lock = object {}
    var counter = 0
    val result = synchronized(lock) {
        counter += 1
        val nested = synchronized(lock) { counter + 40 }
        nested + 1
    }
    println(result)
    println(counter)
}

fun fail(): Int {
    throw IllegalStateException("boom")
}

private fun caseMigratedPropagatesThrowFromSynchronizedBlock() {
    val lock = object {}
    try {
        synchronized(lock) { fail() }
        println("unreachable")
    } catch (e: Throwable) {
        println(e.message ?: "missing")
    }
}

fun caseBreakContinueEvaluation(): String {
    val values = mutableListOf<Int>()
    for (value in 1..6) {
        if (value == 2) continue
        if (value == 5) break
        values += value * value
    }
    return values.joinToString(",")
}

private fun skipOrRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalOrShortCircuitTrue(): String {
    val result = true || skipOrRhs()
    return "result=$result"
}

private fun skipAndRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalAndShortCircuitFalse(): String {
    val result = false && skipAndRhs()
    return "result=$result"
}

private fun evaluateOrRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return true
}

private fun caseLogicalOrEvaluatesRhsWhenNeeded() {
    val result = false || evaluateOrRhs()
    println("result=$result")
}

private fun evaluateAndRhs(): Boolean {
    println("SIDE EFFECT EVALUATED")
    return false
}

private fun caseLogicalAndEvaluatesRhsWhenNeeded() {
    val result = true && evaluateAndRhs()
    println("result=$result")
}

private fun caseLogicalOrAvoidsListLastCrash(): String {
    val stack = mutableListOf<String>()
    val result = stack.isEmpty() || stack.last() == ".."
    return "result=$result"
}

private fun caseLogicalAndAvoidsStringIndexCrash(): String {
    val s = "a"
    val result = s.length >= 2 && s[1] == ':'
    return "result=$result"
}

private fun caseChainedLogicalAndShortCircuit() {
    fun t(tag: String): Boolean { println("eval $tag"); return true }
    fun f(tag: String): Boolean { println("eval $tag"); return false }

    val result = t("a") && f("b") && t("c")
    println("result=$result")
}

private fun caseChainedLogicalOrShortCircuit() {
    fun t(tag: String): Boolean { println("eval $tag"); return true }
    fun f(tag: String): Boolean { println("eval $tag"); return false }

    val result = f("a") || t("b") || t("c")
    println("result=$result")
}

private fun caseLogicalAndInIfConditionSmartCast(): String {
    val s: String? = null
    if (s != null && s.length > 0) {
        return "non-empty"
    } else {
        return "null-or-empty"
    }
}

private var comparisonSideEffectResult = "fail"
private fun recordNullComparisonSideEffect(): Int {
    comparisonSideEffectResult = "OK"
    return 42
}

private fun caseNonNullableCallNullComparisonSideEffects(): String {
    if (recordNullComparisonSideEffect() == null) { }
    return comparisonSideEffectResult
}

private var argumentEvaluations = 0

private fun nextFloatForSafeNullablePrimitiveArithmetic(): Float {
    argumentEvaluations += 1
    return 1f
}

private fun caseSafeNullablePrimitiveArithmetic() {
    val f: Float? = 1.5f
    val noFloat: Float? = null
    val d: Double? = -3.5
    val noDouble: Double? = null
    val c: Char? = 'B'
    val noChar: Char? = null

    println(f?.plus(1f))
    println(f?.minus(1f))
    println(f?.times(2f))
    println(f?.div(2f))
    println(f?.rem(1f))
    println(f?.mod(1f))
    println(d?.plus(2.0))
    println(d?.minus(2.0))
    println(d?.times(2.0))
    println(d?.div(2.0))
    println(d?.rem(2.0))
    println(d?.mod(2.0))
    println(c?.plus(2))
    println(c?.minus(1))

    println(noFloat?.plus(1f))
    println(noFloat?.minus(1f))
    println(noFloat?.times(2f))
    println(noFloat?.div(2f))
    println(noFloat?.rem(1f))
    println(noFloat?.mod(1f))
    println(noDouble?.plus(2.0))
    println(noDouble?.minus(2.0))
    println(noDouble?.times(2.0))
    println(noDouble?.div(2.0))
    println(noDouble?.rem(2.0))
    println(noDouble?.mod(2.0))
    println(noChar?.plus(2))
    println(noChar?.minus(1))
    println(noFloat?.plus(nextFloatForSafeNullablePrimitiveArithmetic()))
    println(argumentEvaluations)
}

private fun inputWhenTypedSubject(): Int? = 7
private fun caseWhenTypedSubjects() {
    println(when (val missing: Int? = null) {
        null -> "literal"
        else -> "other"
    })
    println(when (val value: Int? = inputWhenTypedSubject()) {
        null -> 0
        else -> value + 1
    })
    println(when (val value: Long = 42) { else -> value })
    println(when (val value: Any = 42L) {
        is Long -> value + 1L
        else -> 0L
    })
    println(when (val value: Long? = Long.MIN_VALUE) {
        null -> "null"
        else -> "present"
    })
    println(when (val action: (Int) -> Int = { it + 1 }) {
        is (Int) -> Int -> action(2)
        else -> 0
    })
    println(when (val value: Long = 42) {
        in 40L..45L -> value
        else -> 0L
    })
}

fun main() {
    println("[typed_when_subjects]")
    caseWhenTypedSubjects()
    println("[list_for_each_non_local_return_with_default_stdlib]")
    caseListForEachNonLocalReturnWithDefaultStdlib()
    println("[member_extension_for_loop_all_operators]")
    caseMemberExtensionForLoopAllOperators()
    println("[member_extension_for_loop_next]")
    caseMemberExtensionForLoopNext()
    println("[migrated_compiles_synchronized_blocks]")
    caseMigratedCompilesSynchronizedBlocks()
    println("[migrated_propagates_throw_from_synchronized_block]")
    caseMigratedPropagatesThrowFromSynchronizedBlock()
    println("[member_extension_for_loop_priority]")
    caseMemberExtensionForLoopPriority()
    caseDeepRecursiveFunctionBasics()
    caseDeepRecursiveTrampolineException()
    caseDeepRecursiveTrampolineSum()
    println("[closed_range_double_iterator_for_in]")
    caseClosedRangeDoubleIteratorForIn()
    println("[break_continue_finally_once]")
    caseBreakContinueFinallyOnce()
    println("[inline_lambda_break_continue]")
    caseInlineLambdaBreakContinue()
    println("[inline_lambda_continue_callee_labels]")
    caseInlineLambdaContinueCalleeLabels()
    println("[nested_inline_loop_labels]")
    caseNestedInlineLoopLabels()
    println("[top_level_extension_for_loop]")
    caseTopLevelExtensionForLoop()
    println("[nonlocal_return_finally] ${caseNonLocalReturnFinally()}")
    println("[iterable_interface_for_loop_iteration]")
    caseIterableInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_element_is_unboxed_primitive]")
    caseIterableInterfaceForLoopElementIsUnboxedPrimitive()
    println("[collection_interface_for_loop_iteration]")
    caseCollectionInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_continue_and_break]")
    caseIterableInterfaceForLoopContinueAndBreak()
    println("[source_iterable_class_for_loop_iteration]")
    caseSourceIterableClassForLoopIteration()
    println("[source_iterable_class_for_loop_destructuring]")
    caseSourceIterableClassForLoopDestructuring()
    println("[iterable_interface_for_loop_destructuring]")
    caseIterableInterfaceForLoopDestructuring()
    println("[break_continue] ${caseBreakContinueEvaluation()}")
    println("[logical_or_short_circuit_true] ${caseLogicalOrShortCircuitTrue()}")
    println("[logical_and_short_circuit_false] ${caseLogicalAndShortCircuitFalse()}")
    println("[logical_or_evaluates_rhs_when_needed]")
    caseLogicalOrEvaluatesRhsWhenNeeded()
    println("[logical_and_evaluates_rhs_when_needed]")
    caseLogicalAndEvaluatesRhsWhenNeeded()
    println("[logical_or_avoids_list_last_crash] ${caseLogicalOrAvoidsListLastCrash()}")
    println("[logical_and_avoids_string_index_crash] ${caseLogicalAndAvoidsStringIndexCrash()}")
    println("[chained_logical_and_short_circuit]")
    caseChainedLogicalAndShortCircuit()
    println("[chained_logical_or_short_circuit]")
    caseChainedLogicalOrShortCircuit()
    println("[logical_and_in_if_condition_smart_cast] ${caseLogicalAndInIfConditionSmartCast()}")
    println("[non_nullable_call_null_comparison_side_effects] ${caseNonNullableCallNullComparisonSideEffects()}")
    println("[safe_nullable_primitive_arithmetic]")
    caseSafeNullablePrimitiveArithmetic()
}

private fun nonLocalForEachSearch(values: List<Int>): Int {
    values.forEach {
        if (it > 1) return it
    }
    return -1
}

private fun nonLocalFilteredForEachSearch(values: List<Int>): Int {
    values.filter { it > 0 }.forEach {
        if (it > 1) return it
    }
    return -1
}

private fun caseListForEachNonLocalReturnWithDefaultStdlib() {
    println(nonLocalForEachSearch(listOf(1, 2, 3)))
    println(nonLocalFilteredForEachSearch(listOf(1, 2, 3)))
}
