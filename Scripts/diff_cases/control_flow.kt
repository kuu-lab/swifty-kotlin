// DIFF_EXPECT_STDERR_EMPTY
// KUU-2093: independently boxed Booleans share the JVM singleton cache.
private fun box(b: Boolean): Any = b
private fun nullableBox(b: Boolean?): Any? = b
private fun <T> genericBox(value: T): Any? = value

private fun caseBoxedBooleanSingletonIdentity() {
    println(box(true) === box(true))
    println(box(false) === box(false))
    println(box(true) === box(false))
    println(box(true) !== box(false))

    val nullableTrue: Boolean? = true
    val nullableFalse: Boolean? = false
    println(nullableBox(nullableTrue) === box(true))
    println(nullableBox(nullableFalse) === box(false))
    println(nullableBox(null) === null)
    println(nullableBox(null) === box(false))

    println(genericBox(true) === box(true))
    println(genericBox(false) === box(false))

    val values = listOf<Any>(true, false, true, false)
    println(values[0] === values[2])
    println(values[1] === values[3])
    println(values[0] === values[1])
    println(box(true) as Boolean)
    println(box(false) as Boolean)
}

// KUU-1314: non-null primitive identity uses value equality on Kotlin/JVM.
private fun compareDoubles(a: Double, b: Double) {
    println(a === b)
    println(a !== b)
}
private fun compareFloats(a: Float, b: Float) {
    println(a === b)
    println(a !== b)
}
private fun compareInts(a: Int, b: Int) {
    println(a === b)
    println(a !== b)
}
private fun compareNullableDoubles(a: Double?, b: Double?) {
    println(a === b)
    println(a !== b)
}
private fun compareAny(a: Any, b: Any) {
    println(a === b)
    println(a !== b)
}
private fun casePrimitiveAndBoxedIdentity() {
    println(0.0 === -0.0)
    println(-0.0 === -0.0)
    println(1.0 === 1.0)
    println(Double.NaN === Double.NaN)
    println(1000 === 1000)
    println(127 === 127)
    compareDoubles(0.0, -0.0)
    compareDoubles(Double.NaN, Double.NaN)
    compareDoubles(1.0, 1.0)
    compareDoubles(1.0, 2.0)
    compareFloats(0.0f, -0.0f)
    compareFloats(Float.NaN, Float.NaN)
    compareFloats(1.0f, 1.0f)
    compareFloats(1.0f, 2.0f)
    compareInts(1000, 1000)
    compareInts(127, 127)
    compareInts(127, 128)
    compareNullableDoubles(null, null)
    compareNullableDoubles(null, 0.0)
    compareNullableDoubles(1.0, 1.0)
    compareNullableDoubles(0.0, -0.0)
    compareAny(1.0, 1.0)
    val boxed: Double? = 1.0
    compareNullableDoubles(boxed, boxed)
    val erased: Any = 1.0
    compareAny(erased, erased)
}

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

class CountingIterator(private val limit: Int) : Iterator<Int> {
    var index = 0
    override fun hasNext(): Boolean = index < limit
    override fun next(): Int = index++
}

private fun caseDoWhileNestedBodies() {
    var k = 0
    var m = 0
    do {
        if (k < 9) while (k < 2) k++
    } while (++m < 3)
    while (k < 6) k++
    println("$k $m")

    run {
        do { for (i in 0 until 2) while (k < 8) k++ }
        while (++m < 5)
        do { if (k > 99) k++ else while (k < 10) k++ } while (++m < 7)
        do { inner@ while (k < 12) k++ } while (++m < 9)
        do { do k++ while (k < 14) }
        while (++m < 11)
        while (k < 20) k++
        println("$k $m")
    }
}

private class DoWhileInit {
    var count = 0

    init {
        do { count++ } while (count < 3)
        while (count < 5) { count++ }
        println(count)
    }
}

private fun caseEmptySemicolonLoopBodies() {
    val iterator = CountingIterator(5)
    for (x in iterator);
    println(iterator.index)

    var doWhileCount = 0
    do while (doWhileCount++ < 5);
    println(doWhileCount)

    do
    while (doWhileCount++ < 8)
    while (doWhileCount++ < 11)
        println(doWhileCount)
    println(doWhileCount)

    var bracedCount = 0
    do { bracedCount++ } while (bracedCount < 3)
    while (bracedCount < 5) { bracedCount++ }
    println(bracedCount)

    run {
        do {
            bracedCount++
        } while (bracedCount < 7)
        bracedCount++
        while (bracedCount < 10) bracedCount++
    }
    println(bracedCount)

    var nestedOuter = 0
    var nestedInner = 0
    do {
        do nestedInner++ while (nestedInner < 2)
    }
    while (++nestedOuter < 2)
    while (nestedInner < 6) nestedInner++
    println("$nestedOuter $nestedInner")

    run {
        do bracedCount++ while (bracedCount < 11)
        while (bracedCount < 13)
            bracedCount++
        println(bracedCount)
    }
    when (bracedCount) {
        13 -> {
            do bracedCount++ while (bracedCount < 15);
            // comment
            /* block comment */

            second@ while (bracedCount < 17) bracedCount++
        }
    }
    println(bracedCount)
    DoWhileInit()
    caseDoWhileNestedBodies()

    var whileCount = 0
    while (whileCount++ < 5);
    println(whileCount)
}

class CountingPairs : Iterable<Pair<Int, String>> {
    var iteratorCalls = 0
    var nextCalls = 0

    override fun iterator(): Iterator<Pair<Int, String>> {
        iteratorCalls += 1
        return CountingPairsIterator(this)
    }
}

class CountingPairsIterator(private val owner: CountingPairs) : Iterator<Pair<Int, String>> {
    private var index = 0

    override fun hasNext(): Boolean = index < 3
    override fun next(): Pair<Int, String> {
        owner.nextCalls += 1
        val pair = when (index) {
            0 -> Pair(2, "x")
            1 -> Pair(2, "x")
            else -> Pair(1, "y")
        }
        index += 1
        return pair
    }
}

private fun caseIterableUnzipUsesOneIterator() {
    val source = CountingPairs()
    val result = source.unzip()
    println(result)
    println("iterators=" + source.iteratorCalls + ", next=" + source.nextCalls)
    println("independent=" + (result.first !== result.second))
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

// KUU-2126: indexed array loops, primitive iterators, and existing text controls.
private fun <T> indexedArray(xs: Array<out T>): String {
    val result = StringBuilder()
    for ((i, x) in xs.withIndex()) result.append("$i:$x;")
    return result.toString()
}

private fun <T : CharSequence> indexedText(xs: T): String {
    val result = StringBuilder()
    for ((i, x) in xs.withIndex()) result.append("$i:$x;")
    return result.toString()
}

private fun caseWithIndexArrayAndText() {
    println(indexedArray(arrayOf("a", "b")))
    println(indexedArray(arrayOf<String?>(null, "x")))
    for ((i, xs) in arrayOf(intArrayOf(3), intArrayOf(4)).withIndex()) {
        println("nested=$i:${xs[0]}")
    }
    for ((i, x) in intArrayOf(10, 20).withIndex()) println("int=$i:$x")
    for ((i, x) in longArrayOf(30L, 40L).withIndex()) println("long=$i:$x")
    for ((i, x) in byteArrayOf(-128, 127).withIndex()) {
        val index: Int = i
        val value: Byte = x
        println("byte=$index:$value")
    }
    val shorts: Any = shortArrayOf(-32768, 32767)
    if (shorts is ShortArray) {
        for ((i, x) in shorts.withIndex()) {
            val value: Short = x
            println("short=$i:$value")
        }
    }

    val bytes = byteArrayOf(1, 2, 3)
    val indexed = bytes.withIndex()
    bytes[0] = 9
    for (entry in indexed) println("entry=${entry.index}:${entry.value}")
    for ((_, x) in indexed) print("$x;")
    println()
    for ((i, _) in indexed) print("$i;")
    println()
    var count = 0
    for ((_, _) in indexed) count++
    println("count=$count")
    for ((i, x) in byteArrayOf(1, 2, 3, 4).withIndex()) {
        if (i == 1) continue
        if (i == 3) break
        println("control=$i:$x")
    }
    for ((i, x) in ByteArray(0).withIndex()) println("unexpected=$i:$x")
    for ((i, x) in ShortArray(0).withIndex()) println("unexpected=$i:$x")

    val byteIterator: ByteIterator = byteArrayOf(-1).iterator()
    println(byteIterator.nextByte())
    println(byteIterator.hasNext())
    try { byteIterator.nextByte() } catch (e: NoSuchElementException) { println("byte exhausted") }
    val shortIterator: ShortIterator = shortArrayOf(-2).iterator()
    println(shortIterator.nextShort())
    println(shortIterator.hasNext())
    try { shortIterator.next() } catch (e: NoSuchElementException) { println("short exhausted") }
    val indexedIterator = byteArrayOf(7).withIndex().iterator()
    println(indexedIterator.next().value)
    try { indexedIterator.next() } catch (e: NoSuchElementException) { println("indexed exhausted") }

    println(indexedText("ab"))
    val text: CharSequence = "cd"
    println(indexedText(text))
    println(indexedText(""))
    val mutableText = StringBuilder("ef")
    for ((i, x) in mutableText.withIndex()) {
        println("text=$i:$x")
        mutableText.setLength(0)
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

private var repeatFactoryEvaluations = 0
private fun makeRepeatProbeAction(): (Int) -> Unit {
    repeatFactoryEvaluations += 1
    return { index -> println("unexpected callback:$index") }
}

private fun caseInlineLambdaBreakContinue() {
    repeatFactoryEvaluations = 0
    repeat(0, makeRepeatProbeAction())
    println("repeat_zero_factory=$repeatFactoryEvaluations")
    repeat(-1, makeRepeatProbeAction())
    println("repeat_negative_factory=$repeatFactoryEvaluations")
    var count = 0
    repeat(count, if (count == 0) { count = 2; makeRepeatProbeAction() } else makeRepeatProbeAction())
    println("repeat_count_snapshot=$repeatFactoryEvaluations:$count")
    var literal = 0
    repeat(3) { literal += it }
    println("repeat_literal_control=$literal")
    println(breakFromInline())
    println(continueFromNestedInline())
    println(continueThroughFinally())
    println(breakThroughFinally())
    println(nestedFinally())
    var namedRepeatTrace = 0
    repeat(action = { namedRepeatTrace = namedRepeatTrace * 10 + it }, times = if (true) { namedRepeatTrace = 1; 3 } else 0)
    println("repeat_reversed_named=$namedRepeatTrace")
    repeat(action = { namedRepeatTrace = -1 }, times = 0)
    println("repeat_reversed_zero=$namedRepeatTrace")
    repeat(times = 2, action = { namedRepeatTrace = namedRepeatTrace * 10 + it })
    println("repeat_named_control=$namedRepeatTrace")
}

private class RepeatHolder(val action: (Int) -> Unit) {
    fun run() = repeat(2, action)
}

private class RepeatSink {
    var total = 0
    fun take(index: Int) { total += index + 1; println("repeat_bound=$index") }
}

private fun repeatViaParameter(action: (Int) -> Unit) = repeat(2, action)
private fun repeatViaContravariant(action: (Any) -> Unit) = repeat(2, action)
private fun repeatViaUnwrapped(action: ((Int) -> Unit)?) { if (action != null) repeat(2, action) }

private fun caseRepeatFunctionValueActions() {
    repeatViaParameter { println("repeat_parameter=$it") }
    RepeatHolder { println("repeat_property=$it") }.run()
    repeat(2, makeRepeatProbeAction())
    repeatViaContravariant { println("repeat_contravariant=${it is Int}:$it") }
    repeatViaUnwrapped { println("repeat_unwrapped=$it") }
    var total = 0
    var offset = 10
    val captured: (Int) -> Unit = { total += it + offset }
    repeat(3, captured)
    println("repeat_captured=$total")
    try {
        repeatViaParameter { println("repeat_throw=$it"); throw IllegalStateException("stop") }
    } catch (e: IllegalStateException) {
        println("repeat_caught=${e.message}")
    }
    var calls = 0
    val failing: (Int) -> Unit = {
        calls += 1
        if (calls == 2) throw IllegalStateException("call=$calls")
        println("repeat_call=$calls")
    }
    try {
        repeat(4, failing)
    } catch (e: IllegalStateException) {
        println("repeat_capture_caught=${e.message}")
    }
    var action: (Int) -> Unit = {}
    val replacement: (Int) -> Unit = { println("repeat_replacement=$it") }
    action = { println("repeat_original=$it"); action = replacement }
    repeat(3, action)
    repeat(1, action)
    val sink = RepeatSink()
    repeat(3, sink::take)
    println("repeat_bound_total=${sink.total}")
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

private inline fun inlineReturnFixtureUse(block: () -> Int): Int = block()
private fun inlineReturnFixtureChoose(flag: Boolean): Int {
    return inlineReturnFixtureUse chooser@{
        var localResult = 0
        if (flag) {
            localResult = 11
            return@chooser localResult
        } else {
            localResult = 12
        }
        if (localResult == 12) return@chooser 13
        localResult
    }
}
private fun inlineReturnFixtureEscape(flag: Boolean): Int {
    return inlineReturnFixtureUse {
        if (flag) return 71
        72
    }
}
private fun caseInlineLocalAndNonlocalReturn() {
    println(inlineReturnFixtureChoose(true))
    println(inlineReturnFixtureChoose(false))
    println(inlineReturnFixtureEscape(true))
    println(inlineReturnFixtureEscape(false))
}

private fun caseTailPositionLabeledReturn() {
    val r = run { return@run 9 }
    println(r)
    println(run { return@run 9 })
    println(run(foo@{ return@foo 7 }))
    println(run { return@run "tail" })
    println(run<Int?> { return@run null })
    println(run { return@run 2147483648L })
    println("x".let { return@let 4 })
    println(with(0) { return@with "w" })
}

private fun caseNestedInlineLoopLabels() { println(countNestedInlineContinues()) }

class ConcreteIteratorList : List<Int> {
    override val size: Int get() = 3
    override fun get(index: Int): Int = index
    override fun isEmpty(): Boolean = false
    override fun contains(element: Int): Boolean = true
    override fun containsAll(elements: Collection<Int>): Boolean = true
    override fun indexOf(element: Int): Int = 0
    override fun lastIndexOf(element: Int): Int = 0
    override fun listIterator(): ListIterator<Int> = throw RuntimeException("unused")
    override fun listIterator(index: Int): ListIterator<Int> = throw RuntimeException("unused2")
    override fun subList(fromIndex: Int, toIndex: Int): List<Int> = this
    override fun iterator(): Iterator<Int> {
        println("iterator() called")
        return listOf(10, 20, 30).iterator()
    }
}

private fun case_migrated_forloop_concrete_list_iterator() {
    val x: List<Int> = ConcreteIteratorList()
    for (i in x) {
        println("saw " + i)
    }
    println("done")
}

class ConcreteIteratorSet : Set<Int> {
    override val size: Int get() = 3
    override fun isEmpty(): Boolean = false
    override fun contains(element: Int): Boolean = true
    override fun containsAll(elements: Collection<Int>): Boolean = true
    override fun iterator(): Iterator<Int> {
        println("iterator() called")
        return listOf(1, 2, 3).iterator()
    }
}

private fun case_migrated_forloop_concrete_set_iterator() {
    val s: Set<Int> = ConcreteIteratorSet()
    for (i in s) {
        println("saw " + i)
    }
    println("done")
}

class ConcreteCustomIntIterator : Iterator<Int> {
    var i = 0
    override fun hasNext(): Boolean = i < 3
    override fun next(): Int {
        val v = (i + 1) * 100
        i += 1
        return v
    }
}

class ConcreteCustomIteratorList : List<Int> {
    override val size: Int get() = 3
    override fun get(index: Int): Int = index
    override fun isEmpty(): Boolean = false
    override fun contains(element: Int): Boolean = true
    override fun containsAll(elements: Collection<Int>): Boolean = true
    override fun indexOf(element: Int): Int = 0
    override fun lastIndexOf(element: Int): Int = 0
    override fun listIterator(): ListIterator<Int> = throw RuntimeException("unused")
    override fun listIterator(index: Int): ListIterator<Int> = throw RuntimeException("unused2")
    override fun subList(fromIndex: Int, toIndex: Int): List<Int> = this
    override fun iterator(): Iterator<Int> = ConcreteCustomIntIterator()
}

private fun case_migrated_forloop_concrete_list_custom_iterator() {
    val x: List<Int> = ConcreteCustomIteratorList()
    for (i in x) {
        println("saw " + i)
    }
    println("done")
}

class ConcreteMutableSetIntIterator : MutableIterator<Int> {
    var i = 0
    val values = intArrayOf(4, 5, 6)
    override fun hasNext(): Boolean = i < values.size
    override fun next(): Int {
        val v = values[i]
        i += 1
        return v
    }
    override fun remove(): Unit = throw RuntimeException("unused")
}

class ConcreteIteratorMutableSet : MutableSet<Int> {
    override val size: Int get() = 3
    override fun isEmpty(): Boolean = false
    override fun contains(element: Int): Boolean = true
    override fun containsAll(elements: Collection<Int>): Boolean = true
    override fun iterator(): MutableIterator<Int> = ConcreteMutableSetIntIterator()
    override fun add(element: Int): Boolean = throw RuntimeException("unused")
    override fun remove(element: Int): Boolean = throw RuntimeException("unused")
    override fun addAll(elements: Collection<Int>): Boolean = throw RuntimeException("unused")
    override fun removeAll(elements: Collection<Int>): Boolean = throw RuntimeException("unused")
    override fun retainAll(elements: Collection<Int>): Boolean = throw RuntimeException("unused")
    override fun clear(): Unit = throw RuntimeException("unused")
}

private fun case_migrated_forloop_concrete_mutable_set_iterator() {
    val m: MutableSet<Int> = ConcreteIteratorMutableSet()
    for (i in m) {
        println("saw " + i)
    }
    println("done")
}

class ConcreteIteratorMutableList : MutableList<Int> {
    private val backing = mutableListOf(7, 8, 9)
    override val size: Int get() = backing.size
    override fun get(index: Int): Int = backing[index]
    override fun isEmpty(): Boolean = backing.isEmpty()
    override fun contains(element: Int): Boolean = backing.contains(element)
    override fun containsAll(elements: Collection<Int>): Boolean = backing.containsAll(elements)
    override fun indexOf(element: Int): Int = backing.indexOf(element)
    override fun lastIndexOf(element: Int): Int = backing.lastIndexOf(element)
    override fun iterator(): MutableIterator<Int> {
        println("iterator() called")
        return backing.iterator()
    }
    override fun listIterator(): MutableListIterator<Int> = backing.listIterator()
    override fun listIterator(index: Int): MutableListIterator<Int> = backing.listIterator(index)
    override fun subList(fromIndex: Int, toIndex: Int): MutableList<Int> = backing.subList(fromIndex, toIndex)
    override fun set(index: Int, element: Int): Int = backing.set(index, element)
    override fun add(index: Int, element: Int) = backing.add(index, element)
    override fun removeAt(index: Int): Int = backing.removeAt(index)
    override fun add(element: Int): Boolean = backing.add(element)
    override fun remove(element: Int): Boolean = backing.remove(element)
    override fun addAll(elements: Collection<Int>): Boolean = backing.addAll(elements)
    override fun addAll(index: Int, elements: Collection<Int>): Boolean = backing.addAll(index, elements)
    override fun removeAll(elements: Collection<Int>): Boolean = backing.removeAll(elements)
    override fun retainAll(elements: Collection<Int>): Boolean = backing.retainAll(elements)
    override fun clear() = backing.clear()
}

private fun case_migrated_forloop_concrete_mutable_list_iterator() {
    val values: MutableList<Int> = ConcreteIteratorMutableList()
    for (value in values) {
        println("saw " + value)
    }
    println("done")
}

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
private fun caseIntRangeFirstBoundSnapshot() {
    var start = 1
    var sum = 0
    for (i in start..(if (start == 1) { start = 3; 4 } else 0)) sum = sum * 10 + i
    println("direct_range_first=$sum:$start")
    var stable = 0
    for (i in start..4) stable = stable * 10 + i
    println("direct_range_first_control=$stable:$start")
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

private operator fun Int.compareTo(c: Char) = 0
private fun mixedIntCharCheck(x: Int, y: Char): String {
    if (x < y) throw Error()
    return "OK"
}
private fun caseMixedIntCharCompareTo() { println(mixedIntCharCheck(42, 'O')) }

private val continuedOperatorTotal: Int = 1 +
    (2 + 3)

private fun continuedOperatorSum(): Int = continuedOperatorTotal +
    4

private class ContinuedOperatorVersion(val major: Int, val minor: Int) {
    fun isAtLeast(major: Int, minor: Int): Boolean =
        this.major > major ||
            (this.major == major && this.minor >= minor)
}

private fun caseTrailingOperatorContinuation() {
    println(continuedOperatorTotal)
    println(continuedOperatorSum())
    val v = ContinuedOperatorVersion(2, 1)
    println(v.isAtLeast(2, 1))
    println(v.isAtLeast(2, 2))
    println(v.isAtLeast(1, 9))
}

private fun caseExplicitArrayIndexExceptionHierarchy() {
    try {
        throw ArrayIndexOutOfBoundsException("bad index")
    } catch (e: ArrayIndexOutOfBoundsException) {
        println("array-index")
    }

    try {
        throw ArrayIndexOutOfBoundsException()
    } catch (e: IndexOutOfBoundsException) {
        println("index")
    }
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

private fun printNullableJumpBranches(text: String?, number: Int?) {
    println(text?.length)
    println(number?.plus(1))
}

private fun caseSafeNullablePrimitiveArithmetic() {
    printNullableJumpBranches(null, null)
    printNullableJumpBranches("", 0)
    printNullableJumpBranches("hello", -1)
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


// KUU-1927: keep the when suffix and following declarations in their own bodies.

class WhenToDemo1894 {
    private fun choose(flag: Boolean): Pair<Int, Int> = when (flag) {
        true -> 1
        false -> 2
    } to 3
    fun run() = choose(true)
}

fun whenToPairBlock1894(flag: Boolean): Pair<Int, Int> {
    return when (flag) {
        true -> 1
        false -> 2
    } to 3
}

fun whenToPairTopLevel(flag: Boolean): Pair<Int, Int> = when (flag) {
    true -> 1
    false -> 2
} to 3
fun afterFunction() = 4

fun whenBeforeClass(flag: Boolean): Pair<Int, Int> = when (flag) {
    true -> 1
    false -> 2
} to 3
class AfterClass(val marker: Int = 5)

fun whenBeforeProperty(flag: Boolean): Pair<Int, Int> = when (flag) {
    true -> 1
    false -> 2
} to 3
val afterProperty = 6

private fun caseWhenExpressionBodyInfixTo() {
    println(WhenToDemo1894().run())
    println(whenToPairBlock1894(true))
    println(whenToPairBlock1894(false))
    println(whenToPairTopLevel(true))
    println(whenToPairTopLevel(false))
    println(whenBeforeClass(true))
    println(whenBeforeProperty(false))
    println(afterFunction())
    println(AfterClass().marker)
    println(afterProperty)
}

private fun inputWhenTypedSubject(): Int? = 7
private fun caseWhenTypedSubjects() {
    var outer = 10
    val namedBody = when (val saved = outer) {
        10 -> { outer = 20; saved }
        else -> -1
    }
    println("named_when_body=$namedBody:$outer")

    outer = 10
    val namedLater = when (val saved = outer) {
        if (outer == 10) { outer = 20; 15 } else 0 -> -1
        10 -> saved
        20 -> -2
        else -> -3
    }
    println("named_when_later=$namedLater:$outer")

    val namedElse = when (val saved = outer) { else -> { outer = 30; saved } }
    println("named_when_else=$namedElse:$outer")
    println(when (val saved = outer) { 30 -> saved; else -> 0 })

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
    var subject = 10
    val first = when (subject) {
        if (subject == 10) { subject = 20; 10 } else 0 -> "first"
        20 -> "late"
        else -> "other"
    }
    println("plain_when_first=$first:$subject")

    subject = 10
    val later = when (subject) {
        if (subject == 10) { subject = 20; 15 } else 0 -> "other"
        10 -> "saved"
        20 -> "late"
        else -> "other"
    }
    println("plain_when_later=$later:$subject")
    println(when (subject) { 20 -> "stable"; else -> "other" })
}

fun main() {
    caseLongRangeForEachNonLocalReturn()
    println("[typed_when_subjects]")
    caseWhenTypedSubjects()
    println("[when_expression_body_infix_to]")
    caseWhenExpressionBodyInfixTo()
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
    println("[direct_int_range_first_bound]")
    caseIntRangeFirstBoundSnapshot()
    println("[closed_range_double_iterator_for_in]")
    caseClosedRangeDoubleIteratorForIn()
    println("[break_continue_finally_once]")
    caseBreakContinueFinallyOnce()
    println("[inline_lambda_break_continue]")
    caseInlineLambdaBreakContinue()
    caseRepeatFunctionValueActions()
    println("[inline_lambda_continue_callee_labels]")
    caseInlineLambdaContinueCalleeLabels()
    println("[nested_inline_loop_labels]")
    caseNestedInlineLoopLabels()
    println("[inline_local_and_nonlocal_return]")
    caseInlineLocalAndNonlocalReturn()
    println("[tail_position_labeled_return]")
    caseTailPositionLabeledReturn()
    println("[top_level_extension_for_loop]")
    caseTopLevelExtensionForLoop()
    println("[nonlocal_return_finally] ${caseNonLocalReturnFinally()}")
    println("[migrated_forloop_concrete_list_iterator]")
    case_migrated_forloop_concrete_list_iterator()
    println("[migrated_forloop_concrete_set_iterator]")
    case_migrated_forloop_concrete_set_iterator()
    println("[migrated_forloop_concrete_list_custom_iterator]")
    case_migrated_forloop_concrete_list_custom_iterator()
    println("[migrated_forloop_concrete_mutable_set_iterator]")
    case_migrated_forloop_concrete_mutable_set_iterator()
    println("[migrated_forloop_concrete_mutable_list_iterator]")
    case_migrated_forloop_concrete_mutable_list_iterator()
    println("[iterable_interface_for_loop_iteration]")
    caseIterableInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_element_is_unboxed_primitive]")
    caseIterableInterfaceForLoopElementIsUnboxedPrimitive()
    println("[collection_interface_for_loop_iteration]")
    caseCollectionInterfaceForLoopIteration()
    println("[iterable_interface_for_loop_continue_and_break]")
    caseIterableInterfaceForLoopContinueAndBreak()
    println("[empty_semicolon_loop_bodies]")
    caseEmptySemicolonLoopBodies()
    println("[iterable_unzip_uses_one_iterator]")
    caseIterableUnzipUsesOneIterator()
    println("[source_iterable_class_for_loop_iteration]")
    caseSourceIterableClassForLoopIteration()
    println("[source_iterable_class_for_loop_destructuring]")
    caseSourceIterableClassForLoopDestructuring()
    println("[iterable_interface_for_loop_destructuring]")
    caseIterableInterfaceForLoopDestructuring()
    println("[array_and_text_with_index]")
    caseWithIndexArrayAndText()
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
    println("[MixedIntCharCompareTo]")
    caseMixedIntCharCompareTo()
    println("[TrailingOperatorContinuation]")
    caseTrailingOperatorContinuation()
    println("[ExplicitArrayIndexExceptionHierarchy]")
    caseExplicitArrayIndexExceptionHierarchy()
    println("[logical_and_in_if_condition_smart_cast] ${caseLogicalAndInIfConditionSmartCast()}")
    println("[non_nullable_call_null_comparison_side_effects] ${caseNonNullableCallNullComparisonSideEffects()}")
    println("[safe_nullable_primitive_arithmetic]")
    caseSafeNullablePrimitiveArithmetic()
    println("[boxed_boolean_identity]")
    caseBoxedBooleanSingletonIdentity()
    println("[primitive_identity_equality]")
    casePrimitiveAndBoxedIdentity()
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

// KUU-1892: LongRange.forEach returns leave the enclosing function.
private fun findLongRangeNonLocal(): Long {
    (1L..3L).forEach { n -> if (n == 2L) return n }
    return -1L
}

private fun nestedFindLongRangeNonLocal(): Long {
    val range = 1L..3L
    while (true) {
        range.forEach { x ->
            range.forEach { y ->
                if (x == 2L && y == 2L) {
                    range.forEach { z ->
                        if (z == 2L) return x * 100L + y * 10L + z
                    }
                }
            }
        }
    }
}

private fun normalCompletionLongRangeNonLocal(): Long {
    var total = 0L
    (1L..3L).forEach { total += it }
    return total
}

private fun caseLongRangeForEachNonLocalReturn() {
    println(findLongRangeNonLocal())
    println(nestedFindLongRangeNonLocal())
    println(normalCompletionLongRangeNonLocal())
}
