// DIFF_JVM
// DIFF_SKIP_NATIVE: Original JVM class-only launch must have no Kotlin runtime classpath.
// DIFF_JVM_RUNTIME_PARITY: standalone-class

@file:OptIn(StandaloneScopeExampleExperimental::class)

import java.lang.ref.WeakReference
import java.nio.charset.Charset
import java.util.SortedMap
import java.util.ArrayDeque
import java.util.HashMap
import java.util.HashMap as JavaHashMap
import java.util.ArrayList
import java.util.LinkedList
import java.util.Locale
import java.util.PriorityQueue
import java.util.Queue
import java.util.concurrent.atomic.AtomicReference
import java.util.function.ToDoubleFunction
import java.util.function.ToLongFunction
import java.util.stream.Collectors
import java.util.stream.IntStream
import java.util.stream.StreamSupport
import java.util.function.DoublePredicate
import java.util.function.IntFunction
import java.util.function.IntPredicate
import java.util.function.Predicate
import java.util.stream.Stream
import kotlin.text.Charsets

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
private fun caseJdkAvailableCharsets() {
    val available: SortedMap<String, Charset> = Charset.availableCharsets()
    println(available.containsKey("UTF-8"))
    println(available["ISO-8859-1"]?.name())
}

// KUU-4649: Charset.defaultCharset() must resolve against the JVM JDK
// declaration of java.nio.charset.Charset, not just Charset.forName().
private fun caseJdkDefaultCharset() {
    println(Charset.defaultCharset().name())
    val charset: Charset = Charset.defaultCharset()
    println(charset.name() == Charset.forName("UTF-8").name())
}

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

private fun caseCollectionPredicateIndicesMatchTraversalAndFailure() {
    val values = listOf(1, 2, 3, 2)
    val iterable: Iterable<Int> = values
    observeCaseLine(values.indexOfFirst { it == 2 })
    observeCaseLine(values.indexOfLast { it == 2 })
    observeCaseLine(values.indexOfFirst { it == 5 })
    observeCaseLine(iterable.indexOfFirst { it > 2 })
    observeCaseLine(iterable.indexOfLast { it == 2 })
    val empty: List<Int> = java.util.ArrayList<Int>()
    observeCaseLine(empty.indexOfLast { true })
}

interface SecondaryInitializerListener { fun signal() }
class SecondaryInitializerEntry {
    constructor()
    constructor(other: String, extra: String) { if (other == extra) changes = 8 }
    var changes = 0
    val callback = object : SecondaryInitializerListener {
        override fun signal() { changes += 1 }
    }
}
private fun caseObjectInitializerIgnoresUnrelatedSecondaryConstructorParameters() {
    val first = SecondaryInitializerEntry()
    val second = SecondaryInitializerEntry("a", "b")
    first.callback.signal()
    second.callback.signal()
    second.callback.signal()
    observeCaseLine(first.changes)
    observeCaseLine(second.changes)
}

class Inspector {
    fun direct() = javaClass.simpleName
    fun sameClass() = javaClass == this.javaClass
    fun String.extension() = javaClass.simpleName
    fun wrapped() = "text".extension()
    fun shadowed(): String {
        val javaClass = "local"
        return javaClass
    }
}
private fun caseImplicitJavaClassUsesTheActiveReceiver() {
    val inspector = Inspector()
    observeCaseLine(inspector.direct())
    observeCaseLine(inspector.sameClass())
    observeCaseLine(inspector.wrapped())
    observeCaseLine(inspector.shadowed())
}

fun primitiveElvisLeft(): Boolean { observeCaseLine("left"); return true }
fun primitiveElvisRight(): Boolean { observeCaseLine("right"); return false }
fun primitiveElvisMaybe(value: Boolean?): Boolean = value ?: primitiveElvisRight()
private fun caseElvisOnNonNullPrimitiveSkipsFallback() {
    observeCaseLine(primitiveElvisLeft() ?: primitiveElvisRight())
    observeCaseLine(primitiveElvisMaybe(null))
    observeCaseLine(primitiveElvisMaybe(true))
}

class SafeStoreItem(var text: String)
class SafeStoreOuter(val item: SafeStoreItem?)
fun safeStoreValue(): String { observeCaseLine("rhs"); return "set" }
fun safeStoreOuter(item: SafeStoreItem?): SafeStoreOuter { observeCaseLine("receiver"); return SafeStoreOuter(item) }
fun safeStoreWrite(item: SafeStoreItem?) { safeStoreOuter(item).item?.text = safeStoreValue() }
private fun caseSafePropertyAssignmentSkipsRightHandSideForNull() {
    safeStoreWrite(null)
    val item = SafeStoreItem("start")
    safeStoreWrite(item)
    observeCaseLine(item.text)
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

private fun caseLocalTailrecFunctionsBecomeLoopsWithDefaults() {
    tailrec fun tc(n: Int, acc: Int = 0): Int = if (n == 0) acc else tc(n - 1, acc + n)
    observeCaseLine(tc(100))
    observeCaseLine(tc(100000))
}

tailrec fun count(n: Int, sum: Long = 0L): Long =
    if (n == 0) sum else count(n - 1, sum + n)
tailrec fun rotate(n: Int, a: Int, b: Int): Int {
    if (n == 0) return a * 10 + b
    return rotate(n - 1, b, a)
}
var defaults = 0
fun observeTailrecDefault(n: Int): Int { defaults++; return n }
tailrec fun reset(n: Int, value: Int = observeTailrecDefault(n)): Int =
    if (n == 0) value else reset(n - 1)
tailrec fun Int.descend(): Int = if (this == 0) this else (this - 1).descend()
open class Base { open fun count(n: Int): Int = n }
class Final : Base() {
    final tailrec override fun count(n: Int): Int = if (n == 0) 0 else count(n - 1)
}
private fun caseTailrecCallsBecomeLoopsWithDefaultsAndArgumentSnapshots() {
    observeCaseLine(count(100000))
    observeCaseLine(rotate(100001, 1, 2))
    observeCaseLine(reset(3))
    observeCaseLine(defaults)
    observeCaseLine(100000.descend())
    observeCaseLine(Final().count(100000))
}

tailrec fun loop(n: Int): Int {
    while (n > 0) { return loop(n - 1) }
    return 0
}
tailrec fun doLoop(n: Int): Int {
    do { if (n > 0) return doLoop(n - 1) } while (false)
    return 0
}
tailrec fun forLoop(n: Int): Int {
    for (i in 0..0) { if (n > 0) return forLoop(n - 1) }
    return 0
}
open class BaseDefault { open fun f(n: Int, value: Int = 7): Int = value }
class InheritedDefault : BaseDefault() {
    final tailrec override fun f(n: Int, value: Int): Int = if (n == 0) value else f(n - 1)
}
class ChangingReceiver(val value: Int) {
    tailrec fun f(n: Int, result: Int = value): Int =
        if (n == 0) result else ChangingReceiver(42).f(n - 1)
}
private fun caseTailrecLoopsAndOrdinaryMemberDefaultCalls() {
    observeCaseLine(loop(100000))
    observeCaseLine(doLoop(100000))
    observeCaseLine(forLoop(100000))
    observeCaseLine(InheritedDefault().f(2))
    observeCaseLine(ChangingReceiver(7).f(1))
}

fun accept(n: Int): Int = n
tailrec fun whileCondition(n:Int):Int {
    while(if(n>0) return whileCondition(n-1) else false) {}
    return 0
}
tailrec fun doCondition(n:Int):Int {
    do {} while(if(n>0) return doCondition(n-1) else false)
    return 0
}
tailrec fun forIterable(n:Int):Int {
    for(i in if(n>0) return forIterable(n-1) else intArrayOf()) {}
    return 0
}
tailrec fun ifCondition(n:Int):Int {
    if(if(n>0) return ifCondition(n-1) else true) return 0
    return 0
}
tailrec fun whenSubject(n:Int):Int {
    when(if(n>0) return whenSubject(n-1) else 0) { else -> return 0 }
}
tailrec fun whenCondition(n:Int):Int {
    when(n) { if(n>0) return whenCondition(n-1) else -1 -> return 0; else -> return 0 }
}
tailrec fun initializer(n:Int):Int {
    val value=if(n>0) return initializer(n-1) else 0
    return value
}
tailrec fun assignment(n:Int):Int {
    var value=0
    value=if(n>0) return assignment(n-1) else 0
    return value
}
tailrec fun argument(n:Int):Int {
    accept(if(n>0) return argument(n-1) else 0)
    return 0
}
tailrec fun template(n:Int):Int {
    val value="${if(n>0) return template(n-1) else 0}"
    return value.length - 1
}
fun sequence(block: () -> Int): Int = block()
fun iterator(block: () -> Int): Int = block()
private fun caseUserFunctionsShadowBuilderNames() {
    observeCaseLine(sequence { 42 })
    observeCaseLine(iterator { 43 })
}

private fun multilineIdentity(x: Int): Int = x
private fun caseMultilineDelimitedBinaryExpressions() {
    println(if (1
        == 1) 7 else 9)
    println((2
        + 3
        * 4))
    println(multilineIdentity(10
        - 3))
    val values = intArrayOf(10, 20)
    println(values[0
        + 1])
    val n = 1
    + 2
    println(n)
    println(multilineIdentity({
        val x = 4
        + 5
        x
    }()))
}

private fun caseTailrecExplicitReturnsInsideExpressionChildren() {
    observeCaseLine(whileCondition(100000))
    observeCaseLine(doCondition(100000))
    observeCaseLine(forIterable(100000))
    observeCaseLine(ifCondition(100000))
    observeCaseLine(whenSubject(100000))
    observeCaseLine(whenCondition(100000))
    observeCaseLine(initializer(100000))
    observeCaseLine(assignment(100000))
    observeCaseLine(argument(100000))
    observeCaseLine(template(100000))
}

var constructed = 0
class Box(val value: Int) { init { constructed++ } }
tailrec fun insideConstructor(n: Int): Int {
    if (n == 0) return 0
    val box = Box(Box(if (n > 0) return insideConstructor(n - 1) else 1).value)
    return box.value
}
private fun caseTailrecConstructorArgumentsAbandonUninitializedReceivers() {
    observeCaseLine(insideConstructor(100000))
    observeCaseLine(constructed)
    observeCaseLine(insideConstructor(-1))
    observeCaseLine(constructed)
}

tailrec fun Int?.f(n:Int):Int?=if(n==0)this else this?.f(n-1); private fun caseTailrecNullableExtensionSafeCallsPreserveNull(){observeCaseLine(7.f(100000));val x:Int?=null;observeCaseLine(x.f(1))}

fun <T : Double> carrierSquareDouble(v: T) = v * v
fun <T : Double> carrierWidenDouble(v: T): Double = v * 1.0
fun <T : Float> floatSquare(v: T) = v * v
fun <T : Float> floatWiden(v: T): Double = v * 1.0
fun <T : Int> intSquare(v: T) = v * v
fun <T : Int> intWiden(v: T): Double = v * 1.0
fun <T : Long> longSquare(v: T) = v * v
fun <T : Long> longWiden(v: T): Double = v * 1.0
fun <T : Byte> byteSquare(v: T) = v * v
fun <T : Short> shortSquare(v: T) = v * v
fun <T : Char> next(v: T) = v + 1
fun <T : Char> distance(v: T) = v - v
fun <T : Double> carrierLowerDouble(v: T) = v < 3.0
fun <T : Float> converted(v: T): Double = v.toDouble()
private fun caseGenericNumericCarriersUnboxBeforePromotion() {
    observeCaseLine(carrierSquareDouble(2.0)); observeCaseLine(carrierWidenDouble(2.0))
    observeCaseLine(floatSquare(2.0f)); observeCaseLine(floatWiden(2.0f))
    observeCaseLine(intSquare(2)); observeCaseLine(intWiden(2))
    observeCaseLine(longSquare(2L)); observeCaseLine(longWiden(2L))
    observeCaseLine(byteSquare(2.toByte())); observeCaseLine(shortSquare(2.toShort()))
    observeCaseLine(next('b')); observeCaseLine(distance('b'))
    observeCaseLine(carrierLowerDouble(2.0)); observeCaseLine(converted(2.0f))
    val nullable: Double? = 2.0
    observeCaseLine(nullable!! * nullable!!)
    val erased: Any = 1.0
    try { observeCaseLine(erased as Int) } catch (e: ClassCastException) { observeCaseLine("cast") }
}

fun numericReceiver(v: Byte?): Byte? { observeCaseFragment("R"); return v }
fun numericArgument(): Double { observeCaseFragment("A"); return 2.0 }
fun Byte.compareTo(other: String): Int = other.length
fun <T : Comparable<T>> numericCompare(a: T, b: T) = a.compareTo(b)
private fun caseNumericCarrierSafeCompareToUsesEvaluatedReceiver() {
    observeCaseLine(numericReceiver(1)?.compareTo(numericArgument()))
    observeCaseLine(numericReceiver(null)?.compareTo(numericArgument()))
    val short: Short? = -32768
    observeCaseLine(short?.compareTo(-32768.5f))
    observeCaseLine(short?.compareTo(32767L))
    val absent: Short? = null
    observeCaseLine(absent?.compareTo(numericArgument()))
    val comparator: (Byte, Double) -> Int = { a, b -> a.compareTo(b) }
    observeCaseLine(comparator(-128, -127.5))
    observeCaseLine(numericCompare(1.toByte(), 2.toByte()))
    val comparable: Comparable<Byte> = 1.toByte()
    observeCaseLine(comparable.compareTo(2.toByte()))
    observeCaseLine(1.toByte().compareTo("abcd"))
}

fun <T : Byte> byteEcho(v: T): T = v
fun <T : Short> shortEcho(v: T): T = v
fun <T : Long> longEcho(v: T): T = v
fun <T : Byte?> nullableEcho(v: T): T = v
fun <T> identity(v: T): T = v
fun pick(v: Int): Int = 1
fun <T : Byte> pick(v: T): String = "generic"
private fun caseGenericSignedIntegerBoundsAcceptFittingConstants() {
    observeCaseLine(byteEcho(127)); observeCaseLine(byteEcho(-128))
    observeCaseLine(shortEcho(32767)); observeCaseLine(shortEcho(-32768))
    observeCaseLine(longEcho(1)); observeCaseLine(nullableEcho(1)); observeCaseLine(identity(1)); observeCaseLine(pick(1))
}

fun <T : Int> shift(v: T): Char { var c = 'a'; c += v; return c }
fun <T : Int> primitiveLowerChar(v: T): Char { var c = 'b'; c -= v; return c }
class Letters(var letter: Char)
fun <T : Int> propertyShift(v: T): Char { val box = Letters('a'); box.letter += v; return box.letter }
fun <T : Double> compound(v: T): Double { var result = 1.0; result += v; return result }
fun <T : Float> floatCompound(v: T): Float { var result = 1.0f; result *= v; return result }
fun <T : Long> longCompound(v: T): Long { var result = 1L; result += v; return result }
fun <T : Int> primitiveCompare(v: T): Int = v.compareTo(3.0)
fun <T : Byte> byteCompare(v: T): Int = v.compareTo(3L)
fun <T : Short> shortCompare(v: T): Int = v.compareTo(3.0f)
fun <T : Int> T.compareTo(other: String): T = this
fun <T : Int> extension(v: T): T = v.compareTo("tag")
class Counter(var result: Int) {
    operator fun plusAssign(other: Double) { result += 7 }
}
fun <T : Double> custom(v: T): Int { val c = Counter(0); c += v; return c.result }
private fun casePrimitiveBoundCompoundAndComparisonPreserveUserDispatch() {
    observeCaseLine(compound(2.0)); observeCaseLine(floatCompound(2.0f)); observeCaseLine(longCompound(2L))
    observeCaseLine(primitiveCompare(2)); observeCaseLine(byteCompare(2)); observeCaseLine(shortCompare(2))
    observeCaseLine(extension(5)); observeCaseLine(custom(2.0))
    observeCaseLine(shift(1)); observeCaseLine(primitiveLowerChar(1)); observeCaseLine(propertyShift(1))
}

class Custom : Comparable<Byte> { override fun compareTo(other: Byte): Int = -77 }
fun <T : Comparable<T>> generic(a: T, b: T) = a.compareTo(b)
fun unknown(): Comparable<Byte> { observeCaseFragment("U"); return (-128).toByte() }
fun source(): Byte { observeCaseFragment("S"); return (-128).toByte() }
fun comparableArgument(): Byte { observeCaseFragment("A"); return 127.toByte() }
fun comparableReceiver(): Comparable<Byte> { observeCaseFragment("R"); return Custom() }
private fun caseImmutableComparablePrimitiveBoxesUseDirectComparison() {
    val byte: Comparable<Byte> = source()
    val short: Comparable<Short> = 32767.toShort()
    observeCaseLine(byte.compareTo(comparableArgument())); observeCaseLine(short.compareTo((-32768).toShort()))
    observeCaseLine(generic((-128).toByte(), 127.toByte()))
    var mutable: Comparable<Byte> = (-128).toByte()
    observeCaseLine(mutable.compareTo(127.toByte())); mutable = Custom()
    observeCaseLine(mutable.compareTo(127.toByte()))
    val value: Comparable<Byte> = unknown()
    observeCaseLine(value.compareTo(127.toByte()))
    val custom: Comparable<Byte> = Custom()
    observeCaseLine(custom.compareTo(127.toByte()))
    val captured: Comparable<Byte> = (-128).toByte()
    val closure: () -> Int = { captured.compareTo(127.toByte()) }
    observeCaseLine(closure())
    observeCaseLine(comparableReceiver().compareTo(comparableArgument()))
}

class NullableComparableBox<T : Comparable<T>?>(val v: T?) {
    fun isGreater(o: T?): Boolean = v != null && o != null && v > o
}
private fun caseNullableComparableUpperBoundComparisonAfterNullChecks() {
    observeCaseLine(NullableComparableBox(1).isGreater(0))
}

open class InheritedOuterBase(val count: Int)

class InheritedOuter : InheritedOuterBase(7) {
    inner class Inner {
        fun read(): Int = count
    }
}

private fun caseInnerClassReadsInheritedOuterPropertyReceiver() {
    observeCaseLine(InheritedOuter().Inner().read())
}

interface Left { fun l() = "L" }
interface Right { fun r() = "R" }
interface DefaultDiamondBase { fun base() = "base" }
interface L2 : DefaultDiamondBase
interface R2 : DefaultDiamondBase
open class Both : Left, Right
class Diamond : L2, R2
private fun caseTwoInterfaceParentsWithDistinctDefaultsDispatch() {
    val both = Both()
    observeCaseLine(both.l())
    observeCaseLine(both.r())
    observeCaseLine(Diamond().base())
}

class NearestPropertyBucket(var value: Int = 0)
open class NearestPropertyBase(val items: NearestPropertyBucket)

class NearestPropertyOuter : NearestPropertyBase(NearestPropertyBucket()) {
    operator fun NearestPropertyBucket.plusAssign(amount: Int) { value += amount }

    inner class Inner : NearestPropertyBase(NearestPropertyBucket()) {
        fun update() { items += 1 }
    }
}

private fun caseCompoundAssignmentUsesNearestPropertyReceiverAndOuterOperatorReceiver() {
    val outer = NearestPropertyOuter()
    val inner = outer.Inner()
    inner.update()
    observeCaseLine(outer.items.value)
    observeCaseLine(inner.items.value)
}

class LocalShadowBucket(var value: Int = 0)

class LocalShadowOuter {
    operator fun LocalShadowBucket.plusAssign(amount: Int) { value += amount }

    inner class Inner {
        val items = LocalShadowBucket()

        fun run(): Int {
            val items = LocalShadowBucket()
            items += 1
            return items.value
        }

        fun runProperty(): Int {
            items += 2
            return items.value
        }
    }
}

private fun caseLocalCompoundAssignmentShadowingPropertyUsesMemberExtensionReceiver() {
    observeCaseLine(LocalShadowOuter().Inner().run())
    observeCaseLine(LocalShadowOuter().Inner().runProperty())
}

class NestedWithBucket(var value: Int = 0)
class NestedWithOps {
    operator fun NestedWithBucket.plusAssign(amount: Int) { value += amount }
    operator fun NestedWithBucket.inc(): NestedWithBucket { value += 1; return this }
}
class NestedWithOther

private fun caseNestedWithUsesOuterMemberExtensionOperatorReceiver() {
    with(NestedWithOps()) {
        with(NestedWithOther()) {
            var items = NestedWithBucket()
            items += 1
            items++
            observeCaseLine(items.value)
        }
    }
}

interface Echo<A> { fun <T : A> echo(value: T): T }
open class GenericBridgeBase<B> { open fun <T : B> echo(value: T): T = value }
class Implementation : GenericBridgeBase<Number>(), Echo<Number>
class Forward(base: Echo<Number>) : Echo<Number> by base
class Explicit : GenericBridgeBase<Number>(), Echo<Number> {
    override fun <T : Number> echo(value: T): T = value
}
interface Mapper<T> { fun map(value: T): String }
class IntMapper : Mapper<Int> { override fun map(value: Int): String = "int:" + value }
interface Covariant { fun value(index: Int): Any }
class Narrow : Covariant { override fun value(index: Int): String = "narrow:" + index }
private fun caseInheritedMethodGenericBoundBridges() {
    val direct = Implementation()
    observeCaseLine(direct.echo(7))
    val inherited: Echo<Number> = direct
    observeCaseLine(inherited.echo(9))
    val forwarded: Echo<Number> = Forward(direct)
    observeCaseLine(forwarded.echo(11))
    val explicit: Echo<Number> = Explicit()
    observeCaseLine(explicit.echo(13))
    val mapper: Mapper<Int> = IntMapper()
    observeCaseLine(mapper.map(17))
    val covariant: Covariant = Narrow()
    observeCaseLine(covariant.value(19))
}

const val C = "cd"
val plainVal = "ab"
object O { const val OC = "oc" }
fun box(): Any = "abc"
private fun caseConstantStringConcatenationFoldsToInternedLiteral() {
    observeCaseLine("ab" + "c" === "abc")
    observeCaseLine("a" + 'b' === "ab")
    observeCaseLine("a" + 5 === "a5")
    observeCaseLine("a" + true === "atrue")
    observeCaseLine("" + null === "null")
    observeCaseLine("x" + "y" + "z" === "xyz")
    observeCaseLine("a" + 1.5 === "a1.5")
    observeCaseLine("a" + 1.5f === "a1.5")
    observeCaseLine("x" + C === "xcd")
    observeCaseLine("x" + O.OC === "xoc")
    observeCaseLine("p" + "${5}" === "p5")
    val dyn = "ab" + "c"
    observeCaseLine(dyn === "abc")
    observeCaseLine(box() === dyn)
    observeCaseLine("a".plus("b") === "ab")
    observeCaseLine('a' + "bc" === "abc")
    observeCaseLine('a'.plus("bc") === "abc")
    val rt = "ab"
    observeCaseLine(rt + "c" === "abc")
    observeCaseLine("x" + plainVal === "xab")
    var v = "ab"
    observeCaseLine("x" + v === "xab")
    observeCaseLine("intern" === "intern")
}

enum class Direction { NORTH, SOUTH, WEST }
private fun caseEnumRelationalOperatorsCompareOrdinals() {
    observeCaseLine(Direction.NORTH < Direction.SOUTH)
    observeCaseLine(Direction.SOUTH > Direction.NORTH)
    observeCaseLine(Direction.NORTH <= Direction.NORTH)
    observeCaseLine(Direction.SOUTH >= Direction.WEST)
    observeCaseLine(Direction.NORTH.compareTo(Direction.SOUTH))
}

interface OwnerIndexBox<T> { fun get(): T }
data class Item(val id: Int, val label: String)
class StringBox(val s: String) : OwnerIndexBox<String> {
    override fun get(): String = s
}
class DelegatingBox(b: OwnerIndexBox<String>) : OwnerIndexBox<String> by b
private fun caseMethodOwnerIndexPreservesDataClassAndDelegationBehavior() {
    val item = Item(1, "x")
    observeCaseLine(item.copy(id = 2).component2())
    observeCaseLine(StringBox("hello").get())
    observeCaseLine(DelegatingBox(StringBox("world")).get())
}

fun varargPrefixProbe(x: Int, vararg rest: String) = "$x:${rest.size}"
fun g(vararg xs: Int, last: Int) = xs.size + last
private fun caseKuu2886VarargCanAppearAlongsideOtherParameters() {
    observeCaseLine(varargPrefixProbe(1, "a", "b"))
    observeCaseLine(varargPrefixProbe(1, *arrayOf("c", "d")))
    observeCaseLine(varargPrefixProbe(1))
    observeCaseLine(g(1, 2, last = 3))
    observeCaseLine(g(last = 4))
}

var finalizers = 0
tailrec fun inFinally(n:Int):Int {
    if(n==0) return 0
    try { return inFinally(n-1) } finally { finalizers++ }
}
tailrec fun inLambda(n:Int):Int {
    val call:()->Int = { if(n==0) 0 else inLambda(n-1) }
    return call()+1
}
tailrec fun nonTail(n:Int):Int = if(n==0) 0 else nonTail(n-1)+1
private fun caseTailrecKeepsLambdaFinallyAndNonTailCallsOrdinary(){observeCaseLine(inFinally(3));observeCaseLine(finalizers);observeCaseLine(inLambda(3));observeCaseLine(nonTail(3))}

var safeReadEvaluations = 0

fun safeReadIndex(): Int {
    safeReadEvaluations += 1
    return 0
}

class SafeReadBox {
    operator fun get(index: Int): Int = 40 + index
}
class SafeReadSource(val box: SafeReadBox)

private fun caseSafeChainIndexedAccessSkipsIndexOnNullReceiver() {
    val missing: SafeReadSource? = null
    val nullResult = missing?.box[safeReadIndex()]
    observeCaseLine(nullResult == null)
    observeCaseLine(safeReadEvaluations)

    val present = SafeReadSource(SafeReadBox())
    observeCaseLine(present?.box[safeReadIndex()])
    observeCaseLine(safeReadEvaluations)
}

var safeNestedEvaluations = 0

fun safeNestedIndex(): Int {
    safeNestedEvaluations += 1
    return 0
}

class UnitBox {
    operator fun get(i: Int): Unit { observeCaseLine("unit $i") }
}
class UnitSource(val box: UnitBox)
class ListBox(val values: List<Int>)
class Matrix(val rows: List<List<Int>>)

fun unitStmt(source: UnitSource?) { source?.box[safeNestedIndex()] }
fun terminated(box: ListBox?): Int = box?.values[throw IllegalStateException()] ?: -1

private fun caseSafeChainIndexedAccessHandlesUnitTerminatedAndNested() {
    unitStmt(null)
    unitStmt(UnitSource(UnitBox()))
    observeCaseLine(terminated(null))

    val missing: Matrix? = null
    observeCaseLine(missing?.rows[1][0] == null)
    val present = Matrix(listOf(listOf(1, 2), listOf(3, 4)))
    observeCaseLine(present?.rows[1][0])
    observeCaseLine(safeNestedEvaluations)
}

class CustomRangeP(val v: Int) { operator fun rangeTo(other: CustomRangeP) = v + other.v }
class CustomRangeLabel(val value: String) { override fun toString(): String = value }
class CustomRangeQ(val v: Int) {
    operator fun rangeTo(other: CustomRangeQ): CustomRangeLabel = CustomRangeLabel("sum=${v + other.v}")
}
class CustomRangeIndices(val value: Int) {
    operator fun rangeTo(other: CustomRangeIndices): IntArray = intArrayOf(value, other.value)
}
private fun caseUserDefinedRangeToOperatorsUseTheirDeclaredReturnTypes() {
    observeCaseLine(CustomRangeP(1)..CustomRangeP(2))
    val sum = CustomRangeP(3)..CustomRangeP(4)
    observeCaseLine(sum)
    observeCaseLine(CustomRangeQ(3)..CustomRangeQ(4))
    val label = CustomRangeQ(5)..CustomRangeQ(6)
    observeCaseLine(label)
    for (index in CustomRangeIndices(5)..CustomRangeIndices(6)) observeCaseLine(index)
}

class TakeUnlessContractBox(val value: Int) {
    fun passed(): Boolean = value > 0
}

private fun caseTakeUnlessFiltersReceiverLikeUpstream() {
    val dropped = "hello".takeUnless { it.length > 3 }
    val kept = "hi".takeUnless { it.length > 3 }
    observeCaseLine(dropped)
    observeCaseLine(kept)
    val nullable: String? = null
    observeCaseLine(nullable?.takeUnless { it.isEmpty() })
    val box = TakeUnlessContractBox(1)
    observeCaseLine(box.takeUnless { it.passed() } == null)
    observeCaseLine(TakeUnlessContractBox(-1).takeUnless { it.passed() }?.value)
    // callsInPlace(EXACTLY_ONCE) contracts make predicate-side
    // initialization visible for lambda-literal predicates, as in
    // stock kotlinc; opaque function values stay rejected.
    var x: Int
    "hi".takeUnless { x = 5; false }
    observeCaseLine(x)
    var y: Int
    "yo".takeIf { y = 7; true }
    observeCaseLine(y)
    // Assignment before a labeled return still counts on every path.
    var z: Int
    "hey".takeUnless zz@{ z = 3; return@zz true }
    observeCaseLine(z)
    // finally runs on the return path too, so its assignment counts.
    var w: Int
    "yo".takeUnless lit@{
        try {
            if (it.isEmpty()) return@lit false
        } finally {
            w = 9
        }
        true
    }
    observeCaseLine(w)
    // An assignment before a conditional return in finally still
    // counts on every path.
    var v: Int
    "hey".takeUnless lit2@{
        try {
            if (it.isEmpty()) return@lit2 false
        } finally {
            v = 5
            if (it.length > 1) return@lit2 true
        }
        true
    }
    observeCaseLine(v)
}

private fun caseTakeUnlessEarlyReturnInsideTryReadsFinallyAssignment() {
    var e: Int
    val r = "".takeUnless lit@{
        try {
            if (it.isEmpty()) return@lit false
        } finally {
            e = 11
        }
        true
    }
    observeCaseLine(r)
    observeCaseLine(e)
}

interface Api<T> { fun number(input: T, suffix: String = "!"): String }
open class IntBase { fun number(input: Int, suffix: String): String = "$input$suffix" }
class IntLeaf: IntBase(), Api<Int> { fun implicit(): String = number(12) }
open class LongBase { fun number(input: Long, suffix: String): String = "$input$suffix" }
class LongLeaf: LongBase(), Api<Long>
open class DoubleBase { fun number(input: Double, suffix: String): String = "$input$suffix" }
class DoubleLeaf: DoubleBase(), Api<Double>
private fun caseInheritedGenericDefaultsBoxPrimitiveArguments() {
    val leaf = IntLeaf()
    observeCaseLine(leaf.number(9))
    observeCaseLine(leaf.number(input = 10))
    observeCaseLine(leaf.number(11, "?"))
    observeCaseLine(leaf.implicit())
    val api: Api<Int> = leaf
    observeCaseLine(api.number(13))
    val present: IntLeaf? = leaf
    val absent: IntLeaf? = null
    observeCaseLine(present?.number(14))
    observeCaseLine(absent?.number(15))
    observeCaseLine(LongLeaf().number(21L))
    observeCaseLine(DoubleLeaf().number(1.5))
}

// Int and Long bit helpers exposed by the bundled JVM stdlib.
private fun caseIntegerBitOperationsExecuteFromBundledJVMStdlib() {
    observeCaseLine(5.countOneBits())
    observeCaseLine(16.countTrailingZeroBits())
    observeCaseLine(8.countLeadingZeroBits())
    observeCaseLine(1.rotateLeft(3))
    observeCaseLine(16.rotateRight(2))

    observeCaseLine(0.countOneBits())
    observeCaseLine((-1).countOneBits())
    observeCaseLine(0.countLeadingZeroBits())
    observeCaseLine(Int.MIN_VALUE.countTrailingZeroBits())
    observeCaseLine(0L.countOneBits())
    observeCaseLine((-1L).countOneBits())
    observeCaseLine(0L.countLeadingZeroBits())
    observeCaseLine(Long.MIN_VALUE.countTrailingZeroBits())

    observeCaseLine(1.rotateLeft(-1))
    observeCaseLine(1.rotateRight(32))
    observeCaseLine(1L.rotateLeft(-1))
    observeCaseLine(1L.rotateRight(64))
    observeCaseLine(1.rotateLeft(Int.MIN_VALUE))
    observeCaseLine(1.rotateRight(Int.MAX_VALUE))
    observeCaseLine(1L.rotateLeft(Int.MIN_VALUE))
    observeCaseLine(1L.rotateRight(Int.MAX_VALUE))
}

fun mark(n: Int): Int { observeCaseLine(n); return n }
fun combine(a: Int = mark(1), b: Int = a + mark(2), c: Int = mark(3)): Int = a * 100 + b * 10 + c
fun Int.decorate(left: Int = this, right: Int = 2): Int = this + left + right
class M4DefaultBox(val a: Int = mark(4), val b: Int = a + mark(5)) {
    constructor(text: String, n: Int = 5): this(b = n, a = 0)
    fun result(offset: Int = a): Int = a + b + offset
}
private fun caseM9NamedAndDefaultArgumentsPreserveEvaluationOrder() {
    observeCaseLine(combine(c = mark(9), a = mark(7)))
    observeCaseLine(combine())
    observeCaseLine(2.decorate(right = 4))
    observeCaseLine(M4DefaultBox(b = mark(6)).result())
    observeCaseLine(M4DefaultBox("hello").result(offset = 2))
    observeCaseLine(M4DefaultBox().result())
}

interface M4DefaultValue { fun value(n: Int = 21): Int }
open class M4DefaultBase { open fun value(n: Int = 20): Int = n }
class M4DefaultDerived: M4DefaultBase() { override fun value(n: Int): Int = n * 2 }
class M4DefaultDirect: M4DefaultValue { override fun value(n: Int): Int = n + 1 }
inline fun calculate(n: Int = 21, block: (Int) -> Int = { it * 2 }): Int = block(n)
inline fun choose(n: Int = 1, block: () -> Int): Int = block() + n
fun early(): Int { choose(block = { return 42 }); return 0 }
private fun caseM9InheritedInterfaceAndInlineDefaults() {
    val direct = M4DefaultDirect()
    val value: M4DefaultValue = direct
    observeCaseLine(direct.value())
    observeCaseLine(value.value())
    observeCaseLine(M4DefaultDerived().value())
    observeCaseLine(calculate())
    observeCaseLine(calculate(block = { it + 1 }))
    observeCaseLine(calculate(block = { it * 2 }, n = 10))
    observeCaseLine(early())
}

enum class Mode(val code: Int) {
    FIRST(20) { override fun result(): Int = code * 2 },
    SECOND(22) { override fun result(): Int = code + 20 };
    abstract fun result(): Int
    companion object { fun total(): Int = FIRST.code + SECOND.code }
}
enum class Flag { ON { override val value: Int = 42 }; abstract val value: Int }
enum class Empty { ; abstract fun unused(): Int }
private fun caseEnumsEntriesValuesAndConstantBodies() {
    observeCaseLine(Mode.FIRST.name)
    observeCaseLine(Mode.SECOND.ordinal)
    observeCaseLine(Mode.FIRST.result())
    observeCaseLine(Mode.valueOf("SECOND").result())
    observeCaseLine(Mode.total())
    val values = Mode.values()
    values[0] = Mode.SECOND
    observeCaseLine(Mode.values()[0].name)
    observeCaseLine(Mode.entries.size)
    observeCaseLine(Mode.entries[1].name)
    for (mode in Mode.entries) { observeCaseLine(mode.code) }
    try { Mode.valueOf("missing") } catch (error: IllegalArgumentException) { observeCaseLine("missing") }
    observeCaseLine(Flag.ON.value)
    observeCaseLine(Empty.values().size)
}

data class Point(val x: Int, var label: String) { var ignored = 0 }
data class M4DataBox<T>(val value: T)
data class Samples(val value: Double, val flags: IntArray)
data class M4DataNumber(val value: Double)
data class M4DataCustom(val value: Int) { override fun toString(): String = "custom"; override fun hashCode(): Int = 7 }
private fun caseDataClassesComponentsCopyEqualityAndFormatting() {
    val first = Point(21, "left")
    observeCaseLine(first)
    observeCaseLine(first.component1())
    observeCaseLine(first.copy(x = 42))
    observeCaseLine(first.copy())
    val other = Point(21, "left")
    other.ignored = 9
    observeCaseLine(first == other)
    observeCaseLine(first.hashCode() == other.hashCode())
    val (x, label) = first
    observeCaseLine(x); observeCaseLine(label)
    observeCaseLine(M4DataBox("generic").copy().value)
    val array = intArrayOf(1, 2)
    observeCaseLine(Samples(0.5, array))
    observeCaseLine(Samples(0.5, array) == Samples(0.5, array))
    observeCaseLine(Samples(0.5, array) == Samples(0.5, intArrayOf(1, 2)))
    val nan = 0.0 / 0.0
    observeCaseLine(M4DataNumber(nan) == M4DataNumber(nan))
    observeCaseLine(M4DataNumber(-0.0) == M4DataNumber(0.0))
    observeCaseLine(M4DataCustom(1).copy())
    observeCaseLine(M4DataCustom(1).hashCode())
}

sealed class Shape {
    data class Circle(val radius: Int): Shape()
    object Empty: Shape()
}
fun area(shape: Shape): Int = when (shape) {
    is Shape.Circle -> shape.radius * 2
    Shape.Empty -> 0
}
sealed interface Outcome
object Done: Outcome
fun result(outcome: Outcome): Int = when (outcome) { Done -> 42 }
fun classify(value: Any?): Int = when (value) { is Int -> 1; is String? -> 2; else -> 3 }
private fun caseSealedClassesNestedDataAndExhaustiveWhen() {
    observeCaseLine(area(Shape.Circle(21)))
    observeCaseLine(area(Shape.Empty))
    observeCaseLine(Shape.Circle(2).copy(radius = 3))
    val shape: Shape? = null
    observeCaseLine(when (shape) { null -> 7; is Shape.Circle -> 8; Shape.Empty -> 9 })
    observeCaseLine(classify(42)); observeCaseLine(classify(null)); observeCaseLine(classify(false))
    observeCaseLine(result(Done))
}

fun m4InlineObserveGuard(message: String) { observeCaseLine(message) }
inline fun twice(value: Int, block: (Int) -> Int): Int = block(value) + block(value)
inline fun guarded(block: () -> Int): Int {
    try { return block() } finally { m4InlineObserveGuard("guard") }
}
inline fun <T> T.pipe(block: (T) -> T): T = block(this)
inline fun save(noinline block: () -> Int): () -> Int = block
inline fun wrap(crossinline block: () -> Int): () -> Int = { block() }
fun m4InlineEarly(): Int { guarded { return 42 }; return 0 }
fun local(): Int = guarded { if (true) return@guarded 7; 0 }
private fun caseInlineFunctionsExpandCallbacksAndNonLocalReturns() {
    var calls = 0
    observeCaseLine(twice(10) { calls += 1; it + calls })
    observeCaseLine(calls)
    observeCaseLine(m4InlineEarly())
    observeCaseLine(local())
    observeCaseLine(21.pipe { it * 2 })
    observeCaseLine(save { 8 }())
    observeCaseLine(wrap { 9 }())
}

fun trace(n: Int): Int { observeCaseLine(n); return n }
open class Parent(open val number: Int) {
    val copied = number
    init { observeCaseLine(copied) }
}
class Child(override val number: Int): Parent(number)
class Storage {
    var value = trace(1)
        get() { field += 1; return field }
        set(v) { field = v * 2 }
    init { value = 5; observeCaseLine(2) }
    val fixed: Int
    init { this.fixed = trace(3) }
    var raw: Int
        get() = field
    init { raw = 4 }
    constructor(n: Int) { value = n }
    constructor(): this(6) { value = 7 }
    fun readRaw(): Int = raw
}
private fun caseInitializationOrderCustomAccessorsAndConstructorChains() {
    val child = Child(7)
    observeCaseLine(child.number)
    observeCaseLine(child.copied)
    val store = Storage()
    observeCaseLine(store.value)
    observeCaseLine(store.fixed)
    observeCaseLine(store.readRaw())
    store.value += 1
    observeCaseLine(store.value)
}

open class M4CovariantItem { open fun number(): Int = 1 }
class ChildItem: M4CovariantItem() { override fun number(): Int = 2 }
interface Factory { fun create(): M4CovariantItem; val current: M4CovariantItem }
abstract class AbstractFactory: Factory {
    abstract override fun create(): ChildItem
    abstract override val current: ChildItem
}
class Maker: AbstractFactory() {
    override fun create(): ChildItem = ChildItem()
    override val current: ChildItem get() = ChildItem()
}
open class InheritedFactoryBase {
    fun create(): ChildItem = ChildItem()
    val current: ChildItem = ChildItem()
}
class InheritedMaker: InheritedFactoryBase(), Factory
interface A { val amount: Int get() = 3; fun score(): Int = 4 }
interface B: A
class M4InterfaceSuperC: B {
    override val amount: Int get() = super<B>.amount + 1
    override fun score(): Int = super<B>.score() + 1
}
private fun caseAbstractClassesCovariantBridgesAndInterfaceSuper() {
    val factory: Factory = Maker()
    observeCaseLine(factory.create().number())
    observeCaseLine(factory.current.number())
    val abstractFactory: AbstractFactory = Maker()
    observeCaseLine(abstractFactory.create().number())
    val c: A = M4InterfaceSuperC()
    observeCaseLine(c.amount)
    observeCaseLine(c.score())
    val inherited: Factory = InheritedMaker()
    observeCaseLine(inherited.create().number())
    observeCaseLine(inherited.current.number())
}

class InstanceChainOuter(private var value: Int) {
    private fun read(): Int = value
    inner class Inner(val extra: Int = value) {
        fun sum(): Int = read() + extra
        fun change(n: Int) { value = n }
        fun owner(): InstanceChainOuter = this@InstanceChainOuter
        inner class Deep { fun sum(): Int = this@Inner.sum() + this@InstanceChainOuter.read() }
    }
    fun make(): Inner = Inner()
}
class Names(val p0: Int) { inner class Inner(val p1: Int = p0, val p2: Int = p1 + 1) }
private fun caseInnerInstancesAndNestedOuterChains() {
    observeCaseLine(Names(40).Inner().p2)
    val first = InstanceChainOuter(10)
    val second = InstanceChainOuter(20)
    val a = first.Inner(extra = 2)
    val b = second.make()
    observeCaseLine(a.sum()); observeCaseLine(b.sum())
    a.change(30)
    observeCaseLine(a.sum()); observeCaseLine(b.sum())
    observeCaseLine(a.owner() == first)
    observeCaseLine(a.Deep().sum())
}

interface AnonymousCapturedCounter { fun next(): Int }
open class AnonymousCaptureSeedBase(val seed: Int = 10) { open fun next(): Int = seed }
fun counter(start: Int): AnonymousCapturedCounter {
    var n = start
    val first = object: AnonymousCapturedCounter { override fun next(): Int { n++; return n } }
    val second = object: AnonymousCapturedCounter { override fun next(): Int { n += 10; return n } }
    first.next()
    second.next()
    return first
}
class Owner(private var n: Int) {
    private fun read(): Int = n
    fun make(): AnonymousCapturedCounter = object: AnonymousCapturedCounter {
        override fun next(): Int { n++; return read() }
    }
}
private fun caseAnonymousObjectsCaptureAndInitializePerInstance() {
    val a = counter(0); val b = counter(100)
    observeCaseLine(a.next()); observeCaseLine(b.next()); observeCaseLine(a.next())
    var local = 2
    val x = object: AnonymousCaptureSeedBase(seed = local + 1), AnonymousCapturedCounter {
        val initial = local
        init { local += 10 }
        override fun next(): Int = super.next() + local + initial
        fun own(): Int = initial
    }
    observeCaseLine(x.next()); observeCaseLine(x.own()); observeCaseLine(local)
    val owner = Owner(20)
    val c = owner.make(); val d = owner.make()
    observeCaseLine(c.next()); observeCaseLine(d.next())
    val anonymous = object { val answer = 42; fun read(): Int = answer }
    observeCaseLine(anonymous.read())
}

open class CaptureInitializationBase { init { observeCaseLine(value()) }; open fun value(): Int = 0 }
class CaptureInitializationOuter(private val x: Int) {
    open inner class Parent: CaptureInitializationBase() { override fun value(): Int = x }
    inner class Child: Parent()
    fun anonymous(): CaptureInitializationBase = object: Parent() { override fun value(): Int = x + 1 }
}
private fun caseCapturesExistDuringBaseInitializationAndAnonymousDefaults() {
    val x = 42
    val a = object: CaptureInitializationBase() { override fun value(): Int = x }
    val b = object { fun result(n: Int = x): Int = n }
    observeCaseLine(b.result())
    val outer = CaptureInitializationOuter(20)
    outer.Child()
    outer.anonymous()
}

interface Getter<T> { fun get(): T }
fun <T> getter(value: T): Getter<T> = object: Getter<T> { override fun get(): T = value }
class Outer<T>(val value: T) { inner class Inner<U>(val other: U) { fun first(): T = value; fun second(): U = other } }
private fun caseM9GenericAnonymousAndInnerClasses() { val x = Outer(42).Inner("inner"); observeCaseLine(x.first()); observeCaseLine(x.second()); observeCaseLine(getter("anonymous").get()) }

var m4StaticObserved = 0
class M4JvmStaticHolder {
    companion object {
        @JvmStatic fun twice(x: Int): Int = x * 2
        @JvmStatic fun greet(name: String = "world"): String = "hi " + name
    }
}
object M4JvmStaticCounter {
    var calls = 0
    @JvmStatic fun bump(x: Int): Int { calls += 1; return x + 1 }
}
fun m4StaticFetch(): M4JvmStaticCounter { m4StaticObserved += 1; return M4JvmStaticCounter }
private fun caseJvmStaticCompanionCallsPreserveDefaultsAndReceiverEffects() {
    observeCaseLine(M4JvmStaticHolder.Companion.twice(5))
    observeCaseLine(M4JvmStaticHolder.Companion.greet())
    observeCaseLine(M4JvmStaticHolder.Companion.greet("sushi"))
    observeCaseLine(m4StaticFetch().bump(4))
    observeCaseLine(m4StaticObserved)
    observeCaseLine(M4JvmStaticCounter.calls)
}

fun interface Op { fun apply(value: Int): Int; fun tag(): Int = 9 }
fun interface Transform<T> { fun apply(value: T): T }
fun use(op: Op): Int = op.apply(21)
private fun caseSamConstructorsConversionsGenericsAndDefaultMethods() {
    var offset = 1
    val op = Op { value -> value + offset }
    offset = 2
    observeCaseLine(op.apply(40))
    observeCaseLine(op.tag())
    observeCaseLine(use { it * 2 })
    val callback: (Int) -> Int = { it * 3 }
    observeCaseLine(use(callback))
    val transform = Transform<String> { it }
    observeCaseLine(transform.apply("sam"))
    val unit = Op { 7 }
    observeCaseLine(unit.apply(0))
}

class M4TextLengthOther
fun m4TextWithOther(block: M4TextLengthOther.() -> Int): Int = M4TextLengthOther().block()
fun String.implicitLength(): Int = length
fun CharSequence.sequenceLength(): Int = length
fun String.nestedLength(): Int = m4TextWithOther { length }
fun String.shadowedLength(): Int { val length = 7; return length }
class M4TextLengthHolder(val length: Int) {
    fun String.score(): Int = length
    fun run(): Int = "text".score()
}
private fun caseImplicitTextLengthPropertiesUseTheirBoundReceivers() {
    observeCaseLine("a😀".implicitLength())
    val sequence: CharSequence = "text"
    observeCaseLine(sequence.sequenceLength())
    observeCaseLine("outer".nestedLength())
    observeCaseLine("x".shadowedLength())
    observeCaseLine(M4TextLengthHolder(900).run())
}

var reads = 0
var writes = 0
var stored = 10
var value: Int
    get() { reads++; return stored }
    set(v) { writes++; stored = v }
var normalizedReads = 0
var normalized: Int = 10
    get() { normalizedReads++; return field }
    set(v) { field = v * 2 }
class M4IncrementHolder {
    var reads = 0
    var writes = 0
    var stored = 0
    var value: Int
        get() { reads++; return stored }
        set(v) { writes++; stored = v }
}
var receiverCalls = 0
val holder = M4IncrementHolder()
fun makeHolder(): M4IncrementHolder { receiverCalls++; return holder }
private fun <T : Comparable<T>> boundedDescending(): Comparator<T> = object : Comparator<T> {
    override fun compare(a: T, b: T): Int = b.compareTo(a)
}

private interface BoundedMeasure<T> { fun size(value: T): Int }
private fun <T : CharSequence> boundedMeasure(): BoundedMeasure<T> = object : BoundedMeasure<T> {
    override fun size(value: T): Int = value.length
}
private class BoundedWrong

private fun caseBoundedAnonymousOverridesExposeErasedBridges() {
    val comparator = boundedDescending<String>()
    println(comparator.compare("a", "b"))
    println(boundedMeasure<String>().size("abc"))
    @Suppress("UNCHECKED_CAST")
    val wrongComparator = comparator as Comparator<Any>
    try { wrongComparator.compare(BoundedWrong(), BoundedWrong()); println("unexpected") }
    catch (e: ClassCastException) { println("comparator cast") }
    @Suppress("UNCHECKED_CAST")
    val wrongMeasure = boundedMeasure<String>() as BoundedMeasure<Any>
    try { wrongMeasure.size(BoundedWrong()); println("unexpected") }
    catch (e: ClassCastException) { println("measure cast") }
}

private fun casePropertyIncrementDecrementUsesCachedReadsAndSetterResults() {
    observeCaseLine(value++); observeCaseLine("$reads,$writes,$stored")
    observeCaseLine(++value); observeCaseLine("$reads,$writes,$stored")
    observeCaseLine(value--); observeCaseLine("$reads,$writes,$stored")
    observeCaseLine(--value); observeCaseLine("$reads,$writes,$stored")
    observeCaseLine(++normalized); observeCaseLine(normalizedReads)
    observeCaseLine(normalized++); observeCaseLine(normalizedReads)
    observeCaseLine(makeHolder().value++)
    observeCaseLine("$receiverCalls,${holder.reads},${holder.writes},${holder.stored}")
    observeCaseLine(++makeHolder().value)
    observeCaseLine("$receiverCalls,${holder.reads},${holder.writes},${holder.stored}")
    value = value + 1
    observeCaseLine("$reads,$writes,$stored")
}

interface I
operator fun I.invoke(): String = "extension"
class M4NominalC : I
object H { val value = M4NominalC() }
interface F { operator fun invoke(): String }
abstract class M4NominalBase(val fn: F)
object M4NominalTest : M4NominalBase(object : F {
    override fun invoke(): String = M4NominalTest.ok()
}) { fun ok(): String = "member" }
var m4NominalTrace = ""
open class M4NominalAction {
    open operator fun invoke(value: Int = 3): Int { m4NominalTrace += "i"; return value + 10 }
}
class M4NominalDerived : M4NominalAction() {
    override operator fun invoke(value: Int): Int { m4NominalTrace += "v"; return value + 20 }
}
class M4NominalOwner {
    val action: M4NominalAction get() { m4NominalTrace += "g"; return M4NominalDerived() }
}
class M4NominalBox<T>(val action: T)
fun owner(): M4NominalOwner { m4NominalTrace += "r"; return M4NominalOwner() }
fun argument(): Int { m4NominalTrace += "a"; return 2 }
private fun caseConcreteJavaMapGetOrElse() {
    val map = HashMap<Int, String>()
    map.put(1, "stored")
    println(map.getOrElse(1, { "unexpected" }))
    println(map.getOrElse(2, { "missing" }))
}

private fun caseConcreteHashMapGetOrDefault() {
    val hm: kotlin.collections.HashMap<String, Int> = JavaHashMap()
    hm.put("present", 10)
    println(hm.getOrDefault("present", -1))
    println(hm.getOrDefault("missing", -1))

    val nullable: kotlin.collections.HashMap<String, Int?> = JavaHashMap()
    nullable.put("present", null)
    println(nullable.getOrDefault("present", 9))
    println(nullable.getOrDefault("missing", 9))
}

private fun caseNominalPropertyInvocationsReadGetterBeforeArguments() {
    observeCaseLine(H.value()); observeCaseLine(H.value.invoke()); observeCaseLine(H?.value())
    observeCaseLine(M4NominalTest.fn()); observeCaseLine(M4NominalTest.fn.invoke())
    observeCaseLine(owner().action(argument())); observeCaseLine(m4NominalTrace)
    m4NominalTrace = ""
    observeCaseLine(owner().action()); observeCaseLine(m4NominalTrace)
    m4NominalTrace = ""
    val absent: M4NominalOwner? = null
    observeCaseLine(absent?.action(argument())); observeCaseLine(m4NominalTrace)
    val present: M4NominalOwner? = M4NominalOwner()
    observeCaseLine(present?.action(value = argument())); observeCaseLine(m4NominalTrace)
    observeCaseLine(M4NominalBox(M4NominalDerived()).action(4))
}

fun traced(label: String, value: Int): Int {
    observeCaseLine(label)
    return value
}

enum class M4InitMode(val code: Int, val extra: Int = traced("primary-default", 20)) {
    PLAIN(extra = traced("extra", 2), code = traced("code", 1)),
    PRIMARY_BODY(code = traced("body-code", 3)) {
        init { observeCaseLine("primary-body") }
        override fun read(): Int = code + extra + 100
    },
    SECONDARY("plain"),
    SECONDARY_BODY(label = "child") {
        init { observeCaseLine("secondary-body") }
        override fun read(): Int = code + extra + 200
    },
    SECONDARY_EXPLICIT(bonus = traced("bonus", 4), label = "explicit") {
        init { observeCaseLine("explicit-body") }
    };

    init { observeCaseLine("base:" + code) }
    constructor(label: String, bonus: Int = traced("secondary-default", 30))
        : this(traced(label, bonus), 0) {
        observeCaseLine("secondary:" + label)
    }
    open fun read(): Int = code + extra
}

enum class SecondaryOnly {
    FIRST(1) { init { observeCaseLine("only-body") } },
    SECOND(label = "only-delegated");

    constructor(code: Int) { observeCaseLine("only:" + code) }
    constructor(label: String) : this(traced(label, 2))
}

private fun caseEnumEntryInitializationPreservesArgumentBodyAndOrdinalOrder() {
    for (mode in M4InitMode.values()) {
        observeCaseLine(mode.name + ":" + mode.ordinal + ":" + mode.read())
    }
    observeCaseLine(SecondaryOnly.FIRST.ordinal)
    observeCaseLine(SecondaryOnly.SECOND.ordinal)
}

private enum class M8SecondaryColor(val code: Int) {
    RED, NAMED("ab"), BLUE(2);
    constructor() : this(1)
    constructor(label: String, offset: Int = 0) : this(label.length + offset)
}
private fun caseM8SecondaryEnumConstructors() {
    println(M8SecondaryColor.RED.code)
    println(M8SecondaryColor.RED.name)
    println(M8SecondaryColor.RED.ordinal)
    println(M8SecondaryColor.NAMED.code)
    println(M8SecondaryColor.NAMED.name)
    println(M8SecondaryColor.NAMED.ordinal)
    println(M8SecondaryColor.BLUE.code)
    println(M8SecondaryColor.BLUE.name)
    println(M8SecondaryColor.BLUE.ordinal)
}

open class M4SuperDefaultBase(val a: Int = 20, val b: Int = 22)
object M4SuperDefaultChild: M4SuperDefaultBase(b = 42)
enum class Entry(val value: Int = 42) { FIRST, SECOND(value = 21) { override fun read(): Int = value * 2 }; open fun read(): Int = value }
class M4SuperDefaultBox(val value: Int = 1) { constructor(): this(42) }
private fun caseM9ObjectEnumSuperDefaultsAndExplicitNoarg() { observeCaseLine(M4SuperDefaultChild.a); observeCaseLine(M4SuperDefaultChild.b); observeCaseLine(Entry.FIRST.read()); observeCaseLine(Entry.SECOND.read()); observeCaseLine(M4SuperDefaultBox().value) }

fun many(p0: Int = 1, p1: Int = 2, p2: Int = 3, p3: Int = 4, p4: Int = 5, p5: Int = 6, p6: Int = 7, p7: Int = 8, p8: Int = 9, p9: Int = 10, p10: Int = 11, p11: Int = 12, p12: Int = 13, p13: Int = 14, p14: Int = 15, p15: Int = 16, p16: Int = 17, p17: Int = 18, p18: Int = 19, p19: Int = 20, p20: Int = 21, p21: Int = 22, p22: Int = 23, p23: Int = 24, p24: Int = 25, p25: Int = 26, p26: Int = 27, p27: Int = 28, p28: Int = 29, p29: Int = 30, p30: Int = 31, p31: Int = 32, p32: Int = 33, p33: Int = 34): Int = p0 + p31 + p32 + p33
class Wide(val first: Long = 40L, val second: Double = 2.0, val text: String = "wide")
fun fail(): Int { throw IllegalStateException("default") }
fun optional(n: Int = fail()): Int = n
fun nullable(text: String? = null): String? = text
fun direct(n: Int = throw IllegalStateException("direct")): Int = n
inline fun stop(n: Int = throw IllegalStateException("stop")): Int = n
private fun caseM9MultipleMasksWideValuesAndThrowingDefaults() {
    observeCaseLine(many()); observeCaseLine(many(p33 = 1, p0 = 2)); observeCaseLine(many(p31 = 3, p32 = 4))
    val wide = Wide(second = 3.5)
    observeCaseLine(wide.first); observeCaseLine(wide.second); observeCaseLine(wide.text)
    observeCaseLine(optional(n = 42))
    try { observeCaseLine(optional()) } catch (error: IllegalStateException) { observeCaseLine("caught") }
    observeCaseLine(nullable()); observeCaseLine(nullable(text = "provided"))
    try { direct() } catch (error: IllegalStateException) { observeCaseLine("direct") }
    try { stop() } catch (error: IllegalStateException) { observeCaseLine("stop") }
    observeCaseLine(direct(n = 42))
}

object Log { var attempts = 0 }
object Failed {
    init { Log.attempts++; throw IllegalStateException("failed") }
    fun value(): Int = 1
}
enum class Broken { VALUE { init { Log.attempts++; throw IllegalStateException("entry") } } }
private fun caseSingletonAndEnumInitializationFailuresAreCachedByJVM() {
    for (i in 1..2) {
        try { observeCaseLine(Failed.value()) } catch (failure: Throwable) { observeCaseLine(Log.attempts) }
    }
    for (i in 1..2) {
        try { observeCaseLine(Broken.VALUE) } catch (failure: Throwable) { observeCaseLine(Log.attempts) }
    }
}

fun interface NullableSamAction { fun run() }
var nullableSamReads = 0
var nullableSamCalls = 0
fun nullableSamCreate(present: Boolean): (() -> Unit)? {
    nullableSamReads++
    return if (present) ({ nullableSamCalls++ }) else null
}
fun nullableSamAccept(action: NullableSamAction?): Boolean { action?.run(); return action == null }
private fun caseJavaSystemCurrentTimeMillis() {
    val before: Long = System.currentTimeMillis()
    val after: Long = java.lang.System.currentTimeMillis()
    println(before > 0L && after > 0L)
}

private fun caseNullableSAMConversionsPreserveNullAndEvaluateOnce() {
    observeCaseLine(nullableSamAccept(nullableSamCreate(false)))
    observeCaseLine(nullableSamAccept(nullableSamCreate(true)))
    val absent: (() -> Unit)? = null
    val present: (() -> Unit)? = { nullableSamCalls += 2 }
    val direct: () -> Unit = { nullableSamCalls += 4 }
    observeCaseLine(nullableSamAccept(absent))
    observeCaseLine(nullableSamAccept(present))
    observeCaseLine(nullableSamAccept(direct))
    observeCaseLine(nullableSamAccept(null))
    observeCaseLine(nullableSamAccept { nullableSamCalls += 8 })
    observeCaseLine(nullableSamReads)
    observeCaseLine(nullableSamCalls)
}

private interface AnonymousMemberGreeter { fun greet(): String }
private class AnonymousMemberFactory {
    fun make(): AnonymousMemberGreeter = object : AnonymousMemberGreeter {
        override fun greet(): String = "anon-ok"
    }
}
private fun caseAnonymousObjectInsideMemberIsEmittedAndRuns() { observeCaseLine(AnonymousMemberFactory().make().greet()) }

private fun caseUtf32beCharsetReadsResolveForKotlinSource() { observeCaseLine(Charsets.UTF_32BE.name()) }

private fun caseWeakReferenceGetPreservesClassTypeArgument() {
    val typed: WeakReference<String> = WeakReference("typed")
    val value: String? = typed.get()
    observeCaseLine(value?.length)
    val payload = "hello"
    val inferred = WeakReference(payload)
    observeCaseLine(inferred.get()?.length)
    typed.clear()
    observeCaseLine(typed.get() == null)
}

private fun caseJavaCollectionSizeProperty() {
    val eventQueue: Queue<Int> = ArrayDeque<Int>()
    eventQueue.offer(1)
    eventQueue.offer(2)
    observeCaseLine(eventQueue.size)

    val deque = ArrayDeque<Int>()
    deque.offer(3)
    observeCaseLine(deque.size)

    val linked = LinkedList<Int>()
    linked.add(4)
    observeCaseLine(linked.size)

    val heap = PriorityQueue<Int>()
    heap.offer(5)
    observeCaseLine(heap.size)
}

private fun caseJavaLocaleLanguageFields() {
    println(Locale.ENGLISH.language)
    println(Locale.JAPANESE.language)
    println(Locale.JAPAN.language)
}

private fun caseJavaLangDefaultImportIllegalAccessError() { observeCaseLine(IllegalAccessError() != null) }

private fun caseKuu3473CharSequenceAndStringBuilderCodePointMethods() {
    val sequence: CharSequence = "A\uD83D\uDE00B"
    observeCaseLine(sequence.chars().count())
    observeCaseLine(sequence.codePoints().count())
    observeCaseLine(sequence.codePoints().sum())

    val builder = StringBuilder("A\uD83D\uDE00B")
    observeCaseLine(builder.codePointAt(1))
    observeCaseLine(builder.codePointBefore(3))
    observeCaseLine(builder.codePointCount(0, builder.length))
    observeCaseLine(builder.codePointCount(1, 3))
}

private fun caseJavaCharacterUppercaseOverloads() {
    println(Character.toUpperCase('é'))
    println(Character.toUpperCase(0x10428))
}

private fun caseJavaLangStaticsAndQualifiedArrayList() {
    println(System.getProperty("java.specification.version") != null)
    println(java.lang.System.getProperty("KSWIFTK_KUU2895_MISSING", "fallback"))
    println(Math.max(3, 4))
    println(Math.max(3L, 4L))
    println(Math.max(3.0, 4.0))
    println(Math.max(3.0f, 4.0f))
    println(Integer.parseInt("42"))
    println(Character.isDigit('5'))
    println(Character.isDigit(53))
    val list = java.util.ArrayList<Int>()
    println(list.size)
}

class JdkAtomicSourceConfig(val value: String)

class JdkAtomicHolder(val sourceConfig: AtomicReference<JdkAtomicSourceConfig>) {
    fun currentValue(): String? = sourceConfig.get()?.value
}

private fun caseJavaAtomicReferenceMemberCalls() {
    val holder = JdkAtomicHolder(AtomicReference<JdkAtomicSourceConfig>(JdkAtomicSourceConfig("a")))
    println(holder.currentValue())
    holder.sourceConfig.set(JdkAtomicSourceConfig("c"))
    println(holder.currentValue())
    val previous = holder.sourceConfig.getAndSet(JdkAtomicSourceConfig("e"))
    println(previous?.value)
    println(holder.currentValue())
}

private fun caseCollectionJavaStreamBridgeMatchesJDK() {
    val mutableValues = ArrayList<Int>()
    mutableValues.add(1)
    mutableValues.add(2)
    mutableValues.add(3)
    val values: List<Int> = mutableValues
    observeCaseLine(values.stream().mapToInt { it * 2 }.sum())
    observeCaseLine(values.parallelStream().filter { it % 2 == 1 }.count())
    observeCaseLine(values.stream().collect(Collectors.toList<Int>()))
    observeCaseLine(StreamSupport.stream<Int>(values.spliterator(), false).count())
    observeCaseLine(IntStream.range(1, 4).sum())
    observeCaseLine(values.stream().findFirst().get())
    observeCaseLine(IntStream.range(1, 4).findFirst().getAsInt())
    observeCaseLine(values.stream().mapToLong(ToLongFunction<Int> { it.toLong() }).findFirst().getAsLong())
    observeCaseLine(values.stream().mapToDouble(ToDoubleFunction<Int> { it.toDouble() }).findFirst().getAsDouble())
}

private fun caseCharSequenceStreamCallbacksAndShortCircuit() {
    val charsBuilder = StringBuilder("A")
    var intCalls = 0
    var objectCalls = 0
    var objectFilterCalls = 0
    var doubleCalls = 0
    var doubleFilterCalls = 0
    val charsPipeline = (charsBuilder as CharSequence).chars()
        .filter(IntPredicate { intCalls++; it > 65 })
        .mapToObj(IntFunction<Int> { objectCalls++; it })
        .filter(Predicate<Int> { objectFilterCalls++; it > 0 })
        .mapToDouble(ToDoubleFunction<Int> { doubleCalls++; it.toDouble() })
        .filter(DoublePredicate { doubleFilterCalls++; it >= 66.0 })
    charsBuilder.append("BC")
    println("chars-before=$intCalls,$objectCalls,$objectFilterCalls,$doubleCalls,$doubleFilterCalls")
    println("chars-first=" + charsPipeline.findFirst().getAsDouble())
    println("chars-after=$intCalls,$objectCalls,$objectFilterCalls,$doubleCalls,$doubleFilterCalls")

    val pointsBuilder = StringBuilder("A")
    var pointsCalls = 0
    val pointsPipeline = (pointsBuilder as CharSequence).codePoints()
        .filter(IntPredicate { pointsCalls++; it > 65 })
        .mapToObj(IntFunction<Int> { it })
        .filter(Predicate<Int> { it >= 66 })
        .mapToDouble(ToDoubleFunction<Int> { it.toDouble() })
        .filter(DoublePredicate { it > 0.0 })
    pointsBuilder.append("😀B")
    println("points-before=$pointsCalls")
    println("points-sum=" + pointsPipeline.sum())
    println("points-after=$pointsCalls")
}

private fun caseImportedStreamPrimitiveResultTypes() {
    val values = ArrayList<Int>()
    values.add(7)
    val longValues: Stream<Int> = values.stream()
    val doubleValues: Stream<Int> = values.stream()
    println(longValues.mapToLong { it.toLong() }.findFirst().getAsLong())
    println(doubleValues.mapToDouble { it.toDouble() }.findFirst().getAsDouble())
}

private fun caseStringToBigDecimalResolvesAndExecutes() {
    observeCaseLine("1.5".toBigDecimal().toString())
    observeCaseLine("42".toBigDecimal().toString())
    observeCaseLine("1.5".toBigDecimal() > "1.4".toBigDecimal())
}

interface StandaloneM4Named {
    val name: String
    fun label(): String = name
}
open class StandaloneM4Base(val start: Int) {
    protected fun adjusted(value: Int): Int = value + start
    open fun score(): Int = start
}
class StandaloneM4Counter(var count: Int): StandaloneM4Base(count), StandaloneM4Named {
    override val name: String = "counter"
    val doubled: Int get() = count * 2
    init { count += 1 }
    constructor(): this(10) { count += 2 }
    override fun score(): Int = super.score() + count
    fun add(n: Int): Int { count += n; return count }
    fun protectedCall(): Int = adjusted(count)
    private fun secret(): Int = 3
    fun privateCall(): Int = secret()
}
fun standaloneM4Show(x: StandaloneM4Named): String = x.label()
private fun caseClassesConstructorsPropertiesAndDynamicDispatch() {
    val c = StandaloneM4Counter()
    println(c.count)
    c.count = 20
    println(c.add(2))
    println(c.doubled)
    println(c.score())
    println(standaloneM4Show(c))
    val b: StandaloneM4Base = c
    println(b.score())
    println(c.protectedCall())
    println(c.privateCall())
}

fun Int.standaloneM6Twice(): Int = this * 2
fun Int.withOperation(block: Int.() -> Int): Int = block()
fun String?.orFallback(): String = if (this == null) "fallback" else this!!
fun <T> T.standaloneM6Pipe(block: (T) -> T): T = block(this)
class StandaloneM6Counter(var value: Int) {
    private fun add(n: Int): Int { value += n; return value }
    fun make(): (Int) -> Int = { n -> add(n) }
    fun Int.shift(): Int = this + value
    fun run(): Int = 2.shift()
}
class StandaloneM6Outer(val n: Int) { fun score(): Int = n }
class StandaloneM6Inner
class StandaloneM6MemberPriority { fun pick(): Int = 5 }
fun standaloneM6Exercise(): Int {
    val f: StandaloneM6Outer.() -> Int = outer@ {
        val g: StandaloneM6Inner.() -> Int = { score() + this@outer.n }
        g(StandaloneM6Inner())
    }
    return f(StandaloneM6Outer(7))
}
private fun caseExtensionFunctionsReceiverLambdasAndNestedReceivers() {
    println(21.standaloneM6Twice())
    println(20.withOperation { this + 22 })
    println((null as String?).orFallback())
    val c = StandaloneM6Counter(1)
    val change = c.make()
    println(change(2))
    println(c.run())
    val receiver: Int.(Int) -> Int = { other -> this + other }
    println(20.receiver(22))
    println(standaloneM6Exercise())
    println(21.standaloneM6Pipe { it * 2 })
    val pick: StandaloneM6MemberPriority.() -> Int = { 99 }
    println(StandaloneM6MemberPriority().pick())
    val increment: Int.() -> Int = { this + 1 }
    val escaped = { 41.increment() }
    println(escaped())
    val outer: Int.() -> Int = {
        val callback: Int.() -> Int = { this * 2 }
        val inner: StandaloneM6Inner.() -> Int = { callback() }
        inner(StandaloneM6Inner())
    }
    println(outer(21))
}

open class StandaloneM6Parent(val block: () -> Int) { fun result(): Int = block() }
class StandaloneM6Child(start: Int): StandaloneM6Parent({ start + 1 })
interface StandaloneM6Source {
    fun base(): Int
    fun callback(): () -> Int = { base() }
}
class StandaloneM6Impl: StandaloneM6Source { override fun base(): Int = 11 }
interface StandaloneM6Extension<T> { fun T.score(): Int; fun run(value: T): Int = value.score() }
class StandaloneM6IntExtension: StandaloneM6Extension<Int> { override fun Int.score(): Int = this * 2 }
class StandaloneM6Accessor {
    var value: Int = 7
        get() { val read = { val nested = { field }; nested() }; return read() }
        set(value) { val write = { val nested = { field = value }; nested() }; write() }
}
class StandaloneM6Owner(private var number: Int) {
    private fun plus(value: Int): Int { number += value; return number }
    val callback: (Int) -> Int = { value -> plus(value) }
    fun action(): () -> Int = { number += 1; number }
}
private fun caseClosuresInMembersInterfacesAndConstructorArguments() {
    println(StandaloneM6Child(41).result())
    println(StandaloneM6Impl().callback()())
    val owner = StandaloneM6Owner(10)
    println(owner.callback(2))
    println(owner.action()())
    val accessor = StandaloneM6Accessor()
    println(accessor.value)
    accessor.value = 9
    println(accessor.value)
    val extension: StandaloneM6Extension<Int> = StandaloneM6IntExtension()
    println(extension.run(21))
}

fun standaloneM6Operate(block: (Int) -> Int): Int = block(2)
private fun caseLambdaLocalReturnsAndExceptionsPreserveCapturedCells() {
    var total = 0
    val change: (Int) -> Int = action@ { n ->
        try {
            total += n
            if (n < 0) throw IllegalStateException("negative")
            if (n == 0) return@action total
            total
        } finally { println("finally") }
    }
    println(change(3))
    try { change(-1) } catch(e: IllegalStateException) { println(e.message) }
    println(change(0))
    println(standaloneM6Operate { value -> if (value == 2) return@standaloneM6Operate 42; 0 })
    var index = 0
    val callbacks = mutableListOf<() -> Int>()
    for (i in 1..3) { callbacks.add { i } }
    while (index < callbacks.size) { println(callbacks[index]()); index++ }
}

fun standaloneM6Later(callback: (Int) -> Int): () -> Int = { callback(21) }
private fun caseClosuresPreserveLexicalBindingsAndCallableCaptures() {
    val outer = 7
    val read = { outer }
    println(({ val outer = 100; read() + outer })())
    val typed = { left: Int, right: Int -> left + right }
    val callback = standaloneM6Later { typed(it, it) }
    println(callback())
    var operation: ((Int) -> Int)? = null
    val replace = { operation = { it * 2 } }
    replace()
    println(operation!!(21))
    val callbacks = mutableListOf<() -> Int>()
    for (i in 1..3) {
        var value = i
        callbacks.add { value += 10; value }
    }
    println(callbacks[0]())
    println(callbacks[1]())
    println(callbacks[0]())
    val wide = 20L
    val decimal = 0.5
    println(({ wide + decimal })())
}

class StandaloneM50Box<T>(var value: T) { fun get(): T = value }
fun <T> standaloneM50Identity(value: T): T = value
fun <T: Any> standaloneM50Bounded(value: T): T = value
fun <T: Any> standaloneM50Maybe(value: T?): T? = value
private fun caseGenericClassesAndFunctionsExecute() {
    val text = StandaloneM50Box<String>("hello")
    println(text.get())
    text.value = "changed"
    println(text.value)
    val number = StandaloneM50Box(21)
    println(number.get() * 2)
    println(standaloneM50Identity<Int>(7))
    println(standaloneM50Identity("inferred"))
    println(standaloneM50Bounded("bound"))
    println(standaloneM50Maybe<String>(null))
    val optional: Int? = 8
    println(optional!! + 1)
    println(optional == 8)
    println(standaloneM50Maybe<Int>(null) ?: 7)
    val nan: Double? = 0.0 / 0.0
    val zero: Double? = -0.0
    println(nan == nan)
    println(zero == 0.0)
    val erased: Any? = nan
    println(erased == nan)
}

fun standaloneM51Sum(values: IntArray): Int { var total = 0; for (value in values) { total += value }; return total }
private fun casePrimitiveAndReferenceArraysExecute() {
    val values = intArrayOf(2, 3, 4)
    values[1] = 8
    values[2] += 1
    println(values.size)
    println(standaloneM51Sum(values))
    val zero = LongArray(2)
    zero[0] = 9L
    println(zero[0] + zero[1])
    val words = arrayOf("one", "two")
    words[1] = "three"
    for (word in words) { println(word) }
    val nullable = arrayOfNulls<String>(2)
    nullable[0] = "ok"
    println(nullable[0])
    println(nullable[1])
    val nested = arrayOf(intArrayOf(6))
    println(nested[0][0])
    println(booleanArrayOf(true, false)[1])
    println(doubleArrayOf(1.5, 2.5)[0])
}

class StandaloneM52Failure(message: String): RuntimeException(message)
fun standaloneM52Returning(): Int {
    try { return 7 } finally { println("return-finally") }
}
fun standaloneM52Nested(): Int {
    try {
        try { throw IllegalArgumentException("inner") }
        finally { println("inner-finally") }
    } catch (e: RuntimeException) { println(e.message); return 9 }
    finally { println("outer-finally") }
}
private fun caseExceptionsCatchFinallyAndEscapingControlFlow() {
    val result = try { throw StandaloneM52Failure("failure"); 0 }
        catch (e: IllegalArgumentException) { 1 }
        catch (e: StandaloneM52Failure) { println(e.message); 42 }
        finally { println("finally") }
    println(result)
    println(standaloneM52Returning())
    println(standaloneM52Nested())
    for (i in 1..3) {
        try { if (i == 1) continue; if (i == 2) break }
        finally { println(i) }
    }
    try { println(intArrayOf(1)[5]) }
    catch (e: IndexOutOfBoundsException) { println("bounds") }
    try { val n = 0; println(10 / n) }
    catch (e: ArithmeticException) { println("divide") }
}

interface StandaloneM53Transform<T> { fun apply(value: T): T }
class StandaloneM53Increment: StandaloneM53Transform<Int> { override fun apply(value: Int): Int = value + 1 }
class StandaloneM53Echo: StandaloneM53Transform<String> { override fun apply(value: String): String = value }
interface StandaloneM53Source<T> { fun get(): T }
class StandaloneM53IntSource: StandaloneM53Source<Int> { override fun get(): Int = 12 }
interface StandaloneM53Named { fun name(): String }
class StandaloneM53Name: StandaloneM53Named { override fun name(): String = "bounded" }
fun <T: StandaloneM53Named> standaloneM53Same(value: T): T = value
fun <T: Number> standaloneM53Number(value: T): Int = value.toInt()
private fun caseGenericInterfaceBridgesAndBounds() {
    val increment: StandaloneM53Transform<Int> = StandaloneM53Increment()
    println(increment.apply(41))
    val echo: StandaloneM53Transform<String> = StandaloneM53Echo()
    println(echo.apply("bridge"))
    val source: StandaloneM53Source<Int> = StandaloneM53IntSource()
    println(source.get())
    println(standaloneM53Same(StandaloneM53Name()).name())
    println(standaloneM53Number(42L))
}

class StandaloneM54Box(val number: Int)
open class StandaloneM54Parent(val number: Int)
class StandaloneM54Child(): StandaloneM54Parent(try { val zero = 0; 10 / zero } catch(e: ArithmeticException) { 11 })
fun standaloneM54Shadow(): Int {
    val x = 1
    try { val x = 2; return x } finally { println(x) }
}
fun standaloneM54Replace(): Int { try { return 7 } finally { return 8 } }
fun standaloneM54ReplaceException(flag: Boolean): Int {
    try {
        try { return 1 }
        finally { println("inner"); if (flag) throw IllegalStateException("replacement"); return 2 }
    } finally { println("outer") }
}
fun standaloneM54LexicalBreak(): Int {
    var n = 0
    while (n < 2) {
        try { while (n < 2) { n++; return 7 } }
        finally { break }
    }
    return 9
}
private fun caseFinallyLexicalScopesOverridesAndPendingConstructors() {
    println(standaloneM54Shadow())
    println(standaloneM54Replace())
    println(standaloneM54ReplaceException(false))
    try { println(standaloneM54ReplaceException(true)) } catch(e: IllegalStateException) { println(e.message) }
    println(standaloneM54LexicalBreak())
    val box = StandaloneM54Box(try { throw IllegalArgumentException("arg"); 0 } catch(e: IllegalArgumentException) { 42 })
    println(box.number)
    println(StandaloneM54Child().number)
    try {
        try { throw IllegalArgumentException("first") }
        catch(e: IllegalArgumentException) { throw IllegalStateException("catch") }
        finally { println("catch-finally") }
    } catch(e: IllegalStateException) { println(e.message) }
    val erased: Any = 42
    println(erased is Int)
    println(erased as? String)
    try { println(erased as String) } catch(e: ClassCastException) { println("cast") }
}

interface StandaloneM80Provider {
    fun get(): Int
    companion object { fun answer(): Int = 42 }
}
open class StandaloneM80Base(protected val n: Int) { init { println("base") }; open fun value(): Int = n }
object StandaloneM80Answer: StandaloneM80Base(20), StandaloneM80Provider {
    init { println("answer") }
    override fun value(): Int = n + 22
    override fun get(): Int = value()
}
private fun caseObjectsInheritClassesAndInterfaces() { println(StandaloneM80Answer.get()); println(StandaloneM80Answer.value()); println(StandaloneM80Provider.answer()) }

object StandaloneM81Counter {
    var value = 1
    val self = StandaloneM81Counter
    val delayed: Int
    init { println("counter"); value += 1; delayed = 42 }
    fun add(n: Int): Int { value += n; return value }
}
class StandaloneM81Factory private constructor(private val value: Int) {
    private fun read(): Int = value
    companion object Named {
        private val offset: Int
        init { offset = 20 }
        fun create(n: Int): StandaloneM81Factory = StandaloneM81Factory(n + offset)
        fun read(factory: StandaloneM81Factory): Int = factory.read()
    }
}
private fun caseObjectsCompanionsInitializationAndPrivateAccess() {
    println(StandaloneM81Counter.add(40))
    println(StandaloneM81Counter.value)
    println(StandaloneM81Counter.delayed)
    println(StandaloneM81Counter == StandaloneM81Counter.self)
    println(StandaloneM81Factory.read(StandaloneM81Factory.create(22)))
    println(StandaloneM81Factory.Named.read(StandaloneM81Factory.create(1)))
}

class StandaloneReceiver0Converter(private val action: Int.() -> String) {
    fun lexical(value: Int): String = value.action()
    fun explicit(value: Int): String = action.invoke(value)
    fun snapshot(value: Int): String { val callback = action; return callback(value) }
}
class StandaloneReceiver0Holder(val action: Int.() -> String)
var standaloneReceiver0Reads = 0
val standaloneReceiver0Tracked: String.(Int) -> String
    get() { standaloneReceiver0Reads += 1; return { n -> this + n.toString() } }
inline fun standaloneReceiver0InlineReceiver(value: Int, action: Int.() -> String): String = value.action()
private fun caseCallablePropertiesSeparateDispatchAndFunctionReceivers() {
    val converter = StandaloneReceiver0Converter { "n=" + this.toString() }
    println(converter.lexical(7))
    println(converter.explicit(8))
    println(converter.snapshot(9))
    val holder = StandaloneReceiver0Holder { "h=" + this.toString() }
    println(holder.action(10))
    println(holder.action.invoke(11))
    println(standaloneReceiver0InlineReceiver(12) { "i=" + this.toString() })
    val absent: String? = null
    println(absent?.standaloneReceiver0Tracked(1)); println(standaloneReceiver0Reads)
    println("x".standaloneReceiver0Tracked(2)); println(standaloneReceiver0Reads)
    val present: String? = "y"
    println(present?.standaloneReceiver0Tracked(3)); println(standaloneReceiver0Reads)
}

open class StandaloneReceiver2Base(protected val value: Int) {
    fun read(): Int = value
}
open class StandaloneReceiver2Owner(value: Int) : StandaloneReceiver2Base(value) {
    fun StandaloneReceiver2Owner.direct(): Int = read() + this@StandaloneReceiver2Owner.read()
    fun StandaloneReceiver2Owner.capture(): () -> Int = { read() + this@StandaloneReceiver2Owner.read() }
    fun <T : StandaloneReceiver2Owner> T.generic(): Int = read() + this@StandaloneReceiver2Owner.read()
    fun StandaloneReceiver2Owner.peer(): Int = read() + this@StandaloneReceiver2Owner.read()
    fun StandaloneReceiver2Owner.forward(): Int = this.peer()
    fun run(other: StandaloneReceiver2Owner) {
        println(other.direct())
        println(other.capture()())
        println(other.generic())
        println(other.forward())
    }
}
class StandaloneReceiver2Offset(private val offset: Int) {
    fun StandaloneReceiver2Offset.direct(): Int = offset + this@StandaloneReceiver2Offset.offset
    fun readOffset(): Int = offset
    fun StandaloneReceiver2Offset.method(): Int = readOffset() + this@StandaloneReceiver2Offset.offset
    fun StandaloneReceiver2Offset.capture(): () -> Int = { offset + this@StandaloneReceiver2Offset.offset }
    fun StandaloneReceiver2Offset.defaulted(extra: Int = offset): Int = extra + this@StandaloneReceiver2Offset.offset
    fun run(other: StandaloneReceiver2Offset) {
        println(other.direct())
        println(other.method())
        println(other.capture()())
        println(other.defaulted())
    }
}
private fun caseMemberExtensionsPreferTheirOwnReceiverForUnqualifiedMembers() { StandaloneReceiver2Offset(10).run(StandaloneReceiver2Offset(4)); StandaloneReceiver2Owner(10).run(StandaloneReceiver2Owner(4)) }

fun Char.code(): Int { print("F"); return this.code + 10 }
operator fun Int.invoke(): Int = this + 1000
fun Char.standaloneScopeImplicit(): Int = code()
fun Char.category(): Int = 20
fun Char.directionality(): Int = 30
fun standaloneScopeSource(): Char { print("R"); return 'a' }
private fun caseCharPropertyNamesPreserveUserExtensionInvocations() {
    println('a'.code())
    println('a'.code)
    println(standaloneScopeSource().code())
    val present: Char? = 'b'
    val absent: Char? = null
    println(present?.code()); println(absent?.code())
    println('a'.category()); println('a'.directionality())
    println('a'.standaloneScopeImplicit())
}

@RequiresOptIn annotation class StandaloneScopeExampleExperimental
@StandaloneScopeExampleExperimental fun standaloneScopeChecked(): Int = 42
private fun caseFileOptInEnablesExperimentalCalls() { println(standaloneScopeChecked()) }

class Optional<T>

fun standaloneJdkFirst(stream: java.util.stream.Stream<String>): java.util.Optional<String> = stream.findFirst()
private fun caseStreamFindFirstUsesJavaOptionalWhenUserDeclaresOptional() {
    println("ok")
}

fun describeComparatorSam(c: Comparator<Int>, a: Int, b: Int) = c.compare(a, b)
private fun caseBundledComparatorSam() {
    val c = Comparator<Int> { a, b -> b - a }
    println(describeComparatorSam(c, 1, 2))
    println(describeComparatorSam(c, 2, 1))
    println(describeComparatorSam(c, 5, 5))
    val byLength: Comparator<String> = Comparator { a, b -> a.length - b.length }
    println(byLength.compare("ab", "abc"))
    println(byLength.compare("abc", "a"))
}

private class StandaloneReceiverCompoundProbe(private val label: String, seed: Int) {
    private var stored = seed
    var amount: Int
        get() { println("get:$label"); return stored }
        set(value) { println("set:$label:$value"); stored = value }

    private fun StandaloneReceiverCompoundProbe.change() {
        println(amount)
        amount += 2
        println(amount)
        println(this@StandaloneReceiverCompoundProbe.amount)
        this@StandaloneReceiverCompoundProbe.amount += 5
        println(this@StandaloneReceiverCompoundProbe.amount)
    }
    fun run(other: StandaloneReceiverCompoundProbe) {
        other.change()
    }
}
private fun caseSameTypePropertyReceiverOrder() {
    StandaloneReceiverCompoundProbe("owner", 10).run(StandaloneReceiverCompoundProbe("extension", 4))
}

fun main() {
    println("[same_type_property_receiver_order]")
    caseSameTypePropertyReceiverOrder()
    println("[stream_find_first_uses_java_optional_when_user_declares_optional]")
    caseStreamFindFirstUsesJavaOptionalWhenUserDeclaresOptional()
    println("[char_property_names_preserve_user_extension_invocations]")
    caseCharPropertyNamesPreserveUserExtensionInvocations()
    println("[file_opt_in_enables_experimental_calls]")
    caseFileOptInEnablesExperimentalCalls()
    println("[callable_properties_separate_dispatch_and_function_receivers]")
    caseCallablePropertiesSeparateDispatchAndFunctionReceivers()
    println("[member_extensions_prefer_their_own_receiver_for_unqualified_members]")
    caseMemberExtensionsPreferTheirOwnReceiverForUnqualifiedMembers()
    println("[objects_inherit_classes_and_interfaces]")
    caseObjectsInheritClassesAndInterfaces()
    println("[objects_companions_initialization_and_private_access]")
    caseObjectsCompanionsInitializationAndPrivateAccess()
    println("[generic_classes_and_functions_execute]")
    caseGenericClassesAndFunctionsExecute()
    println("[primitive_and_reference_arrays_execute]")
    casePrimitiveAndReferenceArraysExecute()
    println("[exceptions_catch_finally_and_escaping_control_flow]")
    caseExceptionsCatchFinallyAndEscapingControlFlow()
    println("[generic_interface_bridges_and_bounds]")
    caseGenericInterfaceBridgesAndBounds()
    println("[finally_lexical_scopes_overrides_and_pending_constructors]")
    caseFinallyLexicalScopesOverridesAndPendingConstructors()
    println("[classes_constructors_properties_and_dynamic_dispatch]")
    caseClassesConstructorsPropertiesAndDynamicDispatch()
    println("[extension_functions_receiver_lambdas_and_nested_receivers]")
    caseExtensionFunctionsReceiverLambdasAndNestedReceivers()
    println("[closures_in_members_interfaces_and_constructor_arguments]")
    caseClosuresInMembersInterfacesAndConstructorArguments()
    println("[lambda_local_returns_and_exceptions_preserve_captured_cells]")
    caseLambdaLocalReturnsAndExceptionsPreserveCapturedCells()
    println("[closures_preserve_lexical_bindings_and_callable_captures]")
    caseClosuresPreserveLexicalBindingsAndCallableCaptures()
    println("[anonymous_object_inside_member_is_emitted_and_runs]")
    standaloneOutput = ""
    caseAnonymousObjectInsideMemberIsEmittedAndRuns()
    if (!standaloneOutput.equals("anon-ok\n")) throw IllegalStateException("Unexpected anonymous_object_inside_member_is_emitted_and_runs output")
    println("[utf32be_charset_reads_resolve_for_kotlin_source]")
    standaloneOutput = ""
    caseUtf32beCharsetReadsResolveForKotlinSource()
    if (!standaloneOutput.equals("UTF-32BE\n")) throw IllegalStateException("Unexpected utf32be_charset_reads_resolve_for_kotlin_source output")
    println("[java_locale_language_fields]")
    caseJavaLocaleLanguageFields()
    println("[weak_reference_get_preserves_class_type_argument]")
    standaloneOutput = ""
    caseWeakReferenceGetPreservesClassTypeArgument()
    if (!standaloneOutput.equals("5\n5\ntrue\n")) throw IllegalStateException("Unexpected weak_reference_get_preserves_class_type_argument output")
    println("[java_collection_size_property]")
    standaloneOutput = ""
    caseJavaCollectionSizeProperty()
    if (!standaloneOutput.equals("2\n1\n1\n1\n")) throw IllegalStateException("Unexpected java_collection_size_property output")
    println("[java_lang_default_import_illegal_access_error]")
    standaloneOutput = ""
    caseJavaLangDefaultImportIllegalAccessError()
    if (!standaloneOutput.equals("true\n")) throw IllegalStateException("Unexpected java_lang_default_import_illegal_access_error output")
    println("[kuu3473_char_sequence_and_string_builder_code_point_methods]")
    standaloneOutput = ""
    caseKuu3473CharSequenceAndStringBuilderCodePointMethods()
    if (!standaloneOutput.equals("4\n3\n128643\n128512\n128512\n3\n1\n")) throw IllegalStateException("Unexpected kuu3473_char_sequence_and_string_builder_code_point_methods output")
    println("[java_character_uppercase_overloads]")
    caseJavaCharacterUppercaseOverloads()
    println("[java_lang_statics_and_qualified_arraylist]")
    caseJavaLangStaticsAndQualifiedArrayList()
    println("[java_atomic_reference_member_calls]")
    caseJavaAtomicReferenceMemberCalls()
    println("[collection_java_stream_bridge_matches_jdk]")
    standaloneOutput = ""
    caseCollectionJavaStreamBridgeMatchesJDK()
    if (!standaloneOutput.equals("12\n2\n[1, 2, 3]\n3\n6\n1\n1\n1\n1.0\n")) throw IllegalStateException("Unexpected collection_java_stream_bridge_matches_jdk output")
    println("[char_sequence_stream_callbacks_and_short_circuit]")
    caseCharSequenceStreamCallbacksAndShortCircuit()
    println("[imported_stream_primitive_result_types]")
    caseImportedStreamPrimitiveResultTypes()
    println("[string_to_big_decimal_resolves_and_executes]")
    standaloneOutput = ""
    caseStringToBigDecimalResolvesAndExecutes()
    if (!standaloneOutput.equals("1.5\n42\ntrue\n")) throw IllegalStateException("Unexpected string_to_big_decimal_resolves_and_executes output")
    println("[jdk_available_charsets]")
    caseJdkAvailableCharsets()
    println("[jdk_default_charset]")
    caseJdkDefaultCharset()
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
    println("[local_tailrec_functions_become_loops_with_defaults]")
    standaloneOutput = ""
    caseLocalTailrecFunctionsBecomeLoopsWithDefaults()
    if (!standaloneOutput.equals("5050\n705082704\n")) throw IllegalStateException("Unexpected local_tailrec_functions_become_loops_with_defaults output")
    println("[tailrec_calls_become_loops_with_defaults_and_argument_snapshots]")
    standaloneOutput = ""
    caseTailrecCallsBecomeLoopsWithDefaultsAndArgumentSnapshots()
    if (!standaloneOutput.equals("5000050000\n21\n0\n4\n0\n0\n")) throw IllegalStateException("Unexpected tailrec_calls_become_loops_with_defaults_and_argument_snapshots output")
    println("[tailrec_loops_and_ordinary_member_default_calls]")
    standaloneOutput = ""
    caseTailrecLoopsAndOrdinaryMemberDefaultCalls()
    if (!standaloneOutput.equals("0\n0\n0\n7\n42\n")) throw IllegalStateException("Unexpected tailrec_loops_and_ordinary_member_default_calls output")
    println("[user_functions_shadow_builder_names]")
    standaloneOutput = ""
    caseUserFunctionsShadowBuilderNames()
    if (!standaloneOutput.equals("42\n43\n")) throw IllegalStateException("Unexpected user_functions_shadow_builder_names output")
    println("[multiline_delimited_binary_expressions]")
    caseMultilineDelimitedBinaryExpressions()
    println("[tailrec_explicit_returns_inside_expression_children]")
    standaloneOutput = ""
    caseTailrecExplicitReturnsInsideExpressionChildren()
    if (!standaloneOutput.equals("0\n0\n0\n0\n0\n0\n0\n0\n0\n0\n")) throw IllegalStateException("Unexpected tailrec_explicit_returns_inside_expression_children output")
    println("[tailrec_constructor_arguments_abandon_uninitialized_receivers]")
    standaloneOutput = ""
    caseTailrecConstructorArgumentsAbandonUninitializedReceivers()
    if (!standaloneOutput.equals("0\n0\n1\n2\n")) throw IllegalStateException("Unexpected tailrec_constructor_arguments_abandon_uninitialized_receivers output")
    println("[tailrec_nullable_extension_safe_calls_preserve_null]")
    standaloneOutput = ""
    caseTailrecNullableExtensionSafeCallsPreserveNull()
    if (!standaloneOutput.equals("7\nnull\n")) throw IllegalStateException("Unexpected tailrec_nullable_extension_safe_calls_preserve_null output")
    println("[generic_numeric_carriers_unbox_before_promotion]")
    standaloneOutput = ""
    caseGenericNumericCarriersUnboxBeforePromotion()
    if (!standaloneOutput.equals("4.0\n2.0\n4.0\n2.0\n4\n2.0\n4\n2.0\n4\n4\nc\n0\ntrue\n2.0\n4.0\ncast\n")) throw IllegalStateException("Unexpected generic_numeric_carriers_unbox_before_promotion output")
    println("[numeric_carrier_safe_compare_to_uses_evaluated_receiver]")
    standaloneOutput = ""
    caseNumericCarrierSafeCompareToUsesEvaluatedReceiver()
    if (!standaloneOutput.equals("RA-1\nRnull\n1\n-1\nnull\n-1\n-1\n-1\n4\n")) throw IllegalStateException("Unexpected numeric_carrier_safe_compare_to_uses_evaluated_receiver output")
    println("[generic_signed_integer_bounds_accept_fitting_constants]")
    standaloneOutput = ""
    caseGenericSignedIntegerBoundsAcceptFittingConstants()
    if (!standaloneOutput.equals("127\n-128\n32767\n-32768\n1\n1\n1\n1\n")) throw IllegalStateException("Unexpected generic_signed_integer_bounds_accept_fitting_constants output")
    println("[primitive_bound_compound_and_comparison_preserve_user_dispatch]")
    standaloneOutput = ""
    casePrimitiveBoundCompoundAndComparisonPreserveUserDispatch()
    if (!standaloneOutput.equals("3.0\n2.0\n3\n-1\n-1\n-1\n5\n7\nb\na\nb\n")) throw IllegalStateException("Unexpected primitive_bound_compound_and_comparison_preserve_user_dispatch output")
    println("[immutable_comparable_primitive_boxes_use_direct_comparison]")
    standaloneOutput = ""
    caseImmutableComparablePrimitiveBoxesUseDirectComparison()
    if (!standaloneOutput.equals("SA-1\n1\n-255\n-255\n-77\nU-255\n-77\n-255\nRA-77\n")) throw IllegalStateException("Unexpected immutable_comparable_primitive_boxes_use_direct_comparison output")
    println("[nullable_comparable_upper_bound_comparison_after_null_checks]")
    standaloneOutput = ""
    caseNullableComparableUpperBoundComparisonAfterNullChecks()
    if (!standaloneOutput.equals("true\n")) throw IllegalStateException("Unexpected nullable_comparable_upper_bound_comparison_after_null_checks output")
    println("[inner_class_reads_inherited_outer_property_receiver]")
    standaloneOutput = ""
    caseInnerClassReadsInheritedOuterPropertyReceiver()
    if (!standaloneOutput.equals("7\n")) throw IllegalStateException("Unexpected inner_class_reads_inherited_outer_property_receiver output")
    println("[two_interface_parents_with_distinct_defaults_dispatch]")
    standaloneOutput = ""
    caseTwoInterfaceParentsWithDistinctDefaultsDispatch()
    if (!standaloneOutput.equals("L\nR\nbase\n")) throw IllegalStateException("Unexpected two_interface_parents_with_distinct_defaults_dispatch output")
    println("[compound_assignment_uses_nearest_property_receiver_and_outer_operator_receiver]")
    standaloneOutput = ""
    caseCompoundAssignmentUsesNearestPropertyReceiverAndOuterOperatorReceiver()
    if (!standaloneOutput.equals("0\n1\n")) throw IllegalStateException("Unexpected compound_assignment_uses_nearest_property_receiver_and_outer_operator_receiver output")
    println("[local_compound_assignment_shadowing_property_uses_member_extension_receiver]")
    standaloneOutput = ""
    caseLocalCompoundAssignmentShadowingPropertyUsesMemberExtensionReceiver()
    if (!standaloneOutput.equals("1\n2\n")) throw IllegalStateException("Unexpected local_compound_assignment_shadowing_property_uses_member_extension_receiver output")
    println("[nested_with_uses_outer_member_extension_operator_receiver]")
    standaloneOutput = ""
    caseNestedWithUsesOuterMemberExtensionOperatorReceiver()
    if (!standaloneOutput.equals("2\n")) throw IllegalStateException("Unexpected nested_with_uses_outer_member_extension_operator_receiver output")
    println("[inherited_method_generic_bound_bridges]")
    standaloneOutput = ""
    caseInheritedMethodGenericBoundBridges()
    if (!standaloneOutput.equals("7\n9\n11\n13\nint:17\nnarrow:19\n")) throw IllegalStateException("Unexpected inherited_method_generic_bound_bridges output")
    println("[constant_string_concatenation_folds_to_interned_literal]")
    standaloneOutput = ""
    caseConstantStringConcatenationFoldsToInternedLiteral()
    if (!standaloneOutput.equals("true\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\ntrue\nfalse\nfalse\nfalse\nfalse\nfalse\ntrue\n")) throw IllegalStateException("Unexpected constant_string_concatenation_folds_to_interned_literal output")
    println("[enum_relational_operators_compare_ordinals]")
    standaloneOutput = ""
    caseEnumRelationalOperatorsCompareOrdinals()
    if (!standaloneOutput.equals("true\ntrue\ntrue\nfalse\n-1\n")) throw IllegalStateException("Unexpected enum_relational_operators_compare_ordinals output")
    println("[method_owner_index_preserves_data_class_and_delegation_behavior]")
    standaloneOutput = ""
    caseMethodOwnerIndexPreservesDataClassAndDelegationBehavior()
    if (!standaloneOutput.equals("x\nhello\nworld\n")) throw IllegalStateException("Unexpected method_owner_index_preserves_data_class_and_delegation_behavior output")
    println("[kuu2886_vararg_can_appear_alongside_other_parameters]")
    standaloneOutput = ""
    caseKuu2886VarargCanAppearAlongsideOtherParameters()
    if (!standaloneOutput.equals("1:2\n1:2\n1:0\n5\n4\n")) throw IllegalStateException("Unexpected kuu2886_vararg_can_appear_alongside_other_parameters output")
    println("[tailrec_keeps_lambda_finally_and_non_tail_calls_ordinary]")
    standaloneOutput = ""
    caseTailrecKeepsLambdaFinallyAndNonTailCallsOrdinary()
    if (!standaloneOutput.equals("0\n3\n4\n3\n")) throw IllegalStateException("Unexpected tailrec_keeps_lambda_finally_and_non_tail_calls_ordinary output")
    println("[safe_chain_indexed_access_skips_index_on_null_receiver]")
    standaloneOutput = ""
    caseSafeChainIndexedAccessSkipsIndexOnNullReceiver()
    if (!standaloneOutput.equals("true\n0\n40\n1\n")) throw IllegalStateException("Unexpected safe_chain_indexed_access_skips_index_on_null_receiver output")
    println("[safe_chain_indexed_access_handles_unit_terminated_and_nested]")
    standaloneOutput = ""
    caseSafeChainIndexedAccessHandlesUnitTerminatedAndNested()
    if (!standaloneOutput.equals("unit 0\n-1\ntrue\n3\n1\n")) throw IllegalStateException("Unexpected safe_chain_indexed_access_handles_unit_terminated_and_nested output")
    println("[user_defined_range_to_operators_use_their_declared_return_types]")
    standaloneOutput = ""
    caseUserDefinedRangeToOperatorsUseTheirDeclaredReturnTypes()
    if (!standaloneOutput.equals("3\n7\nsum=7\nsum=11\n5\n6\n")) throw IllegalStateException("Unexpected user_defined_range_to_operators_use_their_declared_return_types output")
    println("[take_unless_filters_receiver_like_upstream]")
    standaloneOutput = ""
    caseTakeUnlessFiltersReceiverLikeUpstream()
    if (!standaloneOutput.equals("null\nhi\nnull\ntrue\n-1\n5\n7\n3\n9\n5\n")) throw IllegalStateException("Unexpected take_unless_filters_receiver_like_upstream output")
    println("[take_unless_early_return_inside_try_reads_finally_assignment]")
    standaloneOutput = ""
    caseTakeUnlessEarlyReturnInsideTryReadsFinallyAssignment()
    if (!standaloneOutput.equals("\n11\n")) throw IllegalStateException("Unexpected take_unless_early_return_inside_try_reads_finally_assignment output")
    println("[inherited_generic_defaults_box_primitive_arguments]")
    standaloneOutput = ""
    caseInheritedGenericDefaultsBoxPrimitiveArguments()
    if (!standaloneOutput.equals("9!\n10!\n11?\n12!\n13!\n14!\nnull\n21!\n1.5!\n")) throw IllegalStateException("Unexpected inherited_generic_defaults_box_primitive_arguments output")
    println("[integer_bit_operations_execute_from_bundled_j_v_m_stdlib]")
    standaloneOutput = ""
    caseIntegerBitOperationsExecuteFromBundledJVMStdlib()
    if (!standaloneOutput.equals("2\n4\n28\n8\n4\n0\n32\n32\n31\n0\n64\n64\n63\n-2147483648\n1\n-9223372036854775808\n1\n1\n2\n1\n2\n")) throw IllegalStateException("Unexpected integer_bit_operations_execute_from_bundled_j_v_m_stdlib output")
    println("[m9_named_and_default_arguments_preserve_evaluation_order]")
    standaloneOutput = ""
    caseM9NamedAndDefaultArgumentsPreserveEvaluationOrder()
    if (!standaloneOutput.equals("9\n7\n2\n799\n1\n2\n3\n133\n8\n6\n4\n14\n7\n4\n5\n17\n")) throw IllegalStateException("Unexpected m9_named_and_default_arguments_preserve_evaluation_order output")
    println("[m9_inherited_interface_and_inline_defaults]")
    standaloneOutput = ""
    caseM9InheritedInterfaceAndInlineDefaults()
    if (!standaloneOutput.equals("22\n22\n40\n42\n22\n20\n42\n")) throw IllegalStateException("Unexpected m9_inherited_interface_and_inline_defaults output")
    println("[enums_entries_values_and_constant_bodies]")
    standaloneOutput = ""
    caseEnumsEntriesValuesAndConstantBodies()
    if (!standaloneOutput.equals("FIRST\n1\n40\n42\n42\nFIRST\n2\nSECOND\n20\n22\nmissing\n42\n0\n")) throw IllegalStateException("Unexpected enums_entries_values_and_constant_bodies output")
    println("[data_classes_components_copy_equality_and_formatting]")
    standaloneOutput = ""
    caseDataClassesComponentsCopyEqualityAndFormatting()
    if (!standaloneOutput.equals("Point(x=21, label=left)\n21\nPoint(x=42, label=left)\nPoint(x=21, label=left)\ntrue\ntrue\n21\nleft\ngeneric\nSamples(value=0.5, flags=[1, 2])\ntrue\nfalse\ntrue\nfalse\ncustom\n7\n")) throw IllegalStateException("Unexpected data_classes_components_copy_equality_and_formatting output")
    println("[sealed_classes_nested_data_and_exhaustive_when]")
    standaloneOutput = ""
    caseSealedClassesNestedDataAndExhaustiveWhen()
    if (!standaloneOutput.equals("42\n0\nCircle(radius=3)\n7\n1\n2\n3\n42\n")) throw IllegalStateException("Unexpected sealed_classes_nested_data_and_exhaustive_when output")
    println("[inline_functions_expand_callbacks_and_non_local_returns]")
    standaloneOutput = ""
    caseInlineFunctionsExpandCallbacksAndNonLocalReturns()
    if (!standaloneOutput.equals("23\n2\nguard\n42\nguard\n7\n42\n8\n9\n")) throw IllegalStateException("Unexpected inline_functions_expand_callbacks_and_non_local_returns output")
    println("[initialization_order_custom_accessors_and_constructor_chains]")
    standaloneOutput = ""
    caseInitializationOrderCustomAccessorsAndConstructorChains()
    if (!standaloneOutput.equals("0\n7\n0\n1\n2\n3\n15\n3\n4\n35\n")) throw IllegalStateException("Unexpected initialization_order_custom_accessors_and_constructor_chains output")
    println("[abstract_classes_covariant_bridges_and_interface_super]")
    standaloneOutput = ""
    caseAbstractClassesCovariantBridgesAndInterfaceSuper()
    if (!standaloneOutput.equals("2\n2\n2\n4\n5\n2\n2\n")) throw IllegalStateException("Unexpected abstract_classes_covariant_bridges_and_interface_super output")
    println("[m9_generic_anonymous_and_inner_classes]")
    standaloneOutput = ""
    caseM9GenericAnonymousAndInnerClasses()
    if (!standaloneOutput.equals("42\ninner\nanonymous\n")) throw IllegalStateException("Unexpected m9_generic_anonymous_and_inner_classes output")
    println("[jvm_static_companion_calls_preserve_defaults_and_receiver_effects]")
    standaloneOutput = ""
    caseJvmStaticCompanionCallsPreserveDefaultsAndReceiverEffects()
    if (!standaloneOutput.equals("10\nhi world\nhi sushi\n5\n1\n1\n")) throw IllegalStateException("Unexpected jvm_static_companion_calls_preserve_defaults_and_receiver_effects output")
    println("[sam_constructors_conversions_generics_and_default_methods]")
    standaloneOutput = ""
    caseSamConstructorsConversionsGenericsAndDefaultMethods()
    if (!standaloneOutput.equals("42\n9\n42\n63\nsam\n7\n")) throw IllegalStateException("Unexpected sam_constructors_conversions_generics_and_default_methods output")
    println("[collection_predicate_indices_match_traversal_and_failure]")
    standaloneOutput = ""
    caseCollectionPredicateIndicesMatchTraversalAndFailure()
    if (!standaloneOutput.equals("1\n3\n-1\n2\n3\n-1\n")) throw IllegalStateException("Unexpected collection_predicate_indices_match_traversal_and_failure output")
    println("[object_initializer_ignores_unrelated_secondary_constructor_parameters]")
    standaloneOutput = ""
    caseObjectInitializerIgnoresUnrelatedSecondaryConstructorParameters()
    if (!standaloneOutput.equals("1\n2\n")) throw IllegalStateException("Unexpected object_initializer_ignores_unrelated_secondary_constructor_parameters output")
    println("[implicit_java_class_uses_the_active_receiver]")
    standaloneOutput = ""
    caseImplicitJavaClassUsesTheActiveReceiver()
    if (!standaloneOutput.equals("Inspector\ntrue\nString\nlocal\n")) throw IllegalStateException("Unexpected implicit_java_class_uses_the_active_receiver output")
    println("[elvis_on_non_null_primitive_skips_fallback]")
    standaloneOutput = ""
    caseElvisOnNonNullPrimitiveSkipsFallback()
    if (!standaloneOutput.equals("left\ntrue\nright\nfalse\ntrue\n")) throw IllegalStateException("Unexpected elvis_on_non_null_primitive_skips_fallback output")
    println("[safe_property_assignment_skips_right_hand_side_for_null]")
    standaloneOutput = ""
    caseSafePropertyAssignmentSkipsRightHandSideForNull()
    if (!standaloneOutput.equals("receiver\nreceiver\nrhs\nset\n")) throw IllegalStateException("Unexpected safe_property_assignment_skips_right_hand_side_for_null output")
    println("[implicit_text_length_properties_use_their_bound_receivers]")
    standaloneOutput = ""
    caseImplicitTextLengthPropertiesUseTheirBoundReceivers()
    if (!standaloneOutput.equals("3\n4\n5\n7\n4\n")) throw IllegalStateException("Unexpected implicit_text_length_properties_use_their_bound_receivers output")
    println("[bounded_anonymous_overrides_and_erased_bridges]")
    caseBoundedAnonymousOverridesExposeErasedBridges()
    println("[property_increment_decrement_uses_cached_reads_and_setter_results]")
    standaloneOutput = ""
    casePropertyIncrementDecrementUsesCachedReadsAndSetterResults()
    if (!standaloneOutput.equals("10\n1,1,11\n12\n3,2,12\n12\n4,3,11\n10\n6,4,10\n22\n2\n22\n3\n0\n1,1,1,1\n2\n2,3,2,2\n7,5,11\n")) throw IllegalStateException("Unexpected property_increment_decrement_uses_cached_reads_and_setter_results output")
    println("[concrete_java_map_get_or_else]")
    caseConcreteJavaMapGetOrElse()
    println("[concrete_hash_map_get_or_default]")
    caseConcreteHashMapGetOrDefault()
    println("[nominal_property_invocations_read_getter_before_arguments]")
    standaloneOutput = ""
    caseNominalPropertyInvocationsReadGetterBeforeArguments()
    if (!standaloneOutput.equals("extension\nextension\nextension\nmember\nmember\n22\nrgav\n23\nrgv\nnull\n\n22\ngav\n24\n")) throw IllegalStateException("Unexpected nominal_property_invocations_read_getter_before_arguments output")
    println("[enum_entry_initialization_preserves_argument_body_and_ordinal_order]")
    standaloneOutput = ""
    caseEnumEntryInitializationPreservesArgumentBodyAndOrdinalOrder()
    if (!standaloneOutput.equals("extra\ncode\nbase:1\nbody-code\nprimary-default\nbase:3\nprimary-body\nsecondary-default\nplain\nbase:30\nsecondary:plain\nsecondary-default\nchild\nbase:30\nsecondary:child\nsecondary-body\nbonus\nexplicit\nbase:4\nsecondary:explicit\nexplicit-body\nPLAIN:0:3\nPRIMARY_BODY:1:123\nSECONDARY:2:30\nSECONDARY_BODY:3:230\nSECONDARY_EXPLICIT:4:4\nonly:1\nonly-body\nonly-delegated\nonly:2\n0\n1\n")) throw IllegalStateException("Unexpected enum_entry_initialization_preserves_argument_body_and_ordinal_order output")
    println("[m8_secondary_enum_constructors]")
    caseM8SecondaryEnumConstructors()
    println("[m9_object_enum_super_defaults_and_explicit_noarg]")
    standaloneOutput = ""
    caseM9ObjectEnumSuperDefaultsAndExplicitNoarg()
    if (!standaloneOutput.equals("20\n42\n42\n42\n42\n")) throw IllegalStateException("Unexpected m9_object_enum_super_defaults_and_explicit_noarg output")
    println("[m9_multiple_masks_wide_values_and_throwing_defaults]")
    standaloneOutput = ""
    caseM9MultipleMasksWideValuesAndThrowingDefaults()
    if (!standaloneOutput.equals("100\n68\n42\n40\n3.5\nwide\n42\ncaught\nnull\nprovided\ndirect\nstop\n42\n")) throw IllegalStateException("Unexpected m9_multiple_masks_wide_values_and_throwing_defaults output")
    println("[java_system_current_time_millis]")
    caseJavaSystemCurrentTimeMillis()
    println("[singleton_and_enum_initialization_failures_are_cached_by_j_v_m]")
    standaloneOutput = ""
    caseSingletonAndEnumInitializationFailuresAreCachedByJVM()
    if (!standaloneOutput.equals("1\n1\n2\n2\n")) throw IllegalStateException("Unexpected singleton_and_enum_initialization_failures_are_cached_by_j_v_m output")
    println("[nullable_assertion_messages_before_unboxing]")
    caseNullableAssertionsThrowMessageLessNullPointerExceptionBeforeUnboxing()
    println("[nullable_numeric_bounds_keep_non_null_evidence]")
    caseNullableNumericBoundsUseNonNullEvidence()
    println("[nullable_s_a_m_conversions_preserve_null_and_evaluate_once]")
    standaloneOutput = ""
    caseNullableSAMConversionsPreserveNullAndEvaluateOnce()
    if (!standaloneOutput.equals("true\nfalse\ntrue\nfalse\nfalse\ntrue\nfalse\n2\n15\n")) throw IllegalStateException("Unexpected nullable_s_a_m_conversions_preserve_null_and_evaluate_once output")
    println("[inner_instances_and_nested_outer_chains]")
    standaloneOutput = ""
    caseInnerInstancesAndNestedOuterChains()
    if (!standaloneOutput.equals("41\n12\n40\n32\n40\ntrue\n62\n")) throw IllegalStateException("Unexpected inner_instances_and_nested_outer_chains output")
    println("[anonymous_objects_capture_and_initialize_per_instance]")
    standaloneOutput = ""
    caseAnonymousObjectsCaptureAndInitializePerInstance()
    if (!standaloneOutput.equals("12\n112\n13\n17\n2\n12\n21\n22\n42\n")) throw IllegalStateException("Unexpected anonymous_objects_capture_and_initialize_per_instance output")
    println("[captures_exist_during_base_initialization_and_anonymous_defaults]")
    standaloneOutput = ""
    caseCapturesExistDuringBaseInitializationAndAnonymousDefaults()
    if (!standaloneOutput.equals("42\n42\n20\n21\n")) throw IllegalStateException("Unexpected captures_exist_during_base_initialization_and_anonymous_defaults output")
    println("[constructor_delegation_lookup]")
    caseConstructorDelegationLookup()
    println("[bundledComparatorSam]")
    caseBundledComparatorSam()
}

private fun caseNullableAssertionsThrowMessageLessNullPointerExceptionBeforeUnboxing() {
    val n: Int? = null
    val s: String? = null
    try { println(n!!) }
    catch (e: Exception) { println("${e.javaClass.simpleName}: ${e.message}") }
    try { println(s!!.length) }
    catch (e: Exception) { println("${e.javaClass.simpleName}: ${e.message}") }
}

fun <T : Double?> numericNullAsserted(v: T): Double = v!! * v!!
fun <T : Double?> numericNullChecked(v: T): Double = if (v != null) v * v else 0.0
fun <T : Double?, U : T?> numericNullTransitive(v: U): Double = v!! * v!!
fun <T : Double?, U : T?> numericNullTransitiveChecked(v: U): Double = if (v != null) v * v else 0.0
private fun caseNullableNumericBoundsUseNonNullEvidence() {
    println(numericNullAsserted(2.0)); println(numericNullChecked(2.0)); println(numericNullChecked<Double?>(null))
    try { println(numericNullAsserted<Double?>(null)) } catch (e: NullPointerException) { println("null") }
    println(numericNullTransitive<Double?, Double?>(2.0))
    try { println(numericNullTransitive<Double?, Double?>(null)) } catch (e: NullPointerException) { println("null") }
    println(numericNullTransitiveChecked<Double?, Double?>(2.0))
    println(numericNullTransitiveChecked<Double?, Double?>(null))
}

private open class DelegationLookupProbeBase(val value: Int) {
    constructor(label: String) : this(label.length)
}
private class DelegationLookupProbeChild(value: Int) : DelegationLookupProbeBase(value) {
    constructor(label: String) : this(label.length + 10)
}
private class DelegationLookupProbeEmpty
private enum class DelegationLookupProbeEnum(val code: Int) {
    FIRST(1), SECOND("ab");
    constructor(label: String) : this(label.length)
}
private fun caseConstructorDelegationLookup() {
    println(DelegationLookupProbeChild("abc").value)
    println(DelegationLookupProbeBase("abcd").value)
    val anonymous = object : DelegationLookupProbeBase("abcde") {}
    println(anonymous.value)
    val empty = DelegationLookupProbeEmpty()
    println(empty === empty)
    val anonymousObject = object {}
    println(anonymousObject === anonymousObject)
    println(DelegationLookupProbeEnum.FIRST.code)
    println(DelegationLookupProbeEnum.SECOND.code)
    println(DelegationLookupProbeEnum.SECOND.ordinal)
}
