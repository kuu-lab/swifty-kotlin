// DIFF_EXPECT_STDERR_EMPTY
import kotlin.ExperimentalContextParameters
import kotlin.reflect.KCallable
import kotlin.reflect.KFunction
import kotlin.reflect.KProperty
import kotlin.properties.Delegates
import kotlin.coroutines.Continuation
import kotlinx.coroutines.channels.*
import kotlin.coroutines.EmptyCoroutineContext
import kotlin.coroutines.startCoroutine
import java.security.MessageDigest

// KUU-2949: a local delegated variable captured by an anonymous object must
// keep dispatching getValue/setValue through the delegate instance stored in
// the object's capture field (JetBrains delegatedProperty/local/kt13557.kt).
class IntProp(var backing: Int) {
    operator fun getValue(thisRef: Any?, property: KProperty<*>): Int = backing
    operator fun setValue(thisRef: Any?, property: KProperty<*>, value: Int) {
        backing = value
    }
}

fun notNullWrite(): String {
    var foo: String by Delegates.notNull()
    object { fun baz() { foo = "OK" } }.baz()
    return foo
}

fun lazyRead(): Int {
    val x: Int by lazy { 42 }
    return object { fun baz(): Int = x }.baz()
}

fun customVarWriteRead(): Int {
    var v: Int by IntProp(1)
    val o = object {
        fun bump() { v += 6 }
        fun read(): Int = v
    }
    o.bump()
    return o.read() + v
}

fun observableWrite(): String {
    var log = ""
    var v: Int by Delegates.observable(0) { _, old, new -> log += "$old->$new;" }
    object { fun set() { v = 9 } }.set()
    return "$v|$log"
}

fun localClassWrite(): String {
    var foo: String by Delegates.notNull()
    class Local {
        fun baz() { foo = "LC" }
    }
    Local().baz()
    return foo
}

fun lazyValInLocalClass(): Int {
    val x: Int by lazy { 11 }
    class Local {
        fun read(): Int = x
    }
    return Local().read()
}

private fun case_kuu2949_local_delegate_object_capture() {
    println(notNullWrite())
    println(lazyRead())
    println(customVarWriteRead())
    println(observableWrite())
    println(localClassWrite())
    println(lazyValInLocalClass())
}

private class ReceiverBuilder { var value: Int = 0 }
private fun build(vararg values: Int, action: ReceiverBuilder.() -> Unit = {}): Int {
    val builder = ReceiverBuilder()
    builder.action()
    return builder.value + values.size
}
private fun named(vararg values: Int, tag: String, option: Int = 0, action: ReceiverBuilder.() -> Unit = {}): Int {
    val builder = ReceiverBuilder()
    builder.action()
    return builder.value + values.size + option
}
private class ReceiverHost {
    fun build(vararg values: Int, action: ReceiverBuilder.() -> Unit = {}): Int {
        val builder = ReceiverBuilder()
        builder.action()
        return builder.value + values.size
    }
}
private fun pick(vararg values: Int, action: ReceiverBuilder.(Int) -> Unit = {}): Int {
    val builder = ReceiverBuilder()
    builder.action(41)
    return builder.value + values.size
}
private fun pick(vararg values: String, action: ReceiverBuilder.(String) -> Unit = {}): Int {
    val builder = ReceiverBuilder()
    builder.action("string")
    return builder.value + values.size
}
private fun caseVarargTrailingReceiverLambda() {
    println(build { value = 17 })
    println(build(1) { value = 23 })
    println(build(1, 2, 3) { value = 31 })
    println(build(action = { value = 37 }))
    println(named(1, tag = "x") { value = 43 })
    println(ReceiverHost().build { value = 47 })
    val host: ReceiverHost? = ReceiverHost()
    println(host?.build(1, 2, 3) { value = 53 })
    println(pick(1, 2, 3) { n: Int -> value = n })
}

private class ScopePropertyProbeA {
    fun test(): Boolean {
        val foo: String.() -> Boolean = { false }
        fun String.foo(): Boolean = true
        return with("2") { foo() }
    }
}

private fun ScopePropertyProbereceiverMismatchKeepsExtension(): Boolean {
    val foo: Int.() -> Boolean = { false }
    fun String.foo(): Boolean = true
    return with("2") { foo() }
}

// KUU-2203: a Unit upper bound makes the lambda result Unit-coercible.
// Based on JetBrains Kotlin 2.3.10 compiler/testData/diagnostics/tests/inference/UnitUpperboundLambdaReturnType.kt.
// DIAGNOSTICS: -FINAL_UPPER_BOUND
private fun <U : Unit> unitUpperboundFork(task: () -> U) {}

private fun <T> unitUpperboundInfer(task: () -> T) {}

private fun unitUpperboundConsume(task: () -> Unit) {}

private fun unitUpperboundTest() {
    unitUpperboundFork {}
    unitUpperboundFork { Unit }
    unitUpperboundFork { 42 }
    unitUpperboundFork<Unit> { 42 }
    unitUpperboundConsume { 42 }
    unitUpperboundInfer { 42 }
}

private fun caseUnitUpperboundLambdaReturnType() {
    unitUpperboundTest()
    println("OK")
}

private fun caseScopeLocalReceiverPropertyPrecedesSameNamedExtension() {
    println(ScopePropertyProbeA().test())
    println(ScopePropertyProbereceiverMismatchKeepsExtension())
    val lexicalAction: Int.(Int) -> Int = { delta -> this * 100 + delta }
    var n = 10
    println(n.lexicalAction(if (n == 10) { n = 20; 15 } else 0))
    println(n)
    println(n.lexicalAction(1))

    val reduce: Sequence<Int>.((Int, Int) -> Int) -> String = { operation ->
        "lexical:" + operation(5, 7)
    }
    val sum: Sequence<Int>.() -> String = { "zero" }
    val map: List<Int>.((Int) -> Int) -> String = { transform ->
        "map:" + transform(8)
    }
    val values = sequenceOf(1, 2, 3)
    println(values.reduce { a, b -> a + b })
    println(values.sum())
    val absent: Sequence<Int>? = null
    println((absent?.reduce { a, b -> a + b }).toString())
    println(listOf(1).map { item -> item + 1 })
}

private class ScopePropertyProbeOuter(val seed: Int) { val apply: () -> Int = { 7 } }
fun interface ReceiverParseParser<out T> { fun parse(source: String): T }
class ReceiverParseState {
    fun <T> ReceiverParseParser<T>.parse(): T = parse("")
}
fun <T> receiverParseParser(block: ReceiverParseState.() -> T): ReceiverParseParser<T> = ReceiverParseParser { block(ReceiverParseState()) }
fun <T> receiverParseCombine(element: ReceiverParseParser<T>, separator: ReceiverParseParser<Unit>): ReceiverParseParser<T> {
    val wrapped = receiverParseParser {
        separator.parse()
        element.parse()
    }
    return wrapped
}
private fun caseReceiverLambdaMemberExtension0() {
    val element: ReceiverParseParser<Int> = ReceiverParseParser { 3 }
    val separator: ReceiverParseParser<Unit> = ReceiverParseParser { }
    println(receiverParseCombine(element, separator).parse(""))
}

fun interface ReceiverStateParser<out T> { fun parse(source: String): T }
class ReceiverStateContext(var source: String) {
    fun <T> ReceiverStateParser<T>.parse(): T {
        val result = parse(source)
        source = source + "b"
        return result
    }
}
fun <T> receiverStateParser(block: ReceiverStateContext.() -> T): ReceiverStateParser<T> = ReceiverStateParser { source -> block(ReceiverStateContext(source)) }
fun <T> receiverStateCombine(element: ReceiverStateParser<T>, separator: ReceiverStateParser<Unit>): ReceiverStateParser<T> = receiverStateParser {
    separator.parse()
    element.parse()
}
private fun caseReceiverLambdaMemberExtension1() {
    val element: ReceiverStateParser<Int> = ReceiverStateParser { source -> source.length }
    val separator: ReceiverStateParser<Unit> = ReceiverStateParser { source -> println(source) }
    println(receiverStateCombine(element, separator).parse("a"))
    println(element.parse("direct"))
}

fun <T, R> receiverGetWith(receiver: T, block: T.() -> R): R = receiver.block()
object ReceiverGetFoo { operator fun Any?.get(key: String) = "OK" }
object ReceiverGetMain {
    fun bar() = receiverGetWith(ReceiverGetFoo) {
        val x = object { val y = 38["Hello!"] }
        x.y
    }
}
private fun caseReceiverLambdaMemberExtension2() { println(ReceiverGetMain.bar()) }

var receiverSetResult = "fail"
fun <T, R> receiverSetWith(receiver: T, block: T.() -> R): R = receiver.block()
object ReceiverSetFoo {
    operator fun Any?.get(key: String) = "OK"
    operator fun Any?.set(key: String, value: String) { receiverSetResult = value }
}
object ReceiverSetMain {
    fun bar() = receiverSetWith(ReceiverSetFoo) {
        val x = object { init { 38["Hello!"] = "OK" } }
        receiverSetResult
    }
}
private fun caseReceiverLambdaMemberExtension3() { println(ReceiverSetMain.bar()) }

private class ScopePropertyProbeScope { val apply: () -> Int = { 42 } }
private fun ScopePropertyProbeOuter.apply(block: ScopePropertyProbeOuter.() -> Unit): ScopePropertyProbeOuter = this
private fun caseScopeUnqualifiedImplicitReceiverCallablePropertyPrecedesExtension() {
    with(ScopePropertyProbeOuter(9)) { println(apply()) }
    with(ScopePropertyProbeScope()) { println(apply()) }
    with(ScopePropertyProbeOuter(9)) { println(apply { }.seed) }
}

interface Reader { fun read(): Int }

fun String.codes(): Sequence<Int> = object : Sequence<Int> {
    override fun iterator(): Iterator<Int> = object : Iterator<Int> {
        private var index = 0
        override fun hasNext(): Boolean = index < 2
        override fun next(): Int = get(index++).code
    }
}

fun String.firstCode(): Int = get(0).code
fun String.extensionReader(): Reader = object : Reader {
    override fun read(): Int = firstCode()
}
fun String.explicitReader(): Reader = object : Reader {
    override fun read(): Int = this@explicitReader.get(0).code
}
fun String.decoratedReader(extra: Int): Reader {
    val suffix = extra
    return object : Reader {
        private fun bias(): Int = suffix
        override fun read(): Int = get(0).code + bias()
    }
}
fun String.ownReader(): Reader = object : Reader {
    fun get(index: Int): Char = 'Z'
    override fun read(): Int = get(0).code
}
fun String.nearerReader(): Reader = with("K") {
    object : Reader {
        override fun read(): Int = get(0).code
    }
}
fun String.nullableShadowReader(): Reader = with(null as String?) {
    object : Reader {
        override fun read(): Int = firstCode()
    }
}
fun <T> T.receiverCode(): Int = if (this == null) 1 else 2
fun String.nullableGenericCode(): Int = with(null as String?) { receiverCode() }

private fun caseKuu2050NestedStringReceiver() {
    val a = "AB".codes().iterator()
    val b = "CD".codes().iterator()
    println(a.hasNext())
    println(a.next())
    println(b.next())
    println(a.next())
    println(b.next())
    println(a.hasNext())
    println("E".extensionReader().read())
    println("F".explicitReader().read())
    println("G".decoratedReader(3).read())
    println("H".firstCode())
    println("I".ownReader().read())
    println("J".nearerReader().read())
    println("L".nullableShadowReader().read())
    println("M".nullableGenericCode())
}

private fun caseScopeLocalFunctionCapturingBoxedFunctionValueInvokesThroughBox() {
    var count = 5
    val unrelated: () -> Int = { count }
    fun local() {
        println(unrelated())
    }
    count = 10
    local()
}

private class ClosureSubject(val name: String)

fun caseSmartCastCapture(): String {
    val subject: Any? = ClosureSubject("capture")
    return if (subject is ClosureSubject) {
        val readName = { subject.name }
        "${readName()}|${readName().length}"
    } else {
        "missing"
    }
}

private fun caseUninitializedLocalFirstAssignmentCopiesSource() {
    var i = 1
    var k: Int
    k = i
    k++
    println(i)
    println(k)

    var initializedSource = 3
    var initialized = initializedSource
    initialized++
    println(initializedSource)
    println(initialized)

    var reassignmentSource = 5
    var reassigned: Int
    reassigned = reassignmentSource
    reassigned = 8
    println(reassignmentSource)
    println(reassigned)

    var snapshotSource = 9
    var snapshot: Int
    snapshot = snapshotSource
    snapshotSource = 11
    println(snapshot)
    println(snapshotSource)

    var capturedSource = 12
    var capturedLocal: Int
    capturedLocal = capturedSource
    val incrementCapture = { capturedLocal++ }
    incrementCapture()
    println(capturedSource)
    println(capturedLocal)

    var loopSource = 13
    var loopLocal: Int
    for (iteration in 1..1) {
        loopLocal = loopSource
        loopLocal++
        println(loopLocal)
    }
    println(loopSource)
}

fun caseMutableClosureCapture(): String {
    var count = 1
    val add: (Int) -> Int = { amount ->
        count += amount
        count
    }
    val first = add(2)
    val second = add(3)
    return "$first|$second|$count"
}

// Inline require/check must preserve the captured receiver locals in its
// lazy message lambda. Keep the exception message, not just its class.
private class EdgeSingleCaptureChecker {
    fun check(array: ByteArray, fromIndex: Int): ByteArray {
        require(fromIndex in 0..array.size) {
            "fromIndex is $fromIndex"
        }
        return array
    }
}

private class Day06(private val input: List<String>) {
    fun directRace(): Long = race(7L, 9L)

    fun mappedRace(): List<Long> = listOf(7L to 9L).map { race(it.first, it.second) }

    fun solvePart1(): Long {
        val times = input.first().substringAfter(":").split(" ").filter { it.isNotEmpty() }.map { it.toLong() }
        val distances = input.drop(1).first().substringAfter(":").split(" ").filter { it.isNotEmpty() }.map { it.toLong() }
        return times.zip(distances).map { race(it.first, it.second) }.reduce(Long::times)
    }

    fun solvePart2(): Long {
        val time = input.first().substringAfter(":").filter { it.isDigit() }.toLong()
        val distance = input.drop(1).first().substringAfter(":").filter { it.isDigit() }.toLong()
        return race(time, distance)
    }

    private fun race(time: Long, distance: Long): Long {
        val start = (1..time).first { hold -> (time - hold) * hold > distance } - 1
        val end = (time downTo 1).first { hold -> (time - hold) * hold > distance }
        return end - start
    }
}

private fun caseCapturedMemberLongRangePredicate() {
    val day = Day06(listOf("Time: 7 15 30", "Distance: 9 40 200"))
    println(day.directRace())
    println(day.mappedRace())
    println(day.solvePart1())
    println(day.solvePart2())
}

private fun caseRequireLambdaSingleCaptureMember() {
    val checker = EdgeSingleCaptureChecker()
    val array = byteArrayOf(1, 2, 3, 4, 5)
    try {
        checker.check(array, 9)
    } catch (e: IllegalArgumentException) {
        println("[require_lambda_single_capture_member] IllegalArgumentException: ${e.message}")
    }
}

private class EdgeTwoCaptureChecker {
    fun check(array: ByteArray, fromIndex: Int): ByteArray {
        require(fromIndex in 0..array.size) {
            "fromIndex ($fromIndex) size is ${array.size}"
        }
        return array
    }
}

private fun caseRequireLambdaTwoCapturesMember() {
    val checker = EdgeTwoCaptureChecker()
    val array = byteArrayOf(1, 2, 3, 4, 5)
    try {
        checker.check(array, 9)
    } catch (e: IllegalArgumentException) {
        println("[require_lambda_two_captures_member] IllegalArgumentException: ${e.message}")
    }
}

private class EdgeThreeCaptureChecker {
    fun check(array: ByteArray, fromIndex: Int, toIndex: Int): ByteArray {
        require(fromIndex in 0..array.size && toIndex in 0..array.size) {
            "fromIndex ($fromIndex) or toIndex ($toIndex) are out of range: 0..${array.size}."
        }
        array[fromIndex] = 99
        return array
    }
}

private fun caseRequireLambdaThreeCapturesMember() {
    val checker = EdgeThreeCaptureChecker()
    val array = byteArrayOf(1, 2, 3, 4, 5)
    try {
        checker.check(array, 3, 6)
    } catch (e: IllegalArgumentException) {
        println("[require_lambda_three_captures_member] IllegalArgumentException: ${e.message}")
    }
}

private fun edgeCheckFourCaptures(array: ByteArray, fromIndex: Int, toIndex: Int, extra: Int): ByteArray {
    require(fromIndex in 0..array.size && toIndex in 0..array.size) {
        "fromIndex ($fromIndex) toIndex ($toIndex) extra ($extra) size is ${array.size}."
    }
    return array
}

private fun caseRequireLambdaFourCapturesTopLevel() {
    val array = byteArrayOf(1, 2, 3, 4, 5)
    try {
        edgeCheckFourCaptures(array, 3, 6, 42)
    } catch (e: IllegalArgumentException) {
        println("[require_lambda_four_captures_top_level] IllegalArgumentException: ${e.message}")
    }
}

private class EdgeMultiCaptureValidator {
    var state = 0

    fun validate(name: String, minLen: Int, maxLen: Int): String {
        check(name.length in minLen..maxLen) {
            "name '$name' (len=${name.length}) must be between $minLen and $maxLen"
        }
        return name
    }
}

private fun caseCheckLambdaMultiCaptureMember() {
    val validator = EdgeMultiCaptureValidator()
    try {
        validator.validate("hi", 5, 10)
    } catch (e: IllegalStateException) {
        println("[check_lambda_multi_capture_member] IllegalStateException: ${e.message}")
    }
}

// Preserves source regression unbraced_if_assignments.kt.
private fun choose(flag: Boolean): Int {
    var value = 0
    if (flag) value = 1 else value = 2
    return value
}

private fun nested(outer: Boolean, inner: Boolean): Int {
    var value = 0
    if (outer) value = if (inner) 10 else 20 else value = 30
    return value
}

private fun dangling(outer: Boolean, inner: Boolean): Int {
    var value = 0
    if (outer) if (inner) value = 1 else value = 2 else value = 3
    return value
}

private fun comparison(flag: Boolean, input: Int): Boolean {
    var value = false
    if (flag) value = input < 0 else value = true
    return value
}

private fun template(outer: Boolean, input: Int): String {
    var value = ""
    if (outer) value = "${if (input > 0) 1 else 2}" else value = "outer"
    return value
}

inline fun <reified T> objectTokenCaptureTypeName(value: T): String = T::class.simpleName ?: "unknown"
interface ObjectTokenCaptureRefMaker<T> { fun reference(): (T) -> String }
inline fun <reified T> objectTokenCaptureMaker(): ObjectTokenCaptureRefMaker<T> = object : ObjectTokenCaptureRefMaker<T> {
    override fun reference(): (T) -> String = ::objectTokenCaptureTypeName
}
inline fun <reified T> objectTokenCaptureNestedMaker(): () -> ObjectTokenCaptureRefMaker<T> = {
    object : ObjectTokenCaptureRefMaker<T> { override fun reference(): (T) -> String = ::objectTokenCaptureTypeName }
}
private fun case_migrated_object_reified_type_token_capture() {
    println(objectTokenCaptureMaker<String>().reference()("object"))
    println(objectTokenCaptureNestedMaker<String>()().reference()("nested-object"))
}

class TrailingLambdaInferenceBox<T>(val value: T) {
    fun <R> map(transform: (T) -> R): TrailingLambdaInferenceBox<R> = TrailingLambdaInferenceBox(transform(value))
}

private fun case_migrated_generic_class_trailing_lambda_context() {
    val b = TrailingLambdaInferenceBox(3).map { it * 10 }
    println(b.value)
}

interface ClosureState1Greeter {
    fun greet(): String
}

fun closureState1MakeGreeter(name: String): ClosureState1Greeter {
    return object : ClosureState1Greeter {
        override fun greet(): String {
            return "Hello, " + name
        }
    }
}

private fun caseObjectLiteralCaptureValParamExecution() {
    val g = closureState1MakeGreeter("World")
    println(g.greet())
}

interface ClosureState2T {
    fun result(): String
}
class ClosureState2A(val x: String) {
    fun foo(): ClosureState2T = object : ClosureState2T {
        val bar = x
        override fun result(): String = bar
    }
}
private fun caseObjectLiteralPropertyInitializerCapturesOuterProperty() {
    println(ClosureState2A("OK").foo().result())
}

class ClosureState3ConstGetter(val value: Int) {
    private fun fetch(index: Int): Int = value + index
    fun call(): Int {
        val o = object : Any() {
            fun get(): Int = fetch(1)
        }
        return o.get()
    }
}

private fun caseObjectLiteralEnclosingPrivateMemberCallExecution() {
    println(ClosureState3ConstGetter(41).call())
}

interface ClosureState4Counter {
    fun increment(): Int
}

fun closureState4MakeCounter(start: Int): ClosureState4Counter {
    var count = start
    return object : ClosureState4Counter {
        override fun increment(): Int {
            count = count + 1
            return count
        }
    }
}

private fun caseObjectLiteralCaptureVarMutationExecution() {
    val c = closureState4MakeCounter(10)
    println(c.increment())
    println(c.increment())
    println(c.increment())
}

interface ClosureState5Box {
    fun value(): Int
}

fun closureState5MakeBox(): ClosureState5Box {
    val x = 100
    return object : ClosureState5Box {
        val x = 5
        override fun value(): Int {
            return x
        }
    }
}

private fun caseObjectLiteralCaptureShadowingExecution() {
    println(closureState5MakeBox().value())
}

interface ClosureState6Provider {
    fun provide(): Int
}

fun closureState6MakeProvider(block: () -> Int): ClosureState6Provider {
    return object : ClosureState6Provider {
        override fun provide(): Int {
            return block()
        }
    }
}

private fun caseObjectLiteralCaptureLambdaParamExecution() {
    val p = closureState6MakeProvider { 42 }
    println(p.provide())
}

private fun caseMigratedNestedEscapingFunctionBooleanComparison() {
    val f: (Int) -> (String) -> Boolean = { m -> { s -> s.length * m > 10 } }
    println(f(2)("hello"))
    println(f(2)("hi"))
}

interface ClosureState7Counter {
    fun increment(): Int
}

fun closureState7MakeCounter(start: Int): ClosureState7Counter {
    var count = start
    return object : ClosureState7Counter {
        override fun increment(): Int {
            count = count + 1
            return count
        }
    }
}

private fun caseObjectLiteralCaptureIndependentInstancesExecution() {
    val a = closureState7MakeCounter(0)
    val b = closureState7MakeCounter(100)
    println(a.increment())
    println(b.increment())
    println(a.increment())
    println(b.increment())
}

interface ClosureState8Matcher { fun check(): Boolean }
interface ClosureState8Outer { fun inner(): ClosureState8Matcher }

fun closureState8TopLevel(pattern: String): ClosureState8Matcher = object : ClosureState8Matcher {
    private val suffix: String? by lazy { pattern.takeIf { it == "x" } }
    override fun check() = suffix != null
}

fun closureState8Nested(pattern: String): ClosureState8Matcher = object : ClosureState8Outer {
    override fun inner(): ClosureState8Matcher = object : ClosureState8Matcher {
        private val suffix: String? by lazy { pattern.takeIf { it == "x" } }
        override fun check() = suffix != null
    }
}.inner()

private fun caseNestedObjectLiteralLazyDelegateCaptureExecution() {
    println(if (closureState8TopLevel("x").check()) "OK" else "FAIL")
    println(if (closureState8Nested("x").check()) "OK" else "FAIL")
}

fun case_codegen_unbraced_if_assignments() {
    println(choose(true))
    println(choose(false))
    println(nested(true, true))
    println(nested(true, false))
    println(nested(false, true))
    println(dangling(true, true))
    println(dangling(true, false))
    println(dangling(false, true))
    var total = 0
    for (index in 0..3) {
        if (index % 2 == 0) total += 1 else total += 10
    }
    println(total)
    println(comparison(true, -1))
    println(comparison(true, 1))
    println(comparison(false, -1))
    println(comparison(false, 1))
    println(template(true, 1))
    println(template(true, -1))
    println(template(false, 1))
}

// Preserves source regression kuu_1867_uninitialized_val_if_else.kt.
enum class Event { START, TEXT, CDATA, END }

private fun event(cdata: Boolean): Event {
    val result: Event
    if (cdata) result = Event.CDATA else result = Event.TEXT
    return result
}

private fun integerValue(flag: Boolean): Int {
    val result: Int
    if (flag) result = 42 else result = 17
    return result
}

private fun referenceValue(flag: Boolean): String {
    val result: String
    if (flag) result = "alpha" else result = "beta"
    return result
}

fun case_codegen_kuu_1867_uninitialized_val_if_else() {
    println(event(true))
    println(event(false))
    println(integerValue(true))
    println(integerValue(false))
    println(referenceValue(true))
    println(referenceValue(false))
}

private inline fun <T> applyCapturedProducer(block: () -> T): T = block()

private fun caseInlineCapturedLambdaProducer() {
    val prefix = "capture:"
    println(applyCapturedProducer { prefix + "kept" })
}

// Preserves source regression mutable_capture_conditional_initialization.kt.
private inline fun visit(action: () -> Unit) = action()

private fun CodegenMutableCaptureConditionalInitializationchoose(first: Boolean): String {
    var value = ""
    if (first) visit { value += "a" } else visit { value += "b" }
    return value
}

private fun select(mode: Int): Int {
    var value = 10
    when (mode) {
        0 -> visit { value += 1 }
        1 -> visit { value += 2 }
        else -> visit { value += 3 }
    }
    return value
}

open class InnerCapture1C<T> {
    inner class A<U>(val x: T?, val y: U)
    class D : InnerCapture1C<Nothing>() {
        fun f() = A<String>(null, "OK")
    }
}
private fun caseKUU3574InnerConstructorOuterTypeArguments() { println(InnerCapture1C.D().f().y) }

class InnerCapture2Outer<OP> {
    inner class Inner<IP>
    fun <T> withInner(block: Inner<T>.() -> String) = Inner<T>().block()
}
fun <TT> innerCapture2WithOuter(block: InnerCapture2Outer<TT>.() -> String) = InnerCapture2Outer<TT>().block()
fun innerCapture2Box() = innerCapture2WithOuter<Int> { withInner<Boolean> { "OK" } }
private fun caseKUU3608GenericUnqualifiedInnerClass() { println(innerCapture2Box()) }

open class InnerCapture3Father(val param: String) {
    abstract inner class InClass {
        fun work(): String = param
    }

    inner class Child(p: String) : InnerCapture3Father(p) {
        inner class Child2 : InnerCapture3Father.InClass()

        inner class Child2ViaSecondary : InnerCapture3Father.InClass {
            constructor() : super()
        }

        fun localExtendsInner(): InClass {
            class Local : InnerCapture3Father.InClass()
            return Local()
        }
    }
}

private fun caseKUU2846InnerExtendsOuterInner() {
    val child = InnerCapture3Father("fail").Child("OK")
    println(child.Child2().work())
    println(child.Child2ViaSecondary().work())
    println(child.localExtendsInner().work())
}

class InnerCapture4Outer(val value: Int) {
    fun fetch(index: Int): Int = value + index
    inner class Inner {
        fun compute(): Int = fetch(1)
    }
}
private fun caseInnerClassOuterReceiverCall() = println(InnerCapture4Outer(7).Inner().compute())

open class InnerCapture5Outer private constructor(val s: String) {
    inner class Inner : InnerCapture5Outer("O") {
        fun foo() = this.s + this@InnerCapture5Outer.s
    }
    class Nested : InnerCapture5Outer("K")
    fun bar() = Inner()
}
private fun caseQualifiedThisWhenInnerExtendsOuter() { println(InnerCapture5Outer.Nested().bar().foo()) }

interface InnerCapture6Getter<E> {
    fun fetch(index: Int): E
}
class InnerCapture6ConstGetter(val value: Int) : InnerCapture6Getter<Int> {
    override fun fetch(index: Int): Int = value + index
    fun call(): Int {
        val result = object : Any() {
            fun compute(): Int = fetch(3)
        }
        return result.compute()
    }
}
private fun caseAnonymousObjectOuterReceiverCall() = println(InnerCapture6ConstGetter(7).call())

// KUU-2110: object property initializers must read the enclosing extension receiver.
interface Kuu2110ExtensionReceiverValue { val bar: String }

fun String.kuu2110ExtensionReceiverObject() = object : Kuu2110ExtensionReceiverValue {
    override val bar = length.toString()
}

private fun caseKuu2110ExtensionReceiverObjectPropertyInitializer() {
    println("Hello".kuu2110ExtensionReceiverObject().bar)
}

class InnerCapture7A(val x: String) {
    fun value(): String {
        return object {
            inner class Y {
                val y = x
            }
            fun value() = Y().y
        }.value()
    }
}
private fun caseInnerClassInsideAnonymousObjectOuterCapture() { println(InnerCapture7A("OK").value()) }

class InnerCapture8Generic<T>(val t: T) {
    fun foo(): T {
        val o1 = object {
            inner class InnerLocal1 {
                fun bar(): T {
                    val o2 = object {
                        inner class InnerLocal2 {
                            fun baz(): T = t
                        }
                    }
                    return o2.InnerLocal2().baz()
                }
            }
        }
        return o1.InnerLocal1().bar()
    }
}
private fun caseKUU3556NestedInnerClassGenericCapture() { println(InnerCapture8Generic("OK").foo()) }

class InnerCapture9Host {
    val a = 1
    fun calculate(): Int {
        class Owner {
            val b = 2
            inner class Child {
                val c = 3
                fun value() = this@InnerCapture9Host.a + this@Owner.b + this.c
            }
        }
        return Owner().Child().value()
    }
}
fun String.innerCapture9Bar(): String {
    open class Local { fun result() = this@innerCapture9Bar }
    class ExtensionOwner {
        inner class Inner : Local() {
            fun owner() = this@ExtensionOwner
        }
    }
    return ExtensionOwner().Inner().result()
}
private fun caseLocalOwnerInnerConstructor() {
    println(InnerCapture9Host().calculate())
    println("OK".innerCapture9Bar())
}

fun case_codegen_mutable_capture_conditional_initialization() {
    println(CodegenMutableCaptureConditionalInitializationchoose(true))
    println(CodegenMutableCaptureConditionalInitializationchoose(false))
    println(CodegenMutableCaptureConditionalInitializationchoose(false))
    println(CodegenMutableCaptureConditionalInitializationchoose(true))
    println(select(0))
    println(select(1))
    println(select(2))
    println(select(1))
}

private fun deferredLocalCallable(choose: Boolean, offset: Int): Int {
    val f: (Int) -> Int
    if (choose) f = { it + offset } else f = { it + offset + 1 }
    return f(7)
}

private fun deferredLocalCallableSwapped(choose: Boolean): Int {
    val f: (Int) -> Int
    if (choose) f = { it + 4 } else f = { it + 3 }
    return f(7)
}

private fun caseDeferredLocalCallableJoin() {
    println(deferredLocalCallable(true, 3))
    println(deferredLocalCallable(false, 3))
    println(deferredLocalCallableSwapped(true))
    println(deferredLocalCallableSwapped(false))
}

private fun mutableCallableTwoBranches(choose: Boolean): Int {
    var f: (Int) -> Int = { it }
    if (choose) f = { it + 3 } else f = { it + 4 }
    return f(7)
}

private fun mutableCallableOneBranch(choose: Boolean): Int {
    var f: (Int) -> Int = { it + 1 }
    if (choose) f = { it + 2 }
    return f(7)
}

private fun mutableCallableLoop(count: Int): Int {
    var f: (Int) -> Int = { it }
    var i = 0
    while (i < count) { f = { it + 1 }; i++ }
    return f(7)
}

private fun mutableCallableAlias(choose: Boolean): Boolean {
    var f: (Int) -> Int = { it + 1 }
    val first = f
    if (choose) f = { it + 2 }
    return if (choose) first !== f && first(7) == 8 && f(7) == 9
        else first === f && f(7) == 8
}

private fun mutableCallableCaptured(choose: Boolean): Int {
    var f: (Int) -> Int = { it + 1 }
    val invoke: () -> Int = { f(7) }
    if (choose) f = { it + 2 }
    return invoke()
}

private fun caseMutableCallableJoin() {
    println(mutableCallableTwoBranches(true))
    println(mutableCallableTwoBranches(false))
    println(mutableCallableOneBranch(true))
    println(mutableCallableOneBranch(false))
    println(mutableCallableLoop(0))
    println(mutableCallableLoop(1))
    println(mutableCallableAlias(true))
    println(mutableCallableAlias(false))
    println(mutableCallableCaptured(true))
    println(mutableCallableCaptured(false))
}

interface CaptureOracle1Foo {
    fun xyzzy(x: Any?): String
}
class CaptureOracle1Bar

fun CaptureOracle1buildFoo(bar: CaptureOracle1Bar.() -> Unit): CaptureOracle1Foo = object : CaptureOracle1Foo {
    override fun xyzzy(x: Any?): String {
        (x as? CaptureOracle1Bar)?.bar()
        return "OK"
    }
}

private fun nullableIndexImplicit(idx: Int?): Char? = idx?.let { "abcd".get(it) }
private fun nullableIndexExplicit(idx: Int?): Char? = idx?.let { index -> "abcd".get(index) }
private fun nullableIndexAlso(idx: Int?) = idx?.also { "abcd".get(it) }

private fun caseStoredPrimitiveLambdaCheckcast() {
    val flag: (Boolean) -> String = { if (it) "T" else "F" }
    println(flag(true) + flag(false))
    @Suppress("UNCHECKED_CAST")
    val wrongFlag = flag as (Any) -> String
    try { println(wrongFlag("wrong")) } catch (e: ClassCastException) { println("flag cast") }

    val amount = 2
    val number: (Int) -> Int = { it + amount }
    println(number(3))
    @Suppress("UNCHECKED_CAST")
    val wrongNumber = number as (Any) -> Int
    try { println(wrongNumber("wrong")) } catch (e: ClassCastException) { println("number cast") }

    val narrow: (Byte) -> Int = { it.toInt() + 1 }
    println(narrow(7))
    println(narrow(-128))
    val short: (Short) -> Int = { it.toInt() + 1 }
    println(short(7))
    println(short(-32768))
    val ubyte: (UByte) -> Int = { it.toInt() + 1 }
    println(ubyte(7u))
    println(ubyte(255u))
    val ushort: (UShort) -> Int = { it.toInt() + 1 }
    println(ushort(7u))
    println(ushort(65535u))
    val uint: (UInt) -> UInt = { it + 1u }
    println(uint(7u))
    println(uint(8u))
    println(uint(4294967295u))

    @Suppress("UNCHECKED_CAST")
    val wrongNarrow = narrow as (Any) -> Int
    try { println(wrongNarrow("wrong")) } catch (e: ClassCastException) { println("narrow cast") }
    var mutable: (Int) -> Int = { it + 1 }
    mutable = { it + 2 }
    println(mutable(4))
    val nullable: (Int?) -> String = { it?.toString() ?: "null" }
    println(nullable(null) + "," + nullable(4))
    val floating: (Double) -> Double = { it + 1.0 }
    println(floating(2.5))
}

private fun casePrimitiveCallbackAfterCast() {
    println(booleanArrayOf(true, false).joinToString(",") { if (it) "T" else "F" })
    println(byteArrayOf(9, -113).joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') })
    println(shortArrayOf(-2, 1).joinToString(",") { (it + 1).toString() })
    println(intArrayOf(1, 2).joinToString(",") { (it + 1).toString() })
    println(doubleArrayOf(1.5, -0.0).joinToString(",") { it.toString() })
    println(listOf<Byte?>(null, -1, 1).joinToString(",") { it?.toString() ?: "null" })
    val digest = MessageDigest.getInstance("MD5").digest("test".encodeToByteArray())
    println(digest.joinToString("") { (it.toInt() and 255).toString(16).padStart(2, '0') })
    @Suppress("UNCHECKED_CAST")
    val wrong = listOf<Any>("wrong") as List<Boolean>
    try { println(wrong.joinToString { if (it) "T" else "F" }) }
    catch (e: ClassCastException) { println("wrong type") }
}

private fun invokeErasedPrimitiveArgument(callback: (Any?) -> String, value: Any?): String = callback(value)

private fun caseErasedDynamicPrimitiveArgument() {
    val narrow: (Byte) -> Int = { it.toInt() + 1 }
    @Suppress("UNCHECKED_CAST")
    val erased = narrow as (Any) -> Int
    println(erased(7.toByte()))
    try { println(erased(7)) } catch (e: ClassCastException) { println("int is not byte") }
    try { println(erased(7u)) } catch (e: ClassCastException) { println("uint is not byte") }

    val identify: (Any?) -> String = { when (it) {
        is Int -> "int"
        is Byte -> "byte"
        is UInt -> "uint"
        null -> "null"
        else -> "other"
    } }
    fun viaArgument(callback: (Any?) -> String): String =
        callback(7) + "," + callback(7.toByte()) + "," + callback(7u) + "," + callback(null)
    println(viaArgument(identify))
    println(invokeErasedPrimitiveArgument(identify, 7.toByte()))
}

private fun caseNullablePrimitiveLambdaArgument() {
    println(nullableIndexImplicit(2))
    println(nullableIndexExplicit(2))
    println(nullableIndexAlso(2))
    println(nullableIndexImplicit(null))
    println(nullableIndexExplicit(null))
    println(nullableIndexAlso(null))
}

private val receiverAssignmentCompletion = object : Continuation<Unit> {
    override val context: kotlin.coroutines.CoroutineContext = EmptyCoroutineContext
    override fun resumeWith(result: Result<Unit>) { result.getOrThrow() }
}

private fun runAssignmentReceiver(block: suspend String.() -> Unit) {
    block.startCoroutine("OK", receiverAssignmentCompletion)
}

private fun <T> runGenericAssignmentReceiver(value: T, block: suspend T.() -> Unit) {
    block.startCoroutine(value, receiverAssignmentCompletion)
}

private interface ReceiverAssignmentInterface {
    var result: String

    fun test(): String {
        runAssignmentReceiver { result = this }
        return result
    }
}

private interface GenericReceiverAssignmentInterface<T> {
    var result: T

    fun test(value: T): T {
        runGenericAssignmentReceiver(value) { result = this }
        return result
    }
}

private fun caseSuspendReceiverAssignsInterfaceProperty() {
    println(object : ReceiverAssignmentInterface { override var result = "Fail" }.test())
    println(object : GenericReceiverAssignmentInterface<String> { override var result = "Fail" }.test("Generic OK"))
}

private fun casePortableObjectLiteralSafeCallExtensionLambdaCapture() {
    println(CaptureOracle1buildFoo({ println("invoked") }).xyzzy(CaptureOracle1Bar()))
}

class CaptureOracle2Bar
interface CaptureOracle2Foo { fun go(x: CaptureOracle2Bar): String }

fun CaptureOracle2build(bar: CaptureOracle2Bar.() -> Unit): CaptureOracle2Foo = object : CaptureOracle2Foo {
    override fun go(x: CaptureOracle2Bar): String { x.bar(); return "OK" }
}

private fun casePortableObjectLiteralCapturedExtensionFunctionParameter() {
    println(CaptureOracle2build({}).go(CaptureOracle2Bar()))
    println(CaptureOracle2build({ println("invoked") }).go(CaptureOracle2Bar()))
}

interface CaptureOracle3Foo {
    fun run(x: Any?): String
}
class CaptureOracle3Bar

fun CaptureOracle3buildFoo(bar: CaptureOracle3Bar.() -> Unit): CaptureOracle3Foo {
    class LocalFoo : CaptureOracle3Foo {
        override fun run(x: Any?): String {
            val b = CaptureOracle3Bar()
            b.bar()
            val nb: CaptureOracle3Bar? = CaptureOracle3Bar()
            nb?.bar()
            return "OK"
        }
    }
    return LocalFoo()
}

fun <T> regexResultIdentity(value: T): T = value

private fun caseRegexMatchResultErasure() {
    val regex = Regex("a")
    val match = regex.find("aba")!!
    val erased: Any = match
    println(erased is MatchResult)
    println(erased is Regex)
    println((erased as MatchResult).value)
    println(regexResultIdentity(match).next()!!.value)
    println(sequenceOf(match).first().value)
    println(regex.findAll("aba").map { it.value }.toList())
    println(regex.matchEntire("a")!!.value)
}

// KUU-3742: a reified class literal in a lambda must use its captured token.
private class OK2

private inline fun invokeInline(block: () -> String): String = block()
private inline fun invokeCross(crossinline block: () -> String): String = block()

private inline fun <reified T : Any> direct(): String = T::class.simpleName!!
private inline fun <reified T : Any> plain(): String = invokeInline { T::class.simpleName!! }
private inline fun <reified T : Any> crossed(): String = invokeCross { T::class.simpleName!! }
private inline fun <reified T : Any> crossedCheck(value: Any): String =
    invokeCross { if (value is T) "yes" else "no" }
private inline fun <T> captured(value: T): String = invokeCross { "$value" }

private fun caseReifiedClassLiteralLambdaCapture() {
    println("direct:" + direct<OK2>())
    println("plain:" + plain<OK2>())
    println("cross:" + crossed<OK2>())
    println("cross-literal:" + invokeCross { OK2::class.simpleName!! })
    println("cross-const:" + invokeCross { "OK" })
    println("captured:" + captured("hello"))
    println("cross-check-yes:" + crossedCheck<OK2>(OK2()))
    println("cross-check-no:" + crossedCheck<OK2>("no"))
}

private fun casePortableLocalNominalExtensionLambdaCapture() {
    println(CaptureOracle3buildFoo({ println("invoked") }).run(CaptureOracle3Bar()))
}

class CaptureOracle4Outer(val tag: String) {
    var counter: Int = 5
    fun make(): Int {
        val obj = object {
            fun show(): Int {
                return counter
            }
        }
        return obj.show()
    }
}

private fun casePortableObjectLiteralBareReadOuterMutableProperty() {
    val o = CaptureOracle4Outer("hello")
    println(o.make())
}

class CaptureOracle5Outer(val tag: String) {
    var counter: Int = 5
    fun make(): Int {
        val obj = object {
            fun bump() {
                counter = 42
            }
        }
        obj.bump()
        return this.counter
    }
}

private fun casePortableObjectLiteralBareWriteOnlyOuterMutableProperty() {
    val o = CaptureOracle5Outer("hello")
    println(o.make())
}

class CaptureOracle6Outer(val tag: String) {
    var counter: Int = 5
    fun make(): Int {
        val obj = object {
            fun bump() {
                counter += 1
            }
        }
        obj.bump()
        return this.counter
    }
}

private fun casePortableObjectLiteralBareCompoundAssignOnlyOuterMutableProperty() {
    val o = CaptureOracle6Outer("hello")
    println(o.make())
}

interface CaptureOracle7Matcher { fun check(): Boolean }
interface CaptureOracle7Outer { fun inner(): CaptureOracle7Matcher }
class CaptureOracle7IntBox(var v: String) {
    operator fun getValue(thisRef: Any?, property: kotlin.reflect.KProperty<*>): String = v
}

fun CaptureOracle7nested(tag: String): CaptureOracle7Matcher = object : CaptureOracle7Outer {
    override fun inner(): CaptureOracle7Matcher = object : CaptureOracle7Matcher {
        private val d: String by CaptureOracle7IntBox(tag)
        private val g: String get() = tag
        private var probe: String? = null
        init { probe = tag.takeIf { it == "x" } }
        override fun check() = d == "x" && g == "x" && probe != null
    }
}.inner()

private annotation class AnnotatedObjectLiteralMarker

private fun annotatedObjectLiteralExplicit(): Int {
    val s = object { @AnnotatedObjectLiteralMarker val bar: Int = 0 }
    return s.bar
}

private fun annotatedObjectLiteralInferred(): Int {
    val s = object { @AnnotatedObjectLiteralMarker val bar = 1 }
    return s.bar
}

private fun annotatedObjectLiteralPlain(): Int {
    val s = object { val bar: Int = 2 }
    return s.bar
}

private class AnnotatedObjectLiteralHolder {
    @AnnotatedObjectLiteralMarker val bar: Int = 3
}

private fun annotatedObjectLiteralClassProperty(): Int = AnnotatedObjectLiteralHolder().bar

private fun annotatedObjectLiteralLocalProperty(): Int {
    @AnnotatedObjectLiteralMarker val bar: Int = 4
    return bar
}

private fun caseAnnotatedObjectLiteralProperty() {
    println(annotatedObjectLiteralExplicit())
    println(annotatedObjectLiteralInferred())
    println(annotatedObjectLiteralPlain())
    println(annotatedObjectLiteralClassProperty())
    println(annotatedObjectLiteralLocalProperty())
}

private fun casePortableNestedObjectLiteralMemberBodyCapture() {
    println(if (CaptureOracle7nested("x").check()) "OK" else "FAIL")
}

private abstract class Kuu3183ClosureBase(val fn: () -> String)

private class Kuu3183ClosureOuter {
    val ok = "OK"
    inner class Inner : Kuu3183ClosureBase(::ok)
}

fun caseKuu3183BoundReference() {
    println(Kuu3183ClosureOuter().Inner().fn())
}

private class Kuu3183CapturedStyle {
    data class Style(
        val color: Int? = null,
        val underlined: Boolean? = null,
        val separator: String = ""
    )

    init {
        var flag: Boolean? = null
        val receiver: String = "123"
        try {
            receiver.let {
                flag = false
            }
        } finally {
            receiver.hashCode()
        }
        val style = Style(null, flag, "123")
    }
}

private fun kuu3183CapturedStyleBox(): String {
    Kuu3183CapturedStyle()
    return "OK"
}

fun caseKuu3183CapturedVarFinally() {
    println(kuu3183CapturedStyleBox())
}

inline fun <T> outerLambdaReturnEvaluate(action: () -> T): T = action()
fun outerLambdaReturnPlain(action: () -> Int): Int = action()
private fun caseOuterLambdaReturnsPreserveDestinationAndCleanup() {
    println(outerLambdaReturnEvaluate<Int> outer@{
        outerLambdaReturnEvaluate<Int> { return@outer 377 }
        println("unreachable")
        0
    })
    println(outerLambdaReturnEvaluate outer@{
        outerLambdaReturnEvaluate { return@outer 378 }
    })
    println(outerLambdaReturnEvaluate<String> outer@{
        outerLambdaReturnEvaluate<Int> { return@outer "outer" }
        "unreachable"
    })
    println(outerLambdaReturnEvaluate<Int> outer@{
        try {
            outerLambdaReturnEvaluate<Int> {
                try {
                    return@outer 379
                } finally {
                    println("inner-finally")
                }
            }
            0
        } finally {
            println("outer-finally")
        }
    })
    outerLambdaReturnEvaluate<Unit> outer@{
        outerLambdaReturnEvaluate<Unit> { return@outer }
        println("unreachable-unit")
    }
    println(outerLambdaReturnEvaluate<Int> outer@{
        val inner = outerLambdaReturnEvaluate<Int> outer@{ return@outer 7 }
        inner + 1
    })
    println(run outer@{
        run { return@outer 380L }
        0L
    })
    println(run<Int?> outer@{
        run { return@outer null }
        0
    })
    println(outerLambdaReturnEvaluate<Int> outer@{
        val first = outerLambdaReturnEvaluate<Int> {
            if (false) return@outer 381
            9
        }
        first + 1
    })
    try {
        println(outerLambdaReturnEvaluate<Int> outer@{
            outerLambdaReturnEvaluate<Int> { return@outer 382 }
            0
        })
        println("after")
    } finally {
        println("caller-finally")
    }
    println(outerLambdaReturnPlain outer@{
        outerLambdaReturnEvaluate<Int> { return@outer 383 }
        0
    })
    println("done")
}

private var kuu3183CapturedSetResult = "fail"

fun <T, R> kuu3183MyWith(receiver: T, block: T.() -> R): R = receiver.block()

private object Kuu3183CapturedSetReceiver {
    operator fun Any?.get(key: String) = "OK"
    operator fun Any?.set(key: String, value: String) {
        kuu3183CapturedSetResult = value
    }
}

private object Kuu3183CapturedSet {
    fun bar() = kuu3183MyWith(Kuu3183CapturedSetReceiver) {
        val x = object {
            init {
                38["Hello!"] = "OK"
            }
        }
        kuu3183CapturedSetResult
    }
}

private fun kuu3183CapturedSetBox(): String = Kuu3183CapturedSet.bar()

private interface CapturedDecodeContext { val y: String }
private interface CapturedReceiverCodec<T> { fun CapturedDecodeContext.decode(): T? }
private fun <T> capturedReceiverCodec(decode: CapturedDecodeContext.() -> T?): CapturedReceiverCodec<T> = object : CapturedReceiverCodec<T> {
    override fun CapturedDecodeContext.decode(): T? = decode()
}
private fun unitReturnSingletonF() { }
private fun unitReturnSingletonExplicit(): Unit = Unit
private fun <T> unitReturnSingletonIdentity(value: T): T = value
private fun unitReturnSingletonFoo(x: Any) = x.toString()

private fun caseUnitReturnSingleton() {
    val u = Unit
    println(u == Unit)
    println(unitReturnSingletonF() == Unit)
    println(unitReturnSingletonF() === Unit)
    println(run { } == Unit)
    println(listOf(1).forEach { } == Unit)
    println(run { 1; Unit } === Unit)
    println(when (unitReturnSingletonF()) { Unit -> "w"; else -> "e" })
    val x: Any = unitReturnSingletonF()
    println(x is Unit)
    println(x === Unit)
    println(unitReturnSingletonExplicit() === Unit)
    val block: () -> Unit = { }
    println(block() === Unit)
    println(unitReturnSingletonIdentity(unitReturnSingletonF()) === unitReturnSingletonIdentity(Unit))
    println(kotlin.Unit === unitReturnSingletonF())
    val nullable: Any? = unitReturnSingletonF()
    println(nullable === Unit)
    val absent: Any? = null
    println(absent === Unit)
    println(x == 0)
    println(unitReturnSingletonF() != Unit)
    println(unitReturnSingletonF() !== Unit)
    println(Unit === x)
    println(when (x) { Unit -> "boxed"; else -> "other" })
    println(Unit.toString())
    println(unitReturnSingletonFoo(Unit))
}

interface CountSource { val count: Int }
class Counter(var value: Int) : CountSource {
    override val count: Int get() = value
}
interface CountReader { fun read(): Int }
val CountSource.reader: CountReader
    get() = object : CountReader { override fun read(): Int = count }
val CountSource.readerFactory: () -> CountReader
    get() = { object : CountReader { override fun read(): Int = count } }
val CountSource.readCount: () -> Int
    get() = { count }
val CountSource.shadowed: CountReader
    get() = object : CountReader {
        val count: Int get() = 100
        override fun read(): Int = count
    }
fun caseKuu1740CapturedInterfacePropertyReceiver() {
    val counter = Counter(2)
    val source: CountSource = counter
    val reader = source.reader
    val factory = source.readerFactory
    val callback = source.readCount
    val other: CountSource = Counter(7)
    val otherFactory = other.readerFactory
    val otherReader = otherFactory()
    val shadowed = source.shadowed
    val nestedFactory: CountSource.() -> CountReader = {
        val inner: String.() -> CountReader = {
            object : CountReader { override fun read(): Int = count + length }
        }
        inner("xx")
    }
    val nested = source.nestedFactory()
    val localFactory: CountSource.() -> CountReader = {
        val inner: String.() -> CountReader = {
            class Reader : CountReader { override fun read(): Int = count + length }
            Reader()
        }
        inner("xxx")
    }
    val local = source.localFactory()
    println("${reader.read()}:${factory().read()}:${callback()}:${otherReader.read()}:${shadowed.read()}")
    println(nested.read())
    println(local.read())
    counter.value = 9
    println("${reader.read()}:${factory().read()}:${callback()}:${otherReader.read()}:${shadowed.read()}")
    println(nested.read())
    println(local.read())
}

private fun caseCapturedReceiverDispatch() {
    val t: CapturedReceiverCodec<String> = capturedReceiverCodec({ y })
    val ctx = object : CapturedDecodeContext { override val y = "OK" }
    println(with(t) { ctx.decode() })
}

private class PrivateDefaultReceiver {
    fun run() = with("abc") { show() }
    private fun String.show(p: Boolean = false): String = getName() + this
    private fun getName() = "A"
}

private fun casePrivateMemberExtensionDefault() {
    println(PrivateDefaultReceiver().run())
}

private open class EnclosingPrivateDispatch(private val n: String) {
    private fun tag(): String = n
    fun prop(): String = object : EnclosingPrivateDispatch("inner") { fun print() = n }.print()
    fun call(): String = object : EnclosingPrivateDispatch("inner") { fun print() = tag() }.print()
}
private fun caseAnonymousObjectEnclosingPrivate() {
    val x = EnclosingPrivateDispatch("OK")
    println(x.prop())
    println(x.call())
}

private open class InheritedPublicDispatch(val n: String) {
    fun tag(): String = n
    fun foo(): String = object : InheritedPublicDispatch("inner") { fun print() = tag() }.print()
}
private fun caseAnonymousObjectInheritsPublic() { println(InheritedPublicDispatch("OK").foo()) }

lateinit var foo: Any

private class NestedObjectInitializerOwner<T : Any> {
    inner class B(x: T) {
        init { foo = x }
    }

    fun foo(t: T) {
        object { val b: B = B(t) }
    }
}

private fun caseInnerInitializerReadsTopLevelProperty() {
    NestedObjectInitializerOwner<String>().foo("OK")
    println(foo as String)
}

fun caseKuu3183ObjectInitExtensionSet() {
    println(kuu3183CapturedSetBox())
}

private open class CaptureDispatchBase(protected val off: Int) {
    protected fun helper(): Int = 3
}
private class CaptureDispatchDerived : CaptureDispatchBase(10) {
    fun Int.make(): Int {
        val o = object {
            fun read(): Int = off
            fun read2(): Int = helper()
        }
        return this + o.read() + o.read2()
    }
    fun Int.inherited(): Int {
        val o = object : CaptureDispatchBase(1) {
            fun read(): Int = off + this@CaptureDispatchDerived.off
        }
        return this + o.read()
    }
    fun Int.local(): Int {
        class Local { fun read(): Int = off + helper() }
        return this + Local().read()
    }
    fun useMake() { println(2.make()) }
    fun useInherited() { println(2.inherited()) }
    fun useLocal() { println(2.local()) }
}

private fun caseMemberExtensionLocalNominalsCaptureInheritedDispatchOwner() {
    println("[member_extension_local_nominals_capture_inherited_dispatch_owner]")
    CaptureDispatchDerived().useMake()
    CaptureDispatchDerived().useInherited()
    CaptureDispatchDerived().useLocal()
}


private fun caseAnyTypedLocalVarReassignment() {
    var i: Any = 42
    i = 99L
    println(i is Long)
    println(i is Int)
    println(i)
}

private fun buildReceiverLambdaGreeting(action: StringBuilder.() -> Unit): String {
    val sb = StringBuilder()
    sb.action()
    return sb.toString()
}

private fun caseStringBuilderAppendReceiverLambda() {
    val greeting = buildReceiverLambdaGreeting {
        append("Hello")
        append(", ")
        append("World!")
    }
    println(greeting)

    val result = with(StringBuilder()) {
        append("Kotlin ")
        append("is ")
        append("fun")
        toString()
    }
    println(result)
}

private fun caseAnyTypedLocalValWithoutReassignment() {
    val i: Any = 42
    println(i is Int)
    println(i is Long)
}

private fun caseAnyTypedLocalVarMultipleReassignments() {
    var a: Any = "hello"
    println(a is String)
    a = 42
    println(a is Int)
    println(a is String)
    a = 3.14
    println(a is Double)
    println(a is Int)
}

private fun caseAnyTypedLocalVarWithoutInitializer() {
    var i: Any
    i = 42
    println(i is Int)
    println(i is Long)
}

private fun caseNumberTypedLocalVarReassignment() {
    var n: Number = 42
    println(n is Int)
    println(n is Long)
    n = 99L
    println(n is Long)
    println(n is Int)
    println(n)
}

private class JavaLangObjectCastMonitor

private fun javaLangObjectCastBox(): String {
    val obj = JavaLangObjectCastMonitor() as java.lang.Object
    return "OK"
}

private fun javaLangObjectCastAnyControl(): String {
    val obj = JavaLangObjectCastMonitor() as Any
    return "OK"
}

private fun caseJavaLangObjectAndAnyCasts() {
    print(javaLangObjectCastBox())
    print("\n")
    print(javaLangObjectCastAnyControl())
    print("\n")
}

private fun caseSmartcastAnyLocalCharCompoundAssignments() {
    var v: Any = 'C'
    if (v is Char) {
        v++
        println(v)
        println(v.toInt())
        v += 2
        println(v)
        println(v.toInt())
        v--
        println(v)
        println(v.toInt())
    }
}

class MigratedNominalOperatorGenericH
class MigratedNominalOperatorGenericAction { operator fun <T> invoke(value: T): T = value }
val MigratedNominalOperatorGenericH.callback: MigratedNominalOperatorGenericAction get() = MigratedNominalOperatorGenericAction()
private fun caseMigratedNominalOperatorGeneric() { println(MigratedNominalOperatorGenericH().callback<String>("typed")) }

class MigratedNominalOperatorSingletonH
object MigratedNominalOperatorSingletonAction {
    init { println("init") }
    val base = 10
    operator fun invoke(x: Int): Int = base + x
}
val MigratedNominalOperatorSingletonH.callback: MigratedNominalOperatorSingletonAction get() { println("getter"); return MigratedNominalOperatorSingletonAction }
private fun caseMigratedNominalOperatorSingleton() { println(MigratedNominalOperatorSingletonH().callback(1)); println(MigratedNominalOperatorSingletonH().callback(2)) }

class MigratedNominalOperatorSentinelH
class MigratedNominalOperatorSentinelAction { operator fun invoke(): Long = Long.MIN_VALUE }
val MigratedNominalOperatorSentinelH.callback: MigratedNominalOperatorSentinelAction get() = MigratedNominalOperatorSentinelAction()
private fun caseMigratedNominalOperatorSentinel() {
    val absent: MigratedNominalOperatorSentinelH? = null
    val present: MigratedNominalOperatorSentinelH? = MigratedNominalOperatorSentinelH()
    println(absent?.callback())
    println(present?.callback())
}

class MigratedNominalOperatorNarrowLiteralAction { operator fun invoke(x: Byte): Int = 1; operator fun invoke(x: String): Int = 2 }
class MigratedNominalOperatorNarrowLiteralH(val callback: MigratedNominalOperatorNarrowLiteralAction)
private fun caseMigratedNominalOperatorNarrowLiteral() { println(MigratedNominalOperatorNarrowLiteralH(MigratedNominalOperatorNarrowLiteralAction()).callback(1)) }

class MigratedNominalOperatorClassExtensionH(val seed: Int)
open class MigratedNominalOperatorClassExtensionAction(val base: Int) { open operator fun invoke(x: Int): Int = base + x }
class MigratedNominalOperatorClassExtensionDoubleAction(base: Int): MigratedNominalOperatorClassExtensionAction(base) { override operator fun invoke(x: Int): Int = (base + x) * 2 }
open class MigratedNominalOperatorClassExtensionProvider { open val MigratedNominalOperatorClassExtensionH.callback: MigratedNominalOperatorClassExtensionAction get() = MigratedNominalOperatorClassExtensionAction(seed) }
class MigratedNominalOperatorClassExtensionImpl: MigratedNominalOperatorClassExtensionProvider() {
    override val MigratedNominalOperatorClassExtensionH.callback: MigratedNominalOperatorClassExtensionAction get() = MigratedNominalOperatorClassExtensionDoubleAction(seed + 1)
}
private fun caseMigratedNominalOperatorClassExtension() { val provider: MigratedNominalOperatorClassExtensionProvider = MigratedNominalOperatorClassExtensionImpl(); with(provider) { println(MigratedNominalOperatorClassExtensionH(8).callback(2)) } }

class MigratedNominalOperatorInterfaceExtensionH(val seed: Int)
open class MigratedNominalOperatorInterfaceExtensionAction(val base: Int) { open operator fun invoke(x: Int): Int = base + x }
class MigratedNominalOperatorInterfaceExtensionDoubleAction(base: Int): MigratedNominalOperatorInterfaceExtensionAction(base) { override operator fun invoke(x: Int): Int = (base + x) * 2 }
interface MigratedNominalOperatorInterfaceExtensionProvider { val MigratedNominalOperatorInterfaceExtensionH.callback: MigratedNominalOperatorInterfaceExtensionAction }
class MigratedNominalOperatorInterfaceExtensionImpl: MigratedNominalOperatorInterfaceExtensionProvider {
    override val MigratedNominalOperatorInterfaceExtensionH.callback: MigratedNominalOperatorInterfaceExtensionAction get() = MigratedNominalOperatorInterfaceExtensionDoubleAction(seed + 1)
}
private fun caseMigratedNominalOperatorInterfaceExtension() { val provider: MigratedNominalOperatorInterfaceExtensionProvider = MigratedNominalOperatorInterfaceExtensionImpl(); with(provider) { println(MigratedNominalOperatorInterfaceExtensionH(8).callback(2)) } }

private interface NominalInvokeInterface

private operator fun NominalInvokeInterface.invoke(): String = "OK"

private class NominalInvokeClass : NominalInvokeInterface

private object NominalInvokeHolder {
    val value = NominalInvokeClass()
}

private fun NominalInvokebox(): String =
    NominalInvokeHolder?.value()!!

private fun caseUpstreamObjectPropertyInvoke() {
    println(NominalInvokebox())
}

private interface NominalInvokeInvokeTarget
private operator fun NominalInvokeInvokeTarget.invoke(): String = "extension"
private class NominalInvokeExtensionTarget : NominalInvokeInvokeTarget

private class NominalInvokeMemberTarget : NominalInvokeInvokeTarget {
    operator fun invoke(): String = "member"
}

private class NominalInvokeInapplicableMemberTarget : NominalInvokeInvokeTarget {
    operator fun invoke(value: Int): String = "member:$value"
}
private operator fun NominalInvokeInapplicableMemberTarget.invoke(): String = "specific-extension"

private class NominalInvokeMemberPropertyHolder(val value: NominalInvokeMemberTarget)
private class NominalInvokeFallbackPropertyHolder(val value: NominalInvokeInapplicableMemberTarget)
private class NominalInvokeNullablePropertyHolder(val value: NominalInvokeExtensionTarget)

private var NominalInvokegetterReads = 0
private class NominalInvokeGetterPropertyHolder {
    val value: NominalInvokeExtensionTarget
        get() {
            NominalInvokegetterReads++
            return NominalInvokeExtensionTarget()
        }
}

private object NominalInvokeObjectPropertyHolder {
    val value = NominalInvokeExtensionTarget()
}

private class NominalInvokeExtensionDispatcher {
    operator fun NominalInvokeExtensionTarget.invoke(): String = "dispatch-extension"
}
private fun NominalInvokenullableCall(holder: NominalInvokeNullablePropertyHolder?): String? = holder?.value()
private fun NominalInvokelocalCallControl(): String {
    val value: NominalInvokeInvokeTarget = NominalInvokeExtensionTarget()
    return value()
}
private fun NominalInvokeexplicitInvokeControl(): String = NominalInvokeObjectPropertyHolder.value.invoke()
private fun NominalInvokepropertyReadControl(): String = if (NominalInvokeObjectPropertyHolder.value is NominalInvokeInvokeTarget) "OK" else "FAIL"
private fun NominalInvokedispatchExtensionCall(): String = with(NominalInvokeExtensionDispatcher()) { NominalInvokeObjectPropertyHolder.value() }

private fun caseNominalExtensionPropertyInvoke() {
    println(NominalInvokeObjectPropertyHolder.value())
    println(NominalInvokeMemberPropertyHolder(NominalInvokeMemberTarget()).value())
    println(NominalInvokeFallbackPropertyHolder(NominalInvokeInapplicableMemberTarget()).value())
    println(NominalInvokenullableCall(null))
    println(NominalInvokenullableCall(NominalInvokeNullablePropertyHolder(NominalInvokeExtensionTarget())))
    println(NominalInvokelocalCallControl())
    println(NominalInvokeexplicitInvokeControl())
    println(NominalInvokepropertyReadControl())
    println(NominalInvokedispatchExtensionCall())
    println(NominalInvokeGetterPropertyHolder().value())
    println("getters:$NominalInvokegetterReads")
}

private class NominalInvokeBar {
    inline operator fun invoke(f: () -> String) { f() }
}

private class NominalInvokeBaz

private class NominalInvokeFoo {
    val bar = NominalInvokeBar()
    val baz = NominalInvokeBaz()
}

private inline operator fun NominalInvokeBaz.invoke(f: () -> String) { f() }

private fun NominalInvoketestMember(foo: NominalInvokeFoo): String {
    foo.bar { return "member" }
    return "Fail-member"
}

private fun NominalInvoketestExtension(foo: NominalInvokeFoo): String {
    foo.baz { return "extension" }
    return "Fail-extension"
}

private fun caseInlinePropertyInvokeNonLocalReturn() {
    println(NominalInvoketestMember(NominalInvokeFoo()))
    println(NominalInvoketestExtension(NominalInvokeFoo()))
}

class Box<T>(var value: T)
class Action<T> { operator fun invoke(value: T): T = value }
var reads = 0
val <T> Box<T>.read: () -> T get() { reads++; return { value } }
val <T> Box<T>.callback: Action<T> get() = Action<T>()
val <T> Box<T>.apply: (Box<T>.() -> Unit) -> Int get() = { block -> block(this); 42 }
val <T> T.echo: () -> T get() = { this }
val <T : Any> Box<T>.bounded: T get() = value
val <T> Box<T>.whereRead: () -> T where T : Any get() = { value }
var <T> Box<T>.entry: T get() = value; set(v) { value = v }
val <T> Box<T>.item get() = value
val <T> Box<T>.transform: (T) -> T get() = { it }
class Provider<S>(val prefix: S) {
    val <T> Box<T>.prefixed: () -> S get() = { prefix }
    fun use(box: Box<Int>): S = box.prefixed()
}
class BoundedProvider<S> {
    val <T : S> Box<T>.boundRead: () -> T get() = { value }
}
fun <U> identity(value: U): U = value
inline val <reified T> T.kind: (Any) -> Boolean get() = { it is T }
inline fun <reified U> makeKind(value: U): () -> Boolean = { value.kind(1) }
inline val <reified T> T.nullableKind: (Any?) -> Boolean get() = { it is T }
inline fun <reified U> makeNullableKind(value: U?): (Any?) -> Boolean = value.nullableKind
inline fun <reified U> makeNestedNullableKind(value: U?): (Any?) -> Boolean = { value.nullableKind(it) }
class DeferredAction<S>(val result: S) { operator fun invoke(): S = result }
class DelayedProvider<S>(val result: S) {
    val <T> Box<T>.action: DeferredAction<S> get() = DeferredAction(result)
    fun later(box: Box<Int>): () -> S = { box.action() }
}
class Shadow<T> {
    val <T> Box<T>.shadowed: () -> T get() = { identity<T>(value) }
    fun use(box: Box<String>): String = box.shadowed()
}

class TextBuffer : Appendable {
    private var contents = ""

    override fun append(value: Char): Appendable {
        contents += value.toString()
        return this
    }

    override fun append(value: CharSequence?): Appendable {
        contents += value ?: "null"
        return this
    }

    override fun append(value: CharSequence?, startIndex: Int, endIndex: Int): Appendable {
        val text = value?.toString() ?: "null"
        contents += text.substring(startIndex, endIndex)
        return this
    }

    override fun toString(): String = contents
}

fun <A : Appendable> appendThroughInterface(buffer: A) {
    buffer.append("interface")
}

private fun caseStaticStdlibGenericInterfaceDispatch() {
    println(emptyList<Int>().toTypedArray().size)
    println(listOf(1).map { it + 1 }.toTypedArray()[0])
    println(arrayOf(3, 1, 4, 2).maxBy { -it })

    val target = mutableMapOf<Int, Int>()
    target[0] = 1
    println(target[0])

    val buffer = TextBuffer()
    appendThroughInterface(buffer)
    println(buffer.toString())
}

private fun caseInlineAssociatePrimitivePairBoxing() {
    println('a' to 'b')
    println(true to false)
    println(1.0f to 2.0f)
    println(1.0 to 2.0)
    println("ab".associate { it to 1 })
    println(charArrayOf('a').associate { it.toString() to it })
    println(booleanArrayOf(true).associate { it.toString() to it })
    println(floatArrayOf(1.0f).associate { it.toString() to it })
    val doubles: List<Double?> = listOf(null, -0.0, 1.5)
    println(doubles.map { it to 1 })
    val chars: List<Char?> = listOf(null, 'a')
    println(chars.map { it to 1 })
    val bytes = byteArrayOf(7).associate { it.toString() to it }
    println(bytes)
    println(bytes["7"] is Byte)
    val shorts = shortArrayOf(9).associate { it.toString() to it }
    println(shorts)
    println(shorts["9"] is Short)
}

private fun caseMigratedGenericExtensionCallback() {
    val text = Box("typed")
    println(text.read())
    val integers = Box(8)
    println(integers.read())
    println(integers.callback(2))
    println(text.callback("nominal"))
    val block: Box<Int>.() -> Unit = { println(value) }
    println(integers.apply(block))
    println("echo".echo())
    println(9.echo())
    println(text.bounded)
    println(text.whereRead())
    text.entry = "changed"
    println(text.entry)
    println(text.read())
    println(text.transform("identity"))
    println(Provider("prefix").use(integers))
    println(Shadow<Int>().use(text))
    val absent: Box<String>? = null
    val present: Box<String>? = text
    println(absent?.read())
    println("reads:$reads")
    println(present?.read())
    println("reads:$reads")
    val inferred: String = text.item
    println(inferred)
    with(Provider("direct")) { println(Box(1).prefixed()) }
    with(BoundedProvider<String>()) { println(Box("bound").boundRead()) }
    println(1.kind(1))
    println(1.kind("x"))
    println(makeKind(1)())
    println(makeKind("x")())
    val nullableKind = makeNullableKind<String>(null)
    println(nullableKind(null))
    println(nullableKind("x"))
    println(nullableKind(1))
    val nestedNullableKind = makeNestedNullableKind<String>(null)
    println(nestedNullableKind(null))
    println(nestedNullableKind("x"))
    println(nestedNullableKind(1))
    println(DelayedProvider("captured").later(Box(1))())
}

class MigratedScopePriorityAnyH
val MigratedScopePriorityAnyH.apply: (Any) -> Int get() = { 42 }
private fun caseMigratedScopePriorityAny() { println(MigratedScopePriorityAnyH().apply {}) }

fun interface MigratedScopePrioritySamAction { fun run() }
class MigratedScopePrioritySamH
val MigratedScopePrioritySamH.apply: (MigratedScopePrioritySamAction) -> Int get() = { 42 }
fun <T> perform(action: () -> T): T = action()
fun <T> identityUnitCallback(value: T): T = value

private fun caseGenericUnitCallbackCoercion() {
    var number = 0
    val block: () -> Unit = { perform { number++ } }
    block()
    println("count=$number")
    val integer: Int = perform { 42 }
    println("value=$integer")
    val plain: () -> Unit = { 123 }
    println(plain() == Unit)
    try {
        val invalid: Any = identityUnitCallback<Any>(42)
        println(invalid as Unit)
    } catch (e: ClassCastException) {
        println("wrong type")
    }
}

fun interface NominalSamAction { fun run(): String }
fun interface Other { fun run(): String }
fun interface CallableAction : () -> String
fun interface SuspendedAction { suspend fun run(): String }
fun interface SuspendedCallableAction : suspend () -> String

fun target(): String = "ok"
suspend fun suspendTarget(): String = "ok"
fun action(f: NominalSamAction): Any = f
fun other(f: Other): Any = f
fun callable(f: CallableAction): Any = f
fun suspended(f: SuspendedAction): Any = f
fun suspendedCallable(f: SuspendedCallableAction): Any = f

private fun caseNominalSamCallableReferenceTypes() {
    val sam = action(::target)
    val same = action(::target)
    val different = other(::target)
    val raw: Any = ::target
    val directLambda: Any = { "ok" }
    val lambdaSam = action { "ok" }
    val functionSam = callable(::target)
    println(sam is Function0<*>)
    println(sam is NominalSamAction)
    println(sam is Other)
    println(raw is Function0<*>)
    println(raw is NominalSamAction)
    println(directLambda is Function0<*>)
    println(lambdaSam is Function0<*>)
    println(lambdaSam is NominalSamAction)
    println(functionSam is Function0<*>)
    println(functionSam is CallableAction)
    println(sam == same)
    println(sam.hashCode() == same.hashCode())
    println(sam == different)
    println(sam == raw)
    val suspendSam = suspended(::suspendTarget)
    val suspendFunctionSam = suspendedCallable(::suspendTarget)
    val suspendRef: Any = ::suspendTarget
    println(suspendSam is Function1<*, *>)
    println(suspendSam is SuspendedAction)
    println(suspendFunctionSam is Function1<*, *>)
    println(suspendFunctionSam is SuspendedCallableAction)
    println(suspendRef is Function1<*, *>)
}

// KUU-3190: receiver arguments on fun-interface SAM methods must reach the wrapper implementation.
fun interface SamWithReceiverAndArgument {
    fun Int.accept(value: String): String
}

val samWithReceiverAndArgument = SamWithReceiverAndArgument { value: String -> "OK" }

fun argumentReceiverResult(): String = with(samWithReceiverAndArgument) {
    1.accept("")
}

fun interface DelegatedReceiver {
    fun String.print(): String
}

class DelegatedReceiverAdapter(base: DelegatedReceiver) : DelegatedReceiver by base

fun delegatedReceiverResult(): String = with(DelegatedReceiverAdapter(DelegatedReceiver { this })) {
    "OK".print()
}

fun interface ReceiverWithExtensionProperty {
    fun Int.accept(): String
}

val Int.acceptance: String
    get() = "OK"

val receiverWithExtensionProperty = ReceiverWithExtensionProperty { acceptance }

fun extensionPropertyReceiverResult(): String = with(receiverWithExtensionProperty) {
    1.accept()
}

fun interface ReceiverFunction {
    fun String.foo(): String
}

val receiverFunction = ReceiverFunction { this }

fun useReceiverFunction(value: String, function: ReceiverFunction): String = with(function) {
    value.foo()
}

fun receiverFunctionResult(): String {
    val first = with(receiverFunction) { "OK".foo() }
    if (first != "OK") return "failed 1"
    return useReceiverFunction("O") { this + "K" }
}

private fun caseSamReceiverDispatch() {
    println(argumentReceiverResult())
    println(delegatedReceiverResult())
    println(extensionPropertyReceiverResult())
    println(receiverFunctionResult())
}

private fun caseMigratedScopePrioritySam() { println(MigratedScopePrioritySamH().apply {}) }

class MigratedScopePriorityNominalFunctionH
val MigratedScopePriorityNominalFunctionH.apply: (Function0<Unit>) -> Int get() = { 42 }
private fun caseMigratedScopePriorityNominalFunction() { println(MigratedScopePriorityNominalFunctionH().apply {}) }

class MigratedScopePriorityFunctionSupertypeH
val MigratedScopePriorityFunctionSupertypeH.apply: (Function<Unit>) -> Int get() = { 42 }
private fun caseMigratedScopePriorityFunctionSupertype() { println(MigratedScopePriorityFunctionSupertypeH().apply {}) }

class MigratedScopePriorityFunctionReferenceSupertypeH
fun migratedScopePriorityFunctionReferenceSupertypeConsume(h: MigratedScopePriorityFunctionReferenceSupertypeH) { println(7) }
val MigratedScopePriorityFunctionReferenceSupertypeH.let: (KFunction<Unit>) -> Int get() = { 42 }
private fun caseMigratedScopePriorityFunctionReferenceSupertype() { println(MigratedScopePriorityFunctionReferenceSupertypeH().let(::migratedScopePriorityFunctionReferenceSupertypeConsume)) }

class MigratedScopePriorityCallableReferenceSupertypeH
fun migratedScopePriorityCallableReferenceSupertypeConsume(h: MigratedScopePriorityCallableReferenceSupertypeH) { println(7) }
val MigratedScopePriorityCallableReferenceSupertypeH.let: (KCallable<Unit>) -> Int get() = { 42 }
private fun caseMigratedScopePriorityCallableReferenceSupertype() { println(MigratedScopePriorityCallableReferenceSupertypeH().let(::migratedScopePriorityCallableReferenceSupertypeConsume)) }

class MigratedScopePriorityCallableReferenceH
fun migratedScopePriorityCallableReferenceConsume(h: MigratedScopePriorityCallableReferenceH) { println(7) }
val MigratedScopePriorityCallableReferenceH.let: (() -> Unit) -> Int get() = { 42 }
private fun caseMigratedScopePriorityCallableReference() { MigratedScopePriorityCallableReferenceH().let(::migratedScopePriorityCallableReferenceConsume) }

class MigratedScopePriorityBoundReferenceH
class MigratedScopePriorityBoundReferenceConsumer { fun migratedScopePriorityBoundReferenceConsume(h: MigratedScopePriorityBoundReferenceH) { println(7) } }
val MigratedScopePriorityBoundReferenceH.let: (() -> Unit) -> Int get() = { 42 }
private fun caseMigratedScopePriorityBoundReference() { val consumer = MigratedScopePriorityBoundReferenceConsumer(); MigratedScopePriorityBoundReferenceH().let(consumer::migratedScopePriorityBoundReferenceConsume) }

class MigratedScopePriorityUnboundReferenceH { fun migratedScopePriorityUnboundReferenceConsume() { println(7) } }
val MigratedScopePriorityUnboundReferenceH.let: (() -> Unit) -> Int get() = { 42 }
private fun caseMigratedScopePriorityUnboundReference() { MigratedScopePriorityUnboundReferenceH().let(MigratedScopePriorityUnboundReferenceH::migratedScopePriorityUnboundReferenceConsume) }

class MigratedScopePriorityMemberLocalH { val apply: (MigratedScopePriorityMemberLocalH.() -> Unit) -> Int get() = { 42 } }
private fun caseMigratedScopePriorityMemberLocal() {
    fun MigratedScopePriorityMemberLocalH.apply(block: MigratedScopePriorityMemberLocalH.() -> Unit): Int = 99
    println(MigratedScopePriorityMemberLocalH().apply {})
}

class MigratedScopePriorityExplicitTypeArgumentsH(val seed: Int) { val apply: (MigratedScopePriorityExplicitTypeArgumentsH.() -> Unit) -> Int get() = { 42 } }
private fun caseMigratedScopePriorityExplicitTypeArguments() { println(MigratedScopePriorityExplicitTypeArgumentsH(8).apply<MigratedScopePriorityExplicitTypeArgumentsH> {}.seed) }

class MigratedScopePriorityDirectReceiverH(val seed: Int)
val MigratedScopePriorityDirectReceiverH.apply: (MigratedScopePriorityDirectReceiverH.() -> Unit) -> Int get() = { block ->
    val action: MigratedScopePriorityDirectReceiverH.() -> Unit = { println(seed) }
    action()
    42
}
private fun caseMigratedScopePriorityDirectReceiver() { println(MigratedScopePriorityDirectReceiverH(8).apply {}) }

class MigratedScopePriorityPrivateImplicitH(val seed: Int)
class MigratedScopePriorityPrivateImplicitScope { private val apply: MigratedScopePriorityPrivateImplicitH.(MigratedScopePriorityPrivateImplicitH.() -> Unit) -> Int = { 42 } }
private fun caseMigratedScopePriorityPrivateImplicit() { with(MigratedScopePriorityPrivateImplicitScope()) { println(MigratedScopePriorityPrivateImplicitH(8).apply {}.seed) } }

var getterReads = 0
class Holder(val seed: Int)
val Holder.apply: ((Int) -> Int) -> Int get() {
    getterReads++
    return { transform -> transform(seed) }
}
val Holder.let: ((Int) -> Int) -> Int get() = { transform -> transform(seed) }

class Both(val seed: Int)
val Both.apply: (Both.() -> Unit) -> Int get() = { block -> block(); 16 }

class SameTier(val seed: Int)
val SameTier.apply: (SameTier.() -> Unit) -> Int get() = { 11 }
fun SameTier.apply(block: SameTier.() -> Unit): Int { block(); return 99 }

class WrongArity(val seed: Int)
val WrongArity.apply: () -> Int get() = { 16 }
class WrongInput(val seed: Int)
val WrongInput.apply: (Int) -> Int get() = { 16 }
class WrongLambdaArity(val seed: Int)
val WrongLambdaArity.apply: ((Int, Int) -> Unit) -> Int get() = { 16 }

class Direct(val seed: Int) {
    val apply: ((Int) -> Int) -> Int get() = { transform -> transform(seed) }
}
class PrivateMember(val seed: Int) {
    private val apply: (PrivateMember.() -> Unit) -> Int get() = { 16 }
}

private fun caseMigratedScopeCallbackPriority() {
    val holder = Holder(8)
    println(holder.apply { it * 2 })
    println("getters:$getterReads")
    println(holder.let { it + 3 })
    println(Both(4).apply { println(seed) })
    println(SameTier(5).apply { println(seed) })
    println(WrongArity(6).apply { }.seed)
    println(WrongInput(7).apply { }.seed)
    println(WrongLambdaArity(8).apply { }.seed)
    println(Direct(9).apply { it * 2 })
    println(PrivateMember(10).apply { }.seed)
    val absent: Holder? = null
    println(absent?.apply { it * 2 })
    println("getters:$getterReads")
    val present: Holder? = Holder(12)
    println(present?.apply { it + 1 })
    println("getters:$getterReads")
    val apply: Holder.((Int) -> Int) -> Int = { transform -> transform(seed) + 1 }
    println(holder.apply { it * 2 })
    val unrelated: WrongArity.() -> Int = { 30 }
    fun local() {
        val apply = unrelated
        println(WrongArity(6).apply { }.seed)
    }
    local()
}


fun migratedOuterLocalCaptureBox(): String {
    var s: Any? = null
    var log = ""
    for (t in arrayOf("1", "2", "3")) {
        class C {
            inner class D {
                fun foo() = t
            }
        }
        if (s == null) s = C()
        log += (s as C).D().foo()
    }
    return log
}
private fun caseMigratedOuterLocalCapture() { print(migratedOuterLocalCaptureBox()) }



class MigratedNominalCallbackHolder(val seed: Int)
var getterCount = 0
open class MigratedNominalCallbackAction(val base: Int) {
    open operator fun invoke(x: Int = 3): Int = base + x
    operator fun invoke(prefix: String, x: Int): String = prefix + (base + x)
}
class DoubleAction(base: Int) : MigratedNominalCallbackAction(base) {
    override operator fun invoke(x: Int): Int = (base + x) * 2
}
interface Callback { operator fun invoke(x: Int): Int }
class InterfaceAction(val base: Int) : Callback {
    override operator fun invoke(x: Int): Int = base + x
}
val MigratedNominalCallbackHolder.callback: MigratedNominalCallbackAction get() { getterCount++; return MigratedNominalCallbackAction(seed) }
val MigratedNominalCallbackHolder.virtual: MigratedNominalCallbackAction get() = DoubleAction(seed)
val MigratedNominalCallbackHolder.viaInterface: Callback get() = InterfaceAction(seed)
class MemberHolder(val callback: MigratedNominalCallbackAction)
class GetterHolder(val seed: Int) { val callback: MigratedNominalCallbackAction get() = MigratedNominalCallbackAction(seed) }
open class BaseHolder { open val callback: MigratedNominalCallbackAction get() = MigratedNominalCallbackAction(1) }
class DerivedHolder : BaseHolder() { override val callback: MigratedNominalCallbackAction get() = MigratedNominalCallbackAction(20) }
interface PropertyHolder { val callback: MigratedNominalCallbackAction }
class PropertyImpl : PropertyHolder { override val callback: MigratedNominalCallbackAction get() = MigratedNominalCallbackAction(30) }
class GenericAction<T>(val value: T) { operator fun invoke(): T = value }
class GenericOwner<T>(val value: T) { val callback: GenericAction<T> get() = GenericAction(value) }
var sharedAction = MigratedNominalCallbackAction(1)
val MigratedNominalCallbackHolder.shared: MigratedNominalCallbackAction get() = sharedAction
fun replaceAction(): Int { sharedAction = MigratedNominalCallbackAction(100); return 2 }
fun migratedNominalCallbackReceiver(): MigratedNominalCallbackHolder { println("receiver"); return MigratedNominalCallbackHolder(10) }
val MigratedNominalCallbackHolder.ordered: MigratedNominalCallbackAction get() { println("getter"); return MigratedNominalCallbackAction(seed) }
fun migratedNominalCallbackArgument(): Int { println("argument"); return 2 }
class VariadicAction(val base: Int) {
    operator fun invoke(vararg values: Int): Int {
        var total = base
        for (value in values) total += value
        return total
    }
}
val MigratedNominalCallbackHolder.variadic: VariadicAction get() = VariadicAction(seed)
class ExtensionScopeOwner(val seed: Int)
class BlockAction(val seed: Int) {
    operator fun invoke(block: ExtensionScopeOwner.() -> Unit): Int {
        ExtensionScopeOwner(seed).block()
        return 42
    }
}
val ExtensionScopeOwner.apply: BlockAction get() = BlockAction(seed)
class MemberScopeOwner(val seed: Int) { val apply: BlockAction get() = BlockAction(seed) }
val MigratedNominalCallbackHolder.throwing: MigratedNominalCallbackAction get() { println("throwing-getter"); throw IllegalStateException("getter") }
fun failingArgument(): Int { println("throwing-argument"); throw IllegalStateException("argument") }
class ThrowingAction { operator fun invoke(): Int = throw IllegalArgumentException("invoke") }
val MigratedNominalCallbackHolder.failure: ThrowingAction get() = ThrowingAction()
class PairAction { operator fun invoke(a: Int, b: Int): Int = a * 10 + b }
val MigratedNominalCallbackHolder.pair: PairAction get() = PairAction()
fun nullableDouble(value: Double?): String = value.toString()

private fun caseCallableReferenceBoxedArguments() {
    val anyReference: (Any) -> String = Any::toString
    println(anyReference(true))
    println(anyReference(false))
    println(anyReference('A'))
    println(anyReference(1.5f))
    println(anyReference(2.5))
    val boxedBoolean: Any = true
    println(anyReference(boxedBoolean))
    val bound: () -> String = boxedBoolean::toString
    println(bound())

    val doubleReference: (Double?) -> String = Double?::toString
    val boxedDouble: Double? = -0.0
    println(doubleReference(null))
    println(doubleReference(-0.0))
    println(doubleReference(boxedDouble))
    println(nullableDouble(-0.0))
    val lambda: (Double?) -> String = { it.toString() }
    println(lambda(-0.0))
}

private fun caseMigratedNominalCallback() {
    println(MigratedNominalCallbackHolder(10).callback(2))
    println("getters:" + getterCount)
    println(MigratedNominalCallbackHolder(10).callback())
    println(MigratedNominalCallbackHolder(10).callback(x = 4))
    println(MigratedNominalCallbackHolder(10).callback(prefix = "sum:", x = 5))
    println(MigratedNominalCallbackHolder(10).virtual(2))
    println(MigratedNominalCallbackHolder(10).virtual())
    println(MigratedNominalCallbackHolder(10).viaInterface(3))
    println(MemberHolder(MigratedNominalCallbackAction(4)).callback(2))
    println(GetterHolder(5).callback(2))
    val base: BaseHolder = DerivedHolder()
    println(base.callback(2))
    val iface: PropertyHolder = PropertyImpl()
    println(iface.callback(2))
    println(GenericOwner("generic").callback())
    val absent: MigratedNominalCallbackHolder? = null
    println(absent?.callback(migratedNominalCallbackArgument()))
    println("getters:" + getterCount)
    val present: MigratedNominalCallbackHolder? = MigratedNominalCallbackHolder(6)
    println(present?.callback(2))
    println("getters:" + getterCount)
    println(MigratedNominalCallbackHolder(0).shared(replaceAction()))
    println(migratedNominalCallbackReceiver().ordered(migratedNominalCallbackArgument()))
    println(MigratedNominalCallbackHolder(10).variadic(1, 2, 3))
    println(MigratedNominalCallbackHolder(10).variadic(*intArrayOf(4, 5)))
    println(ExtensionScopeOwner(8).apply { println(seed) })
    fun MemberScopeOwner.apply(block: ExtensionScopeOwner.() -> Unit): Int = 99
    println(MemberScopeOwner(9).apply { println(seed) })
    try { MigratedNominalCallbackHolder(10).throwing(migratedNominalCallbackArgument()) } catch (e: IllegalStateException) { println(e.message) }
    try { MigratedNominalCallbackHolder(10).callback(failingArgument()) } catch (e: IllegalStateException) { println(e.message) }
    println("getters:" + getterCount)
    try { MigratedNominalCallbackHolder(10).failure() } catch (e: IllegalArgumentException) { println(e.message) }
    var first = 1
    fun mutate(): Int { first = 9; return 2 }
    println(MigratedNominalCallbackHolder(10).pair(first, mutate()))
}



val <T> T.migratedGenericBoundaryNullableAccept: (T) -> String get() = { "property" }
@JvmInline value class NullableRefValue(val ref: NullableRefPayloadHolder)
class NullableRefPayloadHolder(val name: String)

fun checkNullableRefValue(v: NullableRefValue?, expected: NullableRefPayloadHolder) {
    println(v == null)
    println(v?.ref?.name)
    println(v?.ref === expected)
    println(v?.ref === v?.ref)
    if (v != null) {
        println(v.ref.name)
        println(v.ref === expected)
        println(v!!.ref === expected)
    }
}

private fun caseNullableReferenceBackedValueClass() {
    val payload = NullableRefPayloadHolder("shared")
    val value: NullableRefValue = NullableRefValue(payload)
    println(value.ref.name)
    println(value.ref === payload)
    checkNullableRefValue(value, payload)
    checkNullableRefValue(null, payload)
    val erased: Any = value
    println((erased as? NullableRefValue)?.ref?.name)
    println((erased as? NullableRefValue)?.ref === payload)
}

private fun caseMigratedGenericBoundaryNullable() { val x: String? = null; println(x.migratedGenericBoundaryNullableAccept(null)) }

class MigratedGenericBoundaryOwnerBox<T>(val value: T)
class MigratedGenericBoundaryOwnerToken<X>(val value: X)
class MigratedGenericBoundaryOwnerP<S>(val s: S) {
    val <T> MigratedGenericBoundaryOwnerBox<T>.migratedGenericBoundaryOwnerAccept: (MigratedGenericBoundaryOwnerToken<S>) -> String get() = { "property" }
    fun use(b: MigratedGenericBoundaryOwnerBox<Int>): String = b.migratedGenericBoundaryOwnerAccept(MigratedGenericBoundaryOwnerToken(s))
}
private fun caseMigratedGenericBoundaryOwner() { println(MigratedGenericBoundaryOwnerP("ok").use(MigratedGenericBoundaryOwnerBox(1))) }

class MigratedGenericBoundaryObjectBox<T>(val value: T)
private fun caseMigratedGenericBoundaryObject() { val p = object {
    val <T> MigratedGenericBoundaryObjectBox<T>.migratedGenericBoundaryObjectRead: () -> T get() = { value }
    fun use(b: MigratedGenericBoundaryObjectBox<String>): String = b.migratedGenericBoundaryObjectRead()
}; println(p.use(MigratedGenericBoundaryObjectBox("ok"))) }

val <T : Comparable<T>> ClosedRange<T>.migratedGenericBoundaryRangeAccept: (T) -> String get() = { "ok" }
private fun caseMigratedGenericBoundaryRange() { println((1..3).migratedGenericBoundaryRangeAccept(2)) }

inline val <reified T> T.migratedGenericBoundaryReifiedKind: (Any) -> Boolean get() = { it is T }
private fun caseMigratedGenericBoundaryReified() { println(1.migratedGenericBoundaryReifiedKind(1)); println(1.migratedGenericBoundaryReifiedKind("x")) }

val <reified T> T.migratedGenericBoundaryAccessorInlineKind: (Any) -> Boolean
    inline get() = { it is T }
private fun caseMigratedGenericBoundaryAccessorInline() { println(1.migratedGenericBoundaryAccessorInlineKind(1)); println(1.migratedGenericBoundaryAccessorInlineKind("x")) }

inline val <reified T> T.migratedGenericBoundaryReifiedDNNKind: (Any?) -> Boolean get() = { it is T }
fun <U> migratedGenericBoundaryReifiedDNNErased(u: U & Any): Boolean = u.migratedGenericBoundaryReifiedDNNKind(1)
inline fun <reified U> migratedGenericBoundaryReifiedDNNTyped(u: U & Any): (Any?) -> Boolean = { u.migratedGenericBoundaryReifiedDNNKind(it) }
private fun caseMigratedGenericBoundaryReifiedDNN() {
    println(migratedGenericBoundaryReifiedDNNErased("x")); println(migratedGenericBoundaryReifiedDNNErased(1))
    val p = migratedGenericBoundaryReifiedDNNTyped<String?>("x")
    println(p(null)); println(p("x")); println(p(1))
}

inline val <reified T> T.migratedGenericBoundaryReifiedNothingKind: (Any?) -> Boolean get() = { it is T }
private fun caseMigratedGenericBoundaryReifiedNothing() { println(null.migratedGenericBoundaryReifiedNothingKind(null)); println(null.migratedGenericBoundaryReifiedNothingKind(1)); println(null.migratedGenericBoundaryReifiedNothingKind("x")) }



var events = ""
var getters = 0
class MigratedDirectExtensionHolder(var seed: Int)
val MigratedDirectExtensionHolder.callback: () -> Int
    get() { getters++; return { seed } }
val MigratedDirectExtensionHolder.add: (Int) -> Int
    get() { events += "getter;"; return { value -> seed + value } }
val MigratedDirectExtensionHolder.action: String.() -> Int
    get() = { seed + length }
val MigratedDirectExtensionHolder.runCallback: ((Int) -> Int) -> Int
    get() = { transform -> transform(seed) }
class MigratedDirectExtensionBox<T>(val value: T) {
    val String.read: () -> T get() = { value }
    fun readValue(): T = "".read()
}
class Member {
    val callback: () -> Int = { 20 }
}
val Member.callback: () -> Int get() = { 9 }
class Method {
    fun callback(): Int = 99
}
val Method.callback: () -> Int get() = { 7 }
class Overloaded { fun callback(value: Int): Int = value }
val Overloaded.callback: () -> Int get() = { 7 }
open class Base {
    open val Int.callback: () -> Int get() = { this + 10 }
    fun use(): Int = 2.callback()
}
class Derived : Base() {
    override val Int.callback: () -> Int get() = { this + 20 }
}
interface MigratedDirectExtensionProvider {
    val Int.callback: () -> Int
    fun use(): Int = 2.callback()
}
class Concrete : MigratedDirectExtensionProvider {
    override val Int.callback: () -> Int get() = { this + 20 }
}
fun doubled(value: Int): Int = value * 2
fun receiver(): MigratedDirectExtensionHolder { events += "receiver;"; return MigratedDirectExtensionHolder(4) }
fun argument(): Int { events += "arg;"; return 5 }
private fun caseMigratedDirectExtensionCallback() {
    val holder = MigratedDirectExtensionHolder(7)
    println(holder.callback())
    holder.seed = 8
    println(holder.callback())
    println("getters:$getters")
    println(receiver().add(argument()))
    println(events)
    println(holder.action("abc"))
    println(holder.runCallback { it * 2 })
    println(holder.runCallback(::doubled))
    println(MigratedDirectExtensionBox("typed").readValue())
    println(MigratedDirectExtensionBox(42).readValue())
    println(Member().callback())
    println(Method().callback())
    println(Overloaded().callback())
    println(Derived().use())
    println(Concrete().use())
    val absent: MigratedDirectExtensionHolder? = null
    events = ""
    println(absent?.add(argument()))
    println("absent:$events")
    val present: MigratedDirectExtensionHolder? = holder
    println(present?.action("xy"))
    println(present?.callback())
}


@OptIn(ExperimentalContextParameters::class)
private fun caseContextHelperArity() {
    val result = context("context-ok") { contextOf<String>() }
    println(result)
    println(context("context-two", 2) { contextOf<String>() })
    println(context(1, 2, "context-six", 4, 5, 6) { contextOf<String>() })
}

@Suppress("UNCHECKED_CAST")
private fun <T : Comparable<T>> read(value: Any?): T? = value as T?

private fun <T : Comparable<T>> forward(value: T?): T? = read<T>(value)

private fun caseNullableErasedUpperBound() {
    println(forward<Int>(null))
    println(forward(7))
    try {
        val number: Int? = read<Int>("wrong")
        println(number?.plus(1))
    } catch (exception: ClassCastException) {
        println("wrong type")
    }
    println(emptyArray<Int>().minOrNull())
    println(emptyArray<Int>().maxOrNull())
    println(arrayOf(3, 1).minOrNull())
    println(arrayOf(3, 1).maxOrNull())
}

private fun caseMixedWidthCaptureConstructor() {
    fun capture(wide: Long, fraction: Double, tag: String, narrow: Int): (Int) -> String =
        { input -> "$wide|$fraction|$tag|$narrow|$input" }
    val first = capture(4294967297L, -2.5, "first", 7)
    val second = capture(-4294967298L, 1.25, "second", -3)
    println(first(11))
    println(second(13))
    println(first(17))
}

fun main() {
    println("[nullable_erased_upper_bound]")
    caseNullableErasedUpperBound()
    println("[migrated_direct_extension_callback]")
    caseMigratedDirectExtensionCallback()
    println("[genericBoundary_nullable]")
    caseMigratedGenericBoundaryNullable()
    println("[nullable_reference_backed_value_class]")
    caseNullableReferenceBackedValueClass()
    println("[genericBoundary_owner]")
    caseMigratedGenericBoundaryOwner()
    println("[genericBoundary_object]")
    caseMigratedGenericBoundaryObject()
    println("[genericBoundary_range]")
    caseMigratedGenericBoundaryRange()
    println("[genericBoundary_reified]")
    caseMigratedGenericBoundaryReified()
    println("[genericBoundary_accessorInline]")
    caseMigratedGenericBoundaryAccessorInline()
    println("[genericBoundary_reifiedDNN]")
    caseMigratedGenericBoundaryReifiedDNN()
    println("[genericBoundary_reifiedNothing]")
    caseMigratedGenericBoundaryReifiedNothing()
    println("[migrated_nominal_callback]")
    caseMigratedNominalCallback()
    println("[callable_reference_boxed_arguments]")
    caseCallableReferenceBoxedArguments()
    println("[migrated_outer_local_capture]")
    caseMigratedOuterLocalCapture()
    println("[kuu2949_local_delegate_object_capture]")
    case_kuu2949_local_delegate_object_capture()
    println("[receiver_lambda_parse]")
    caseReceiverLambdaMemberExtension0()
    println("[receiver_lambda_state_separator]")
    caseReceiverLambdaMemberExtension1()
    println("[receiver_lambda_anonymous_get]")
    caseReceiverLambdaMemberExtension2()
    println("[receiver_lambda_anonymous_set]")
    caseReceiverLambdaMemberExtension3()
    println()
    println("[scopePriority_any]")
    caseMigratedScopePriorityAny()
    println("[scopePriority_sam]")
    caseMigratedScopePrioritySam()
    println("[generic_callback_unit_coercion]")
    caseGenericUnitCallbackCoercion()
    println("[sam_callable_ref_function_type]")
    caseNominalSamCallableReferenceTypes()
    println("[fun_interface_receiver_dispatch]")
    caseSamReceiverDispatch()
    println("[scopePriority_nominalFunction]")
    caseMigratedScopePriorityNominalFunction()
    println("[scopePriority_functionSupertype]")
    caseMigratedScopePriorityFunctionSupertype()
    println("[scopePriority_functionReferenceSupertype]")
    caseMigratedScopePriorityFunctionReferenceSupertype()
    println("[scopePriority_callableReferenceSupertype]")
    caseMigratedScopePriorityCallableReferenceSupertype()
    println("[scopePriority_callableReference]")
    caseMigratedScopePriorityCallableReference()
    println("[scopePriority_boundReference]")
    caseMigratedScopePriorityBoundReference()
    println("[scopePriority_unboundReference]")
    caseMigratedScopePriorityUnboundReference()
    println("[scopePriority_memberLocal]")
    caseMigratedScopePriorityMemberLocal()
    println("[scopePriority_explicitTypeArguments]")
    caseMigratedScopePriorityExplicitTypeArguments()
    println("[scopePriority_directReceiver]")
    caseMigratedScopePriorityDirectReceiver()
    println("[scopePriority_privateImplicit]")
    caseMigratedScopePriorityPrivateImplicit()
    println("[migrated_scope_callback_priority]")
    caseMigratedScopeCallbackPriority()

    println("[migrated_generic_extension_callback]")
    caseMigratedGenericExtensionCallback()
    println("[static_stdlib_generic_interface_dispatch]")
    caseStaticStdlibGenericInterfaceDispatch()
    println("[inline_associate_primitive_pair_boxing]")
    caseInlineAssociatePrimitivePairBoxing()

    println("[nominalOperator_generic]")
    caseMigratedNominalOperatorGeneric()
    println("[nominalOperator_singleton]")
    caseMigratedNominalOperatorSingleton()
    println("[nominalOperator_sentinel]")
    caseMigratedNominalOperatorSentinel()
    println("[nominalOperator_narrowLiteral]")
    caseMigratedNominalOperatorNarrowLiteral()
    println("[nominalOperator_classExtension]")
    caseMigratedNominalOperatorClassExtension()
    println("[nominalOperator_interfaceExtension]")
    caseMigratedNominalOperatorInterfaceExtension()

    println("[local_receiver_property_precedes_extension]")
    caseScopeLocalReceiverPropertyPrecedesSameNamedExtension()
    println("[unit_upperbound_lambda_return_type]")
    caseUnitUpperboundLambdaReturnType()
    println("[implicit_receiver_callable_property_precedes_extension]")
    caseScopeUnqualifiedImplicitReceiverCallablePropertyPrecedesExtension()
    println("[vararg_trailing_receiver_lambda]")
    caseVarargTrailingReceiverLambda()
    println("[object_literal_nested_string_receiver]")
    caseKuu2050NestedStringReceiver()
    println("[local_function_captures_boxed_function_value]")
    caseScopeLocalFunctionCapturingBoxedFunctionValueInvokesThroughBox()
    println("[unbraced_if_assignments]")
    case_codegen_unbraced_if_assignments()
    println("[outer_lambda_returns_preserve_destination_and_cleanup]")
    caseOuterLambdaReturnsPreserveDestinationAndCleanup()
    println("[kuu_1867_uninitialized_val_if_else]")
    case_codegen_kuu_1867_uninitialized_val_if_else()
    println("[migrated_object_reified_type_token_capture]")
    case_migrated_object_reified_type_token_capture()
    println("[migrated_generic_class_trailing_lambda_context]")
    case_migrated_generic_class_trailing_lambda_context()
    println("[object_literal_capture_val_param_execution]")
    caseObjectLiteralCaptureValParamExecution()
    println("[object_literal_property_initializer_captures_outer_property]")
    caseObjectLiteralPropertyInitializerCapturesOuterProperty()
    println("[object_literal_enclosing_private_member_call_execution]")
    caseObjectLiteralEnclosingPrivateMemberCallExecution()
    println("[object_literal_capture_var_mutation_execution]")
    caseObjectLiteralCaptureVarMutationExecution()
    println("[object_literal_capture_shadowing_execution]")
    caseObjectLiteralCaptureShadowingExecution()
    println("[object_literal_capture_lambda_param_execution]")
    caseObjectLiteralCaptureLambdaParamExecution()
    println("[migrated_nested_escaping_function_type_boolean_comparison]")
    caseMigratedNestedEscapingFunctionBooleanComparison()
    println("[channel_close_callable_closure_abi]")
    caseChannelCloseCallableClosureABI()
    println("[object_literal_capture_independent_instances_execution]")
    caseObjectLiteralCaptureIndependentInstancesExecution()
    println("[recursive_local_function_captures]")
    caseRecursiveCaptureMigration0()
    println("[kuu2931_local_function_local_class_chain]")
    caseKuu2931LocalFunctionLocalClassChain()
    println("[recursive_local_function_capture_controls]")
    caseRecursiveCaptureMigration1()
    println("[three_level_recursive_local_functions]")
    caseRecursiveCaptureMigration2()
    println("[captured_local_function_array_access]")
    caseRecursiveCaptureMigration3()
    println("[captured_local_function_array_multiple_parameters]")
    caseRecursiveCaptureMigration4()
    println("[nested_object_literal_lazy_delegate_capture_execution]")
    caseNestedObjectLiteralLazyDelegateCaptureExecution()
    println("[string_builder_append_receiver_lambda]")
    caseStringBuilderAppendReceiverLambda()
    println("[mutable_capture_conditional_initialization]")
    case_codegen_mutable_capture_conditional_initialization()
    println("[deferred_local_callable_join]")
    caseDeferredLocalCallableJoin()
    println("[mutable_local_callable_join]")
    caseMutableCallableJoin()
    println("[kuu3574_inner_constructor_outer_type_arguments]")
    caseKUU3574InnerConstructorOuterTypeArguments()
    println("[kuu3608_generic_unqualified_inner_class]")
    caseKUU3608GenericUnqualifiedInnerClass()
    println("[kuu2846_inner_extends_outer_inner]")
    caseKUU2846InnerExtendsOuterInner()
    println("[inner_class_outer_receiver_call]")
    caseInnerClassOuterReceiverCall()
    println("[qualified_this_when_inner_extends_outer]")
    caseQualifiedThisWhenInnerExtendsOuter()
    println("[anonymous_object_outer_receiver_call]")
    caseAnonymousObjectOuterReceiverCall()
    println("[kuu2110_extension_receiver_object_property_initializer]")
    caseKuu2110ExtensionReceiverObjectPropertyInitializer()
    println("[inner_class_inside_anonymous_object_outer_capture]")
    caseInnerClassInsideAnonymousObjectOuterCapture()
    println("[kuu3556_nested_inner_class_generic_capture]")
    caseKUU3556NestedInnerClassGenericCapture()
    println("[local_owner_inner_constructor]")
    caseLocalOwnerInnerConstructor()
    println("[inline_captured_lambda_producer]")
    caseInlineCapturedLambdaProducer()
    println("[smartcast_capture] ${caseSmartCastCapture()}")
    println("[smartcast_any_local_char_compound_assignments]")
    caseSmartcastAnyLocalCharCompoundAssignments()
    println("[java_lang_object_and_any_casts]")
    caseJavaLangObjectAndAnyCasts()
    println("[codegen_compiles_scope_functions]")
    caseCodegenCompilesScopeFunctions()
    println("[receiver_scope_function_body_passes_implicit_receiver]")
    caseReceiverScopeFunctionBodyPassesImplicitReceiver()
    println("[generic_higher_order_extension_lambda_result]")
    caseGenericHigherOrderExtensionLambdaResult()
    println("[overloaded_generic_lambda_expected_result]")
    caseOverloadedGenericLambdaExpectedResult()
    println("[captured_outer_let_lambda_value]")
    caseCapturedOuterLetLambdaValue()
    println("[mutable_capture] ${caseMutableClosureCapture()}")
    println("[mixed_width_capture_constructor]")
    caseMixedWidthCaptureConstructor()
    println("[uninitialized_local_first_assignment_copies_source]")
    caseUninitializedLocalFirstAssignmentCopiesSource()
    caseRequireLambdaSingleCaptureMember()
    println("[captured_member_long_range_predicate]")
    caseCapturedMemberLongRangePredicate()
    caseRequireLambdaTwoCapturesMember()
    caseRequireLambdaThreeCapturesMember()
    caseRequireLambdaFourCapturesTopLevel()
    caseCheckLambdaMultiCaptureMember()
    println("[kuu_3183_bound_reference]")
    caseKuu3183BoundReference()
    println("[kuu1740_captured_interface_property_receiver]")
    caseKuu1740CapturedInterfacePropertyReceiver()
    println("[captured_receiver_dispatch]")
    caseCapturedReceiverDispatch()
    println("[unit_return_singleton]")
    caseUnitReturnSingleton()
    println("[private_member_extension_default]")
    casePrivateMemberExtensionDefault()
    println("[anonymous_object_enclosing_private]")
    caseAnonymousObjectEnclosingPrivate()
    println("[anonymous_object_inherits_public]")
    caseAnonymousObjectInheritsPublic()
    println("[inner_initializer_reads_top_level_property]")
    caseInnerInitializerReadsTopLevelProperty()
    println("[kuu_3183_captured_var_finally]")
    caseKuu3183CapturedVarFinally()
    println("[portable_object_literal_safe_call_extension_lambda_capture]")
    casePortableObjectLiteralSafeCallExtensionLambdaCapture()
    println("[NullablePrimitiveLambdaArgument]")
    caseNullablePrimitiveLambdaArgument()
    println("[stored_primitive_lambda_checkcast]")
    caseStoredPrimitiveLambdaCheckcast()
    println("[primitive_callback_after_cast]")
    casePrimitiveCallbackAfterCast()
    println("[erased_dynamic_primitive_argument]")
    caseErasedDynamicPrimitiveArgument()
    println("[SuspendReceiverAssignsInterfaceProperty]")
    caseSuspendReceiverAssignsInterfaceProperty()
    println("[portable_object_literal_captured_extension_function_parameter]")
    casePortableObjectLiteralCapturedExtensionFunctionParameter()
    println("[portable_local_nominal_extension_lambda_capture]")
    casePortableLocalNominalExtensionLambdaCapture()
    println("[regex_match_result_erased_type]")
    caseRegexMatchResultErasure()
    println("[reified_class_literal_captured_lambda]")
    caseReifiedClassLiteralLambdaCapture()
    println("[portable_object_literal_bare_read_outer_mutable_property]")
    casePortableObjectLiteralBareReadOuterMutableProperty()
    println("[portable_object_literal_bare_write_only_outer_mutable_property]")
    casePortableObjectLiteralBareWriteOnlyOuterMutableProperty()
    println("[portable_object_literal_bare_compound_assign_only_outer_mutable_property]")
    casePortableObjectLiteralBareCompoundAssignOnlyOuterMutableProperty()
    println("[portable_nested_object_literal_member_body_capture]")
    casePortableNestedObjectLiteralMemberBodyCapture()
    println("[annotated_object_literal_property]")
    caseAnnotatedObjectLiteralProperty()
    println("[kuu_3183_object_init_extension_set]")
    caseKuu3183ObjectInitExtensionSet()
    caseMemberExtensionLocalNominalsCaptureInheritedDispatchOwner()
    println("[any_typed_local_var_reassignment]")
    caseAnyTypedLocalVarReassignment()
    println("[any_typed_local_val_without_reassignment]")
    caseAnyTypedLocalValWithoutReassignment()
    println("[any_typed_local_var_multiple_reassignments]")
    caseAnyTypedLocalVarMultipleReassignments()
    println("[any_typed_local_var_without_initializer]")
    caseAnyTypedLocalVarWithoutInitializer()
    println("[number_typed_local_var_reassignment]")
    caseNumberTypedLocalVarReassignment()
    println("[upstream_object_property_invoke]")
    caseUpstreamObjectPropertyInvoke()
    println("[nominal_extension_property_invoke]")
    caseNominalExtensionPropertyInvoke()
    println("[inline_property_invoke_non_local_return]")
    caseInlinePropertyInvokeNonLocalReturn()
    println("[context_helper_arity]")
    caseContextHelperArity()
    println("[unsafe_variance_projected_receiver]")
    caseUnsafeVarianceProjectedReceiver()
    println()
}

private class UnsafeVarianceProjectedA<out K> {
    fun foo(x: @UnsafeVariance K): K = x
}

private fun unsafeVarianceProjectedTest(a: UnsafeVarianceProjectedA<*>): Any? = a.foo("OK")

private fun unsafeVarianceProjectedBox(): String = unsafeVarianceProjectedTest(UnsafeVarianceProjectedA<String>()) as String

private fun caseUnsafeVarianceProjectedReceiver() {
    print(unsafeVarianceProjectedBox())
}

private class ScopeFunctionFixtureBuilder {
    var x: Int = 0
    var y: Int = 0
}

// KUU-2299: expected result types reach nested lambdas through overloaded expectedResultGeneric calls.
// The first case reproduces JetBrains Kotlin's lambdaAsLastExpressionInLambda.kt.
private val expectedResultFoo: ((String) -> String) = run {
    { it }
}

private fun expectedResultBox() = expectedResultFoo("OK")

private fun <R> expectedResultGeneric(block: () -> R): R = block()
private fun <T, R> T.expectedResultGeneric(block: T.() -> R): R = block()

private val expectedResultOverloadedFoo: ((String) -> String) = expectedResultGeneric { { it } }

private fun expectedResultOverloadedBox(): String = expectedResultOverloadedFoo("OK")

private fun caseOverloadedGenericLambdaExpectedResult() {
    println(expectedResultBox())
    println(expectedResultOverloadedBox())
}

private class GenericHigherOrderExtensionBox
private fun <T> GenericHigherOrderExtensionBox.run2(action: () -> T): T = action()
private fun caseGenericHigherOrderExtensionLambdaResult() {
    GenericHigherOrderExtensionBox().run2 { println("unit") }
    val n: Int = GenericHigherOrderExtensionBox().run2 { 40 + 2 }
    println(n)
}

private fun caseCapturedOuterLetLambdaValue() {
    val outer = 10
    val s: String = "hi"
    val r = s.let { it + ":" + outer.toString() }
    println(r)

    val n: String? = "hello"
    val q = n?.let { it + ":" + outer.toString() }
    println(q ?: "null")
}

private fun caseCodegenCompilesScopeFunctions() {
    println("Hello".let { it.length })
    println("Hello".run { length })
    val built = ScopeFunctionFixtureBuilder().apply {
        x = 10
        y = 20
    }
    println(built.x + built.y)
    println("Hello".also { println(it.length) }.length)
    println(with("Hello") { length })
}

class RecursiveCaptureSearch(private val goal: Int) {
    fun traverse(next: (Int) -> List<Pair<Int, Int>>): Int {
        var best = 0
        val visited = mutableSetOf<Int>()
        fun walk(place: Int, steps: Int): Int {
            if (place == goal) {
                best = maxOf(steps, best)
                return best
            }
            visited += place
            next(place).filter { (p, _) -> p !in visited }
                .forEach { (p, distance) -> walk(p, distance + steps) }
            visited -= place
            return best
        }
        return walk(0, 0)
    }
}

private fun caseRecursiveCaptureMigration0() {
    println(RecursiveCaptureSearch(2).traverse { place -> if (place < 2) listOf(place + 1 to 1) else emptyList() })
}


// KUU-2931: a local function must forward captures needed to construct a local class.
fun box(): String {
    var a = 0
    fun <T> local(xx: T): T {
        class A {
            val b = 0
            fun id(x: T): T { a = b; return x }
        }
        fun local2(): T = A().id(xx)
        return local2()
    }
    return local("OK")
}

private fun caseKuu2931LocalFunctionLocalClassChain() {
    println(box())
}

fun recursiveCapturePlain(): Int {
    fun factorial(n: Int): Int = if (n <= 1) 1 else n * factorial(n - 1)
    return factorial(5)
}

fun recursiveCaptureMutable(): Int {
    var count = 0
    fun walk(n: Int) {
        count++
        if (n > 0) walk(n - 1)
    }
    walk(5)
    return count
}

class RecursiveCaptureMember(private val base: Int) {
    fun run(): Int {
        fun walk(n: Int): Int = if (n == 0) base else walk(n - 1) + 1
        return walk(3)
    }
}

fun recursiveCaptureInvokeStep(n: Int, action: (Int) -> Int): Int = action(n)

fun recursiveCaptureNestedLambda(): Int {
    var count = 0
    val base = 10
    fun walk(n: Int): Int {
        count++
        if (n == 0) return base + count
        return recursiveCaptureInvokeStep(n - 1) { next -> recursiveCaptureInvokeStep(next) { walk(it) } }
    }
    return walk(2)
}

class RecursiveCaptureDelegate(private val value: Int) {
    operator fun getValue(receiver: Any?, property: KProperty<*>): Int = value
}

fun recursiveCaptureDelegated(): Int {
    val value by RecursiveCaptureDelegate(7)
    fun walk(n: Int): Int {
        if (n == 0) return value
        return recursiveCaptureInvokeStep(n - 1) { walk(it) }
    }
    return walk(2)
}

fun recursiveCaptureBoxed(): Int {
    val value = 7
    val first = { value }
    val second = { first() }
    return second()
}

private fun caseRecursiveCaptureMigration1() {
    println(recursiveCapturePlain())
    println(recursiveCaptureMutable())
    println(RecursiveCaptureMember(13).run())
    println(recursiveCaptureNestedLambda())
    println(recursiveCaptureDelegated())
    println(recursiveCaptureBoxed())
}


fun threeLevelRecursionBox(): String {
    var calls = 0
    fun foo(x: Int) {
        fun bar(y: Int) {
            fun baz(z: Int) {
                calls++
                foo(z - 1)
            }
            baz(y)
        }
        if (x > 0) bar(x)
    }
    foo(3)
    return calls.toString()
}

private fun caseRecursiveCaptureMigration2() {
    println(threeLevelRecursionBox())
}


fun captureIndexedArrayOuter(n: Int) {
    fun inner(k: Int, c: IntArray) {
        c[k] = 7
        println(n)
    }
    val c = IntArray(4)
    inner(1, c)
    println(c[1])
}
private fun caseRecursiveCaptureMigration3() {
    captureIndexedArrayOuter(4)
}


fun captureMultipleParamsOuter(prefix: String, multiplier: Int) {
    fun updateAndPrint(index: Int, arr: IntArray, value: Int, label: String) {
        arr[index] = value * multiplier
        println(prefix + label + ": " + arr[index])
    }
    val arr = IntArray(3)
    updateAndPrint(2, arr, 5, "item")
    println(arr[2])
}
private fun caseRecursiveCaptureMigration4() {
    captureMultipleParamsOuter("test_", 10)
}

private class ScopeFunctionFixtureBox {
    var value: Int = 0
}

private fun caseReceiverScopeFunctionBodyPassesImplicitReceiver() {
    val box = ScopeFunctionFixtureBox().apply {
        value = 42
    }
    println(box.value)
    println("Hello".run { length })
}

private fun channelClosureRegisterClose(channel: SendChannel<Int>, handler: (Throwable?) -> Unit) {
    channel.invokeOnClose(handler)
}

private fun channelClosureReferenceClose(cause: Throwable?) {
    println("reference:" + (cause == null))
}

private fun caseChannelCloseCallableClosureABI() {
    var calls = 0
    val label = "stored"
    val amount = 2
    val handler: (Throwable?) -> Unit = { cause ->
        calls += amount
        println(label + ":" + (cause == null))
    }
    val stored = Channel<Int>(1)
    channelClosureRegisterClose(stored, handler)
    println("first:" + stored.close())
    println("second:" + stored.close())
    println("stored-calls:" + calls)

    val literal = Channel<Int>(1)
    literal.invokeOnClose { cause ->
        calls++
        println("literal:" + (cause == null))
    }
    literal.close()
    println("literal-calls:" + calls)

    val reference = Channel<Int>(1)
    reference.invokeOnClose(::channelClosureReferenceClose)
    reference.close()

    val closed = Channel<Int>(1)
    closed.close()
    closed.invokeOnClose { cause -> println("late:" + (cause == null)) }
}
