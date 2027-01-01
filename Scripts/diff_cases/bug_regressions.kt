import java.math.MathContext
import java.math.RoundingMode
import java.util.Random as JavaRandom
import kotlin.concurrent.getOrSet
import kotlin.concurrent.atomics.AtomicArray
import kotlin.concurrent.atomics.AtomicInt
import kotlin.concurrent.atomics.AtomicReference
import kotlin.random.Random
import kotlin.random.asJavaRandom
import java.util.EnumSet
import java.util.EnumSet as ModifierSet
import kotlin.random.asKotlinRandom
import kotlin.random.nextUBytes
import kotlin.random.nextUInt
import kotlin.random.nextULong
import kotlin.ranges.UIntRange
import kotlin.ranges.ULongRange
import kotlin.time.Instant
import kotlin.time.Duration
import kotlin.time.DurationUnit
import kotlin.time.TimeSource
import kotlin.time.toDuration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.Duration.Companion.milliseconds
import java.util.StringJoiner
import java.util.Properties

// KUU-3400: primitive numeric conversions to BigDecimal.
private fun case_kuu3400_primitive_to_big_decimal() {
    println(Int.MIN_VALUE.toBigDecimal())
    println(Int.MAX_VALUE.toBigDecimal())
    println(Long.MIN_VALUE.toBigDecimal())
    println(Long.MAX_VALUE.toBigDecimal())
    println(1.5.toBigDecimal())
    println(0.1.toBigDecimal())
    println(12345.toBigDecimal(MathContext(3, RoundingMode.HALF_UP)))
    println(12345L.toBigDecimal(MathContext(3, RoundingMode.DOWN)))
    println(1.235.toBigDecimal(MathContext(3, RoundingMode.HALF_EVEN)))
    println(999.toBigDecimal(MathContext(2, RoundingMode.HALF_UP)))
    println(0.1.toBigDecimal(MathContext.UNLIMITED))
}

private fun case_kuu1142_private_use_surrogate_collision() {
    println(StringBuilder("\uE000")[0].code)
    println("\uE000"[0].code)
    val text = "\uE000\uE7FF\uE800\uD800x\uDFFF\uD800\uDC00"
    println(text.length)
    for (ch in text) println(ch.code)
    val builder = StringBuilder(text)
    println(builder.length)
    for (ch in builder.toString()) println(ch.code)
    println("\uD800".compareTo("\uE000"))
    println("\uD800\uDC00" < "\uE000")
    println(text.replace("\uE000", "a")[3].code)
    println(text.replace("\uE800", "b")[3].code)
    println(text.indexOf('\uD800'))
    println(text.indexOf('\uE800'))
    println("\uE800\uE000")
    val raw = """"""
    println(raw.length)
    println(raw[0].code)
    println(raw[1].code)
    println("$raw\uE800".length)
    val privateUse = "\uE000\uE7FF\uE800"
    println(privateUse.encodeToByteArray().decodeToString() == privateUse)
    println(listOf(privateUse).toString().length)
    println('\uE800'.toString().length)
    println('\uD800'.toString()[0].code)
    println(listOf('\uE800', '\uE000').toString().length)
    println("[%3s]".format("\uE800").length)
    println("[%3c]".format('\uE800').length)
    println("%h".format("\uE800"))
    println("\uD800\uE000".replace('\uD800', 'z'))
    println("\uD800\uE000".replaceFirst("\uE000", "z")[0].code)
}

private fun case_kuu2018_thread_local_initial_value() {
 val local = object : ThreadLocal<String>() { override fun initialValue(): String = "value" }
 println(local.get())
 println(local.get())
}

class Value {
    fun reset(): String = "reset"
}

class ProtectedLocal : ThreadLocal<String>() {
    protected override fun initialValue(): String = "protected"
}

private fun case_kuu2018_thread_local_contracts() {
    var calls = 0
    val local: ThreadLocal<String> = object : ThreadLocal<String>() {
        override fun initialValue(): String {
            calls++
            return "value"
        }
    }
    println(local.get())
    println(local.get())
    println(local.getOrSet { "unused" })
    println(calls)
    println(ProtectedLocal().get())

    var nullCalls = 0
    val nullable = object : ThreadLocal<String>() {
        override fun initialValue(): String? {
            nullCalls++
            return null
        }
    }
    println(nullable.get())
    println(nullable.get())
    println(nullCalls)
    println(nullable.getOrSet { "fallback" })
    println(nullable.get())
    println(nullCalls)

    val direct = ThreadLocal<String>()
    println(direct.get())
    println(direct.getOrSet { "direct" })
    println(direct.getOrSet { "unused" })
    val ints = ThreadLocal<Int>()
    println(ints.getOrSet { 42 })
    println(ints.get())
    println(ints.getOrSet { 99 })
    val values = object : ThreadLocal<Value>() {
        override fun initialValue() = Value()
    }
    println(values.get().reset())
}

// KUU-1110: CharDirectionality uses the standard enum API.
private fun caseKuu1110CharDirectionalityEnumAPI() {
    println('a'.directionality)
    println(' '.directionality)
    println(CharDirectionality.UNDEFINED)
    println('a'.directionality.name)
    println('a'.directionality.toString())
    println(CharDirectionality.valueOf("WHITESPACE"))
    println(enumValues<CharDirectionality>().size)
    for (entry in enumValues<CharDirectionality>()) {
        println(entry.name + ":" + entry.ordinal)
        println(CharDirectionality.valueOf(entry.name) == entry)
        println(CharDirectionality.valueOf(entry.name) != entry)
    }
    println('a'.directionality == CharDirectionality.LEFT_TO_RIGHT)
    println('a'.directionality == CharDirectionality.WHITESPACE)
    println('a'.directionality != CharDirectionality.WHITESPACE)
    println(when (' '.directionality) {
        CharDirectionality.WHITESPACE -> "space"
        else -> "other"
    })
}

// KUU-2067: KotlinPoet's accessor modifier set needs EnumSet.noneOf(Class<E>).

enum class Kind { ONE, TWO, THREE }
enum class Other { ONE }
class Plain

fun empty(type: java.lang.Class<Kind>): MutableSet<Kind> = EnumSet.noneOf(type)

private fun case_kuu2067_enum_set_none_of() {
    val type: java.lang.Class<Kind> = Kind.ONE.javaClass
    val set = empty(type)
    println(set.size)
    println(set.isEmpty())
    println(set.add(Kind.THREE))
    println(set.add(Kind.ONE))
    println(set.add(Kind.THREE))
    println(set.addAll(listOf(Kind.TWO, Kind.ONE)))
    println(set.joinToString(","))
    println(set.contains(Kind.TWO))
    println(set.remove(Kind.TWO))
    println(set.joinToString(","))
    println(set.retainAll(setOf(Kind.THREE)))
    println(set.joinToString(","))
    set.add(Kind.ONE)
    val iterator = set.iterator()
    println(iterator.next())
    iterator.remove()
    println(set.joinToString(","))
    println(set.removeAll(setOf(Kind.THREE)))
    println(set.isEmpty())
    set.add(Kind.TWO)
    set.clear()
    println(set.size)

    val first: ModifierSet<Kind> = ModifierSet.noneOf(type)
    val second = EnumSet.noneOf(type)
    println(first === second)
    first.add(Kind.TWO)
    println(second.size)
    val erased: Any = first
    println(erased is EnumSet<*>)
    println(erased is MutableSet<*>)
    println(first == setOf(Kind.TWO))

    @Suppress("UNCHECKED_CAST")
    val unsafe = first as MutableSet<Any?>
    try {
        unsafe.add(Other.ONE)
    } catch (_: ClassCastException) {
        println("wrong enum")
    }
    try {
        unsafe.add(null)
    } catch (_: NullPointerException) {
        println("null element")
    }
    println(unsafe.contains(Other.ONE))
    println(unsafe.remove(null))
    println(first.joinToString(","))

    val absentType: java.lang.Class<Kind>? = null
    try {
        EnumSet.noneOf(absentType)
    } catch (_: NullPointerException) {
        println("null class")
    }
    @Suppress("UNCHECKED_CAST")
    val wrongType = Plain().javaClass as java.lang.Class<Kind>
    try {
        EnumSet.noneOf(wrongType)
    } catch (_: ClassCastException) {
        println("non-enum class")
    }
    val control = HashSet<Kind>()
    control.add(Kind.ONE)
    println(control.contains(Kind.ONE))
    println(control.remove(Kind.ONE))
    println(control.contains(Kind.ONE))
    val keys = hashMapOf(Kind.ONE to "one", Kind.TWO to "two")
    println(keys[Kind.ONE])
    println(keys.remove(Kind.ONE))
    println(keys[Kind.ONE])
}

// KUU-1326: Throwable API parity with Kotlin/JVM.
private fun case_kuu1326_no_when_branch_matched_exception() {
    val cause = RuntimeException("cause")
    println(NoWhenBranchMatchedException().message)
    println(NoWhenBranchMatchedException(null as String?).message)
    println(NoWhenBranchMatchedException("missing").message)
    val withCause = NoWhenBranchMatchedException(null, cause)
    println(withCause.message)
    println(withCause.cause === cause)
    val explicitMessage = NoWhenBranchMatchedException("explicit", cause)
    println(explicitMessage.message)
    println(explicitMessage.cause === cause)
    val causeOnly = NoWhenBranchMatchedException(cause)
    println(causeOnly.message)
    println(causeOnly.cause === cause)
    println(NoWhenBranchMatchedException(null as Throwable?).message)
    println(NoWhenBranchMatchedException(null, null).cause == null)
}

private fun caseThrowableSuppressedExceptionsRuntime() {
    val primary = RuntimeException("primary")
    primary.addSuppressed(IllegalStateException("suppressed1"))
    primary.addSuppressed(IllegalArgumentException("suppressed2"))

    val suppressed = primary.suppressedExceptions
    println(suppressed.size)
    println(suppressed[0].message)
    println(suppressed[1].message)
}

private fun caseThrowableStringTemplateConcatIllegalState() {
    try {
        throw IllegalStateException("existing type test")
    } catch (e: IllegalStateException) {
        println("interp existing: $e")
        println("plus existing: " + e)
        println(e)
    }
}

private fun caseThrowableStringTemplateConcatArithmetic() {
    val n = 1
    val zero = 0
    try {
        println(n / zero)
    } catch (e: ArithmeticException) {
        println("interp arith: $e")
        println("plus arith: " + e)
        println(e)
    }
}

private fun caseTodoNotImplementedError() {
    try {
        TODO()
    } catch (e: NotImplementedError) {
        println(e.message)
    }
    try {
        TODO("later")
    } catch (e: Error) {
        println(e.message)
    }
    try {
        TODO("rendered")
    } catch (e: Throwable) {
        println(e)
    }
}

// KUU-1326: Throwable API parity with Kotlin/JVM.
private fun case_kuu1326_throwable_suppressed_array() {
    val primary: Throwable = RuntimeException("primary")
    val empty: Array<Throwable> = primary.suppressed
    println(empty.size)
    val first = IllegalStateException("first")
    primary.addSuppressed(first)
    val snapshot: Array<Throwable> = primary.suppressed
    println(snapshot.size)
    println(snapshot[0] === first)
    snapshot[0] = Exception("replacement")
    println(primary.suppressed[0].message)
    primary.addSuppressed(IllegalArgumentException("second"))
    println(snapshot.size)
    println(primary.suppressed.size)
    println(primary.suppressed[1].message)
    println(primary.getSuppressed().size)
    println(primary.suppressedExceptions.size)
    println(RuntimeException("subtype").suppressed.size)
}

// KUU-1366: ArrayDeque<E> : AbstractMutableList<E> — collection extensions,
// member iterator(), `is` checks, and interface dispatch all agree with JVM.

private fun case_kuu1366_arraydeque_list_hierarchy() {
    val d = ArrayDeque(listOf(1, 2, 3))

    // Collection extensions that failed to resolve while ArrayDeque had no supertype.
    println(d.toList())
    println(d.map { it * 2 })
    println(d.singleOrNull() ?: "not-single")
    println(ArrayDeque(listOf(7)).singleOrNull())

    // Member iterator() and static-type for-in.
    println(d.iterator().next())
    val buf = StringBuilder()
    for (x in d) buf.append(x).append(';')
    println(buf.toString())

    // Static `is` checks fold through the declared hierarchy.
    println(d is List<Int>)
    println(d is Collection<Int>)
    println(d is MutableList<Int>)
    println(d is Iterable<Int>)

    // MutableList-typed receivers dispatch to deque members.
    val m: MutableList<Int> = d
    m[0] = 0
    m.add(1, 9)
    println(m.removeAt(2))
    println(d.toList())
    println(m.removeFirst())
    println(m.removeLast())
    println(m.first())
    println(m.toList())
}

// KUU-1390: upstream Kotlin has no `HexFormat.Number` companion preset; the
// supported spelling for a "0x"-prefixed number format is the `number` DSL
// (`HexFormat { number.prefix = "0x" }`). This case pins JVM parity for that
// path — the exact output the missing-preset report was after ("0x000000ff").
private fun case_kuu1390_hexformat_number_dsl() {
    val numberFormat = HexFormat { number.prefix = "0x" }

    // Int.toHexString keeps full 8-digit padding after the "0x" prefix.
    println(255.toHexString(numberFormat))          // 0x000000ff
    println(0.toHexString(numberFormat))            // 0x00000000
    println((-1).toHexString(numberFormat))         // 0xffffffff

    // Long.toHexString keeps full 16-digit padding.
    println(255L.toHexString(numberFormat))         // 0x00000000000000ff

    // Parsing strips the required "0x" prefix (case-insensitive).
    println("0xff".hexToInt(numberFormat))          // 255
    println("0XFF".hexToInt(numberFormat))          // 255
    println("0x000000ff".hexToInt(numberFormat))    // 255
    println("0xffffffffffffffff".hexToLong(numberFormat))  // -1
}

private fun case_kuu3907_filterto_arraylist_capacity_destination() {
    // KUU-3907: a capacity-only constructor destination left the element type
    // parameter unfixed; the `C : MutableCollection<in T>` bound must steer it
    // to the concrete ArrayList<String> rather than a stale type variable.
    val list = listOf("a", "bb").filterTo(ArrayList(1)) { it.isNotEmpty() }
    val typed: ArrayList<String> = list
    println(typed)

    val mutable: MutableList<String> = listOf("x").filterTo(ArrayList(2)) { true }
    println(mutable)

    // ktor-utils StringValues.kt shape: destination stored through MutableMap.set.
    val values = mutableMapOf<String, MutableList<String>>()
    for (entry in mapOf("k" to listOf("v1", "v2")).entries) {
        val kept = entry.value.filterTo(ArrayList(entry.value.size)) { it.isNotEmpty() }
        values[entry.key] = kept
    }
    println(values)

    // Other receivers and HOFs sharing the `C : MutableCollection<in T>` bound.
    println(sequenceOf(1, 2, 3).filterTo(ArrayList(2)) { it > 1 })
    println(arrayOf("p", "q").mapTo(ArrayList(2)) { it + it })
    println(listOf("a", null, "b").filterNotNullTo(ArrayList(3)))
    println(listOf(5, 6).filterNotTo(ArrayList(1)) { it > 5 })
}

// KUU-4026: removeIf resolves on JVM as the java.util.Collection default
// method, so it must be available on every MutableCollection receiver —
// MutableList, MutableSet, and the MutableMap entries/keys/values views —
// removing through MutableIterator.remove and returning whether the
// collection changed.
private fun case_kuu4026_mutable_collection_remove_if() {
    val l = mutableListOf(1, 2, 3, 4)
    println(l.removeIf { it % 2 == 0 })
    println(l)
    println(l.removeIf { it > 10 })

    val s = mutableSetOf(1, 2, 3, 4)
    println(s.removeIf { it % 2 == 0 })
    println(s)

    val ls = linkedSetOf(1, 2, 3, 4)
    println(ls.removeIf { it < 3 })
    println(ls)

    val m = mutableMapOf(1 to "a", 2 to "b", 3 to "c")
    println(m.entries.removeIf { it.key == 2 })
    println(m)
    println(m.keys.removeIf { it == 1 })
    println(m)
    println(m.values.removeIf { it == "c" })
    println(m)

    val ll = java.util.LinkedList<Int>()
    ll.add(1)
    ll.add(2)
    ll.add(3)
    println(ll.removeIf { it == 2 })
    println(ll)

    val dq = ArrayDeque<Int>()
    dq.add(1)
    dq.add(2)
    dq.add(3)
    println(dq.removeIf { it == 2 })
    println(dq)

    val typed: MutableCollection<Int> = mutableListOf(5, 6, 7)
    println(typed.removeIf { it < 7 })
    println(typed)
    val failureSet: MutableCollection<Int?> = linkedSetOf(null, 1, 2, 3)
    val removeVisits = mutableListOf<Int?>()
    try {
        failureSet.removeIf { value ->
            removeVisits.add(value)
            if (value == 2) error("removeIf stop")
            value == null
        }
    } catch (e: IllegalStateException) { println(e.message) }
    println(removeVisits)
    println(failureSet)
    println(failureSet.removeIf { it == null })
}

private fun case_kuu4100_tocollection_arraydeque_destination() {
    println(listOf(1, 2).toCollection(ArrayDeque()))
    println(listOf(3, 4).toCollection(ArrayDeque<Int>()))
    println(listOf(5).toCollection(ArrayDeque(4)))
    println(listOf(6, 7).toCollection(mutableListOf()))
    println(listOf(8).toCollection(ArrayList()))
    println(sequenceOf(9, 10).toCollection(ArrayDeque()))
    val named: ArrayDeque<Int> = listOf(11, 12).toCollection(ArrayDeque())
    println(named)
}

private fun case_kuu4392_destination_factory_inference() {
    // KUU-4392: argument-less destination factories must infer their type
    // arguments from the enclosing `C : MutableCollection<in T>` /
    // `M : MutableMap<in K, in V>` bound like kotlinc.
    println(listOf(1, null, 3).filterNotNullTo(mutableListOf()))
    println(listOf(1, 2, 3).filterNotNullTo(mutableListOf()))
    println(listOf(1, null, 3).filterNotNullTo(mutableSetOf()))
    println(listOf(1, null, 3).filterNotNullTo(ArrayDeque()))
    val nullable: List<Int?> = listOf(4, null, 6)
    println(nullable.filterNotNullTo(mutableListOf()))
    println(sequenceOf(1, null, 2).filterNotNullTo(mutableListOf()).toList())

    val map = mapOf(1 to "a", 2 to "b", 3 to "c")
    println(map.filterTo(mutableMapOf()) { it.key > 1 })
    println(map.filterNotTo(mutableMapOf()) { it.key > 1 })

    println(listOf(1, 2).mapTo(mutableListOf()) { it })
    println(listOf(1, 2).filterTo(mutableListOf()) { true })
    println(listOf(1, 2).flatMapTo(mutableListOf()) { listOf(it) })
    println(listOf("a", "b").associateTo(mutableMapOf()) { it to it.length })
}

// KUU-4447: MutableMap.entries.remove(e) must use Entry equality (key AND
// value), matching contains() — not require the entry object to originate
// from the same map. JVM EntrySet.remove uses matchValue=true.
private fun case_kuu4447_map_entries_remove_equivalent() {
    val m = mutableMapOf("b" to 3, "c" to 4)
    println(m.entries.remove(m.entries.first { it.key == "b" }))
    println(m)

    // Equivalent entry from a different map removes the pair.
    val foreign = mutableMapOf("c" to 4).entries.first()
    println(m.entries.remove(foreign))
    println(m)

    // Same key, different value must NOT remove.
    val m2 = mutableMapOf("x" to 1)
    val wrongValue = mutableMapOf("x" to 9).entries.first()
    println(m2.entries.remove(wrongValue))
    println(m2)

    // Detached read-only Map.Entry also removes by equality.
    val m3 = mutableMapOf("k" to "v")
    val detached = mapOf("k" to "v").entries.first()
    println(m3.entries.remove(detached))
    println(m3)

    // removeAll driven by a foreign entries set.
    val a = mutableMapOf("p" to 1, "q" to 2)
    val b = mutableMapOf("p" to 1)
    println(a.entries.removeAll(b.entries))
    println(a)
}

// KUU-4448: every constructor form declared by the bundled collection
// classes must keep compiling — the Sema viability probe added for the
// arity fix must not reject valid calls.
private fun case_kuu4448_collection_ctor_valid() {
    println(ArrayList<Int>().size)
    println(ArrayList<Int>(10).size)
    println(ArrayList(listOf(1, 2, 3)).size)
    println(ArrayList<String>(listOf("a")).size)
    println(HashSet<Int>().size)
    println(HashSet<Int>(16).size)
    println(HashSet<Int>(16, 0.5f).size)
    println(HashSet(listOf("a", "b")).size)
    println(LinkedHashSet<Int>().size)
    println(LinkedHashSet<Int>(4).size)
    println(LinkedHashSet(listOf(7, 8)).size)
    println(HashMap<String, Int>().size)
    println(HashMap<String, Int>(8).size)
    println(HashMap<String, Int>(8, 0.5f).size)
    println(HashMap(mapOf("a" to 1, "b" to 2)).size)
    println(LinkedHashMap<String, Int>().size)
    println(LinkedHashMap<String, Int>(8).size)
    println(LinkedHashMap<String, Int>(8, 0.5f).size)
    println(LinkedHashMap(mapOf("b" to 2)).size)
    val a: ArrayList<String> = ArrayList()
    val h: HashMap<Int, String> = HashMap()
    println(a.size + h.size)
}

// KUU-4458: `x[if (c) a else b] = v` must parse as an indexed `set`, not
// degrade into a val reassignment of the if-branch variable.
private fun case_kuu4458_indexed_set_if_expr() {
    val a = IntArray(3)
    val i = 1
    a[if (i < 0) 0 else i] = 9
    println(a.toList())

    val l = mutableListOf(0, 0, 0)
    l[if (true) 0 else 1] = 7
    println(l)

    // A `<` comparison as the index exercises the same assign-operator scan.
    val m = mutableMapOf<Boolean, Int>()
    m[i < 0] = 3
    println(m)

    a[if (i > 5) 0 else i] += 2
    println(a.toList())
}

// KUU-4578: `by mapOf()` has no arguments to pin the factory type parameters;
// the delegate convention (Map.getValue's `V1 : V` bound) must still infer
// K = String and V = property type, matching kotlinc.
private fun case_kuu4578_map_factory_delegate_inference() {
    try {
        val w: Int by mapOf()
        println(w)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
    try {
        val s: String by mapOf()
        println(s)
    } catch (e: NoSuchElementException) {
        println(e.message)
    }
}

// KUU-4593: A definitely-null `!!` operand must throw NullPointerException,
// not KotlinNothingValueException.
private fun case_kuu4593_definitely_null_assertion_npe() {
    var nn: String? = "hello"
    nn = null
    try {
        println(nn!!.length)
    } catch (e: NullPointerException) {
        println("npe")
    }
}

private fun caseKuu3597InnerLocalCaptureWithOuterField(): String {
    var s: Any? = null
    var log = ""
    for (t in arrayOf("1", "2", "3")) {
        class C {
            val y = t
            inner class D {
                fun foo() = "($y;$t)"
            }
        }
        if (s == null) s = C()
        log += (s as C).D().foo()
    }
    return log
}

// KUU-4595: inside a local class (or object literal), an initializer that
// calls an expression-bodied member function used to see the header's `Any`
// return placeholder instead of the inferred return type.
private fun case_kuu4595_local_class_member_return_inference() {
    class Annotated {
        val x: String = computed()
        private fun computed() = "c-x"
    }

    class LazyBox {
        val x: String by lazy { computed() }
        fun computed() = "c-lazy"
    }

    class Inferred {
        val x = computed()
        fun computed() = "c-inf"
    }

    class Indirect {
        val y: String = via()
        fun via() = seed
        val seed = "c-seed"
    }

    val obj = object {
        val x: String = computed()
        fun computed() = "o-x"
    }

    println(Annotated().x)
    println(LazyBox().x)
    println(Inferred().x.length)
    println(Indirect().y)
    println(obj.x)
}

private fun case_kuu626_string_compareto_utf16_surrogate_order() {
    // Build U+10000 from its UTF-16 surrogate pair and compare it with U+E000.
    // The values match the raw characters in the issue while avoiding source
    // encoding differences in the compiler test harness.
    val supplementary = "\uD800\uDC00"
    val bmp = 0xE000.toChar().toString()

    println(supplementary.compareTo(bmp))
    println(supplementary < bmp)
    println(bmp.compareTo(supplementary))
    println(bmp > supplementary)
}

// KUU-627: List.get and ArrayList.get must throw for an out-of-range index.
private fun case_kuu627_list_get_out_of_bounds() {
    try {
        val list = listOf(1, 2, 3)
        println(list[5])
        println("missing-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-list")
    }

    try {
        val arrayList = arrayListOf("x")
        println(arrayList[9])
        println("missing-array-list")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-array-list")
    }
}

private fun caseBooleanExtensionTakesSelectedArgumentType() {
    fun Boolean.and(marker: String): String = marker + "and"
    fun Boolean.or(marker: String): String = marker + "or"
    fun Boolean.xor(marker: String): String = marker + "xor"
    fun direct(value: Boolean): String =
        value.and(marker = "user-") + value.or(marker = "user-") + value.xor(marker = "user-")
    fun safe(value: Boolean?): String? = value?.and(marker = "safe-")
    println(direct(true))
    println(safe(true))
    println(safe(null))
}

private fun caseMigratedNullableBooleanXorUnboxesReceiverBeforeIntrinsicCall() {
    val t: Boolean? = true
    val f: Boolean? = false
    val n: Boolean? = null
    println(t?.xor(true))
    println(t?.xor(false))
    println(f?.xor(true))
    println(f?.xor(false))
    println(n?.xor(true))
    println(true.xor(true))
}

private fun caseMigratedNullableCharArrayConcatToStringThroughSafeCall() {
    val chars: CharArray? = charArrayOf('h', 'i')
    val missing: CharArray? = null
    println(chars?.concatToString())
    println(missing?.concatToString())
}

fun code(value: Char?): Int? = value?.code
private fun caseMigratedNullableCharCodeUnboxesTheReceiverAndBoxesTheIntResult() {
    val value: Char? = 'a'
    val erased: Any? = value?.code
    println(erased is Int)
    println(erased)
    println(code('\u0000'))
    println(code('\uD83D'))
    println(code('\uDE00'))
    println(code('\uFFFF'))
    println(code(null))
    println(value?.code == 97)
}

// KUU-960: collection HOF lambdas must accept nullable results.
// Transform/selector contracts like (T) -> R have an unbounded R, so a
// nullable lambda body (e.g. Throwable.message: String?) is legal and the
// inferred element type keeps its nullability.

private fun case_kuu960_collection_hof_nullable_lambda_result() {
    val cause = IllegalStateException("cause")
    cause.addSuppressed(IllegalArgumentException("other"))
    val suppressed: List<Throwable> = cause.suppressedExceptions

    // Minimal repro: previously rejected with KSWIFTK-TYPE-0001.
    println(suppressed.map { it.message })
    println(suppressed.map { it.cause })

    // Same unbounded-result transform contract on sibling HOFs.
    println(suppressed.mapIndexed { index, e -> "$index:${e.message}" })
    println(suppressed.groupBy { it.message }.keys)
    println(suppressed.sortedBy { it.message }.map { it.message })
    println(suppressed.associateBy { it.message }.keys)
    println(suppressed.associateWith { it.message }.keys)
    println(suppressed.zip(listOf(1)) { e, i -> "${e.message}:$i" })
    println(suppressed.sortedWith(compareBy<Throwable> { it.message }).map { it.message })

    // Nullable element type is preserved by inference.
    val names: List<String?> = suppressed.map { it.message }
    println(names)
}

private fun case_kuu_1431_nested_implicit_it() {
    // KUU-1431: a nested implicit `it` must bind to the innermost lambda's
    // implicit parameter, not the enclosing lambda's same-named one. The
    // array-constructor init and `repeat` action lambdas are inlined into
    // the enclosing instruction stream, which is where the misbinding
    // showed up ([7, 7, 7, 7] for the first case before the fix).
    listOf(1).forEach {
        println(ByteArray(4) { (it * 7).toByte() }.toList())
    }
    listOf("x").forEach {
        repeat(3) { println(it) }
    }
    // Outer `it` is a String here; the inner `it` must still be the Int index.
    listOf("a").forEach {
        println(IntArray(2) { it }.toList())
    }
    // Inner explicit param: bare `it` still reaches the OUTER element.
    listOf(5).forEach {
        println(IntArray(3) { idx -> idx + it }.toList())
    }
    // Same-name explicit params at both levels: inner `x` shadows outer `x`.
    listOf(10).forEach { x ->
        println(IntArray(3) { x -> x + 1 }.toList())
        println(x)
    }
    // Top-level inlined init with no enclosing lambda.
    println(IntArray(3) { it * 2 }.toList())
    // Three levels: forEach -> repeat -> IntArray init.
    listOf(2).forEach {
        repeat(2) {
            println(IntArray(2) { it }.toList())
        }
    }
    listOf(9).forEach {
        println(IntArray(2) { it }.map { v -> v + 1 })
    }
}

private fun case_kuu_2072_result_equals_hashcode() {
    val success = Result.success(42)
    val equalSuccess = Result.success(42)
    val differentSuccess = Result.success(43)
    val successAsAny: Any = success
    val equalSuccessAsAny: Any = equalSuccess

    val exception = IllegalStateException("failure")
    val failure = Result.failure<Int>(exception)
    val equalFailure = Result.failure<Int>(exception)
    val differentFailure = Result.failure<Int>(IllegalStateException("failure"))

    println(success == equalSuccess)
    println(success.equals(equalSuccess))
    println(success.equals(Int.MAX_VALUE))
    println(success.equals(872415232))
    println(success.equals(Int.MIN_VALUE))
    println(success.equals(null))
    println(failure.equals(Int.MAX_VALUE))
    println(successAsAny == equalSuccessAsAny)
    println(success != differentSuccess)
    println(success != failure)
    println(failure == equalFailure)
    println(failure != differentFailure)
    println(success.hashCode())
    println(Result.success("abc").hashCode())
    println(Result.success<Int?>(null).hashCode())
    println(failure.hashCode() == exception.hashCode())
    val failedAsAny: Any = failure
    val equalFailedAsAny: Any = equalFailure
    val differentFailedAsAny: Any = differentFailure
    println(successAsAny != failedAsAny)
    println(failedAsAny == equalFailedAsAny)
    println(failedAsAny != differentFailedAsAny)
    val emptySuccess: Any = Result.success<Int?>(null)
    val equalEmptySuccess: Any = Result.success<Int?>(null)
    println(emptySuccess == equalEmptySuccess)
    println(emptySuccess != failedAsAny)
    println(listOf(successAsAny).contains(equalSuccessAsAny))
}

// KUU-2852: boxed floating-point equality treats NaN payload variants as equal.
// Regression based on Kotlin's nonTrivialMemberInSuperClass.kt.
abstract class Kuu2248EqualsBase {
    override fun toString() = "Fail"
    override fun hashCode() = -42
    override fun equals(other: Any?) = false
}
data class DataClass(val field: String) : Kuu2248EqualsBase()

fun originalRegression(): String {
    val value = DataClass("x")
    if (value.toString() != "DataClass(field=x)") return "Fail toString"
    if (value.hashCode() != "x".hashCode()) return "Fail hashCode"
    if (!value.equals(value)) return "Fail equals self"
    if (!value.equals(DataClass("x"))) return "Fail equals value"
    return "OK"
}

// Minimal reproducer: the base implementation must not veto property equality.
open class FalseEqualsBase {
    override fun equals(other: Any?) = false
}
data class DataEqualsChild(val value: Int) : FalseEqualsBase()

fun minimalRegression(): String =
    if (DataEqualsChild(1).equals(DataEqualsChild(1)) && DataEqualsChild(1) == DataEqualsChild(1)) "OK" else "FAIL"

// Control case: inheriting Any.equals keeps the same data-class result.
open class AnyEqualsBase
data class Control(val value: Int) : AnyEqualsBase()

fun inheritedAnyControl(): String =
    if (Control(1).equals(Control(1)) && Control(1) == Control(1)) "OK" else "FAIL"

// A source-defined equals remains authoritative for its data class.
data class ExplicitOverride(val value: Int) : FalseEqualsBase() {
    override fun equals(other: Any?): Boolean = other is ExplicitOverride && value == other.value
}

fun explicitOverrideControl(): String =
    if (ExplicitOverride(1) == ExplicitOverride(1)) "OK" else "FAIL"

private fun caseDataClassEqualsOverSuperclass() {
    println("[data_class_equals_over_superclass]")
    println(originalRegression())
    println(minimalRegression())
    println(inheritedAnyControl())
    println(explicitOverrideControl())
}

private fun case_kuu_2852_boxed_nan_equals() {
    val a = Double.NaN
    val b = Double.fromBits(0xFFF80000L shl 32)
    println(a.compareTo(b))
    println(a.equals(b))
    val ba: Any = a
    val bb: Any = b
    println(ba == bb)
    println(bb.equals(ba))

    val payload = Double.fromBits(0x7FF8000000000001L)
    val payloadBox: Any = payload
    println(ba == payloadBox)

    val floatA = Float.fromBits(0x7FC00001)
    val floatB = Float.fromBits(Int.MIN_VALUE + 0x7FC00042)
    val floatBoxA: Any = floatA
    val floatBoxB: Any = floatB
    println(floatA.equals(floatB))
    println(floatBoxA == floatBoxB)

    println(a == b)
    println((-0.0).equals(0.0))
    val negativeZero: Any = -0.0
    val positiveZero: Any = 0.0
    println(negativeZero == positiveZero)
}

private fun ULong.narrowUnsignedImplicitly(): UInt = toUInt()

private fun Long.narrowSignedImplicitly(): UInt = toUInt()

private fun narrowNullableUnsigned(value: ULong?): UInt? = value?.toUInt()

private fun caseImplicitAndNullableUnsignedNarrowing() {
    val highBits = 4_294_967_301uL
    println("[implicit_and_nullable_unsigned_narrowing] " +
        "${highBits.narrowUnsignedImplicitly()}|${ULong.MAX_VALUE.narrowUnsignedImplicitly()}|" +
        "${(-1L).narrowSignedImplicitly()}|${narrowNullableUnsigned(highBits)}|" +
        "${narrowNullableUnsigned(null)}")
}

private class ThrowingJoinerText(val failure: IllegalStateException) : CharSequence {
    var renders = 0
    var accesses = 0
    override val length: Int get() { accesses++; return 1 }
    override fun get(index: Int): Char { accesses++; return 'x' }
    override fun subSequence(startIndex: Int, endIndex: Int): CharSequence { accesses++; return this }
    override fun toString(): String {
        renders++
        throw failure
    }
}

private fun renderJoinerText(value: CharSequence): String = value.toString()
private fun renderNullableJoinerText(value: CharSequence?): String? = value?.toString()

private fun caseKuu4450StringJoinerMerge() {
    // ticket repro: different delimiters -> other's content joins with ITS delimiter
    val sj = StringJoiner(", ")
    sj.add("a"); sj.add("b")
    val sj2 = StringJoiner(",", "[", "]")
    sj2.add("x"); sj2.add("y")
    println(sj.merge(sj2).toString())

    // same delimiter still collapses to one element
    val s1 = StringJoiner("|").add("p").add("q")
    val s2 = StringJoiner("|").add("r").add("s")
    println(s1.merge(s2).toString())

    // single-element other merges as that element
    val t1 = StringJoiner("-").add("m")
    val t2 = StringJoiner("-").add("n")
    println(t1.merge(t2).toString())

    // empty other is a no-op, even with emptyValue set
    val e1 = StringJoiner(",").add("keep")
    val e2 = StringJoiner(",").setEmptyValue("EMPTY")
    println(e1.merge(e2).toString())

    // merging into an empty jointer with emptyValue: content wins over emptyValue
    val v1 = StringJoiner(",").setEmptyValue("EMPTY")
    val v2 = StringJoiner("+", "<", ">").add("i").add("j")
    println(v1.merge(v2).toString())

    // other remains usable and its toString is unchanged after merge
    println(sj2.toString())
    sj2.add("z")
    println(sj2.toString())

    // length() reflects merged content
    val l1 = StringJoiner(", ")
    l1.merge(StringJoiner(",", "[", "]").add("x").add("y"))
    println(l1.length())

    // three-way merge chains
    val c1 = StringJoiner(";").add("1")
    c1.merge(StringJoiner(".").add("2").add("3"))
    c1.merge(StringJoiner("/").add("4"))
    println(c1.toString())

    val failure = IllegalStateException("original CharSequence render")
    val bad = ThrowingJoinerText(failure)
    try { println(renderJoinerText(bad)) }
    catch (caught: IllegalStateException) { println("char-sequence:${caught === failure}:${bad.renders}") }
    try { println(renderNullableJoinerText(bad)) }
    catch (caught: IllegalStateException) { println("safe-char-sequence:${caught === failure}:${bad.renders}") }
    val unchanged = StringJoiner(",", "[", "]").add("keep")
    try { unchanged.add(bad) }
    catch (caught: IllegalStateException) { println("joiner:${caught === failure}:${bad.renders}") }
    println("${unchanged.toString()}:${unchanged.length()}:${bad.accesses}")
    println(renderNullableJoinerText(null))
    println(renderJoinerText("ok"))
    println(renderNullableJoinerText("safe"))
}

fun pick(p: Properties, key: String, fallback: String): String = p.getProperty(key) ?: fallback

private fun caseKuu4451PropertiesGetProperty() {
    val p = Properties()
    p.setProperty("k", "v")
    // Missing key with default: JVM returns the default, not NPE (KUU-4451).
    println(p.getProperty("x", "d"))
    println(p.getProperty("x"))
    println(p.getProperty("k", "d"))
    // Defaults chain: key absent from both maps still yields the default.
    val p3 = Properties()
    val p2 = Properties(p3)
    println(p2.getProperty("x", "d"))
    p3.setProperty("x", "inherited")
    println(p2.getProperty("x", "d"))
    println(p.getOrDefault("x", "d"))
    // Same platform-typed elvis LHS shape on another java.util surface.
    val q = java.util.ArrayDeque<String>()
    val s: String = q.poll() ?: "empty"
    println(s)
    println(pick(p, "x", "fb"))
}

private fun case_kuu_2869_unsigned_small_ranges() {
    for (i in 1u.toUByte() until 5u.toUByte()) print(i)
    println()
    for (i in 1u.toUShort() until 5u.toUShort()) print(i)
    println()

    for (i in 1u.toUByte()..5u.toUByte()) print(i)
    println()
    for (i in 1u.toUShort()..5u.toUShort()) print(i)
    println()

    for (i in 5u.toUByte() downTo 1u.toUByte()) print(i)
    println()
    for (i in 5u.toUShort() downTo 1u.toUShort()) print(i)
    println()

    for (i in 1u.toUByte()..<6u.toUByte() step 2) print(i)
    println()
    for (i in 1u.toUShort()..<6u.toUShort() step 2) print(i)
    println()
    for (i in 5u.toUByte() downTo 1u.toUByte() step 2) print(i)
    println()
    for (i in 5u.toUShort() downTo 1u.toUShort() step 2) print(i)
    println()
}

private fun case_kuu_3123_mutable_map_java8_defaults() {
    val map = mutableMapOf("a" to 1)
    println(map.merge("a", 10) { old, new -> old + new })
    println(map.merge("b", 10) { old, new -> old + new })
    println(map.computeIfAbsent("c") { 3 })
    println(map.computeIfAbsent("a") { 99 })
    println(map.computeIfPresent("a") { _, value -> value + 1 })
    println(map.computeIfPresent("missing") { _, value -> value + 1 })
    println(map.putIfAbsent("a", 9))
    println(map.putIfAbsent("d", 4))
    println(map.getOrDefault("missing", 5))
    println(map.getOrDefault("a", 5))

    val nullable = mutableMapOf("null" to null, "old" to "value")
    println(nullable.getOrDefault("null", "fallback"))
    println(nullable.computeIfPresent("null") { _, _ -> "unexpected" })
    println(nullable.containsKey("null"))
    println(nullable.computeIfAbsent("null") { "created" })
    println(nullable.putIfAbsent("null", "ignored"))
    println(nullable.merge("null", "next") { _, _ -> null })
    println(nullable.containsKey("null"))
    println(nullable.computeIfPresent("old") { _, _ -> null })
    println(nullable.getOrDefault("old", "fallback"))
}

private fun case_kuu_3126_list_get_safe_call_chain() {
    val l: List<Int>? = listOf(1)
    println(l?.get(0))
    println(l?.get(0)?.plus(1))
    val deep: Map<String, List<Map<Int, String>>> =
        mapOf("k" to listOf(mapOf(1 to "v")))
    println(deep["k"]?.get(0)?.get(1))
    // Same receiver shape through the sibling members gated by the fix.
    println(l?.indexOf(1)?.inc())
    println(l?.subList(0, 1)?.get(0)?.plus(5))
    val ml: MutableList<Int>? = mutableListOf(4)
    println(ml?.get(0)?.plus(1))
    val li: List<Int> = listOf(2)
    val x: Int = li.get(0)
    println(x + li.get(0).plus(3))
}

// KUU-3131: `map[key] += value` on MutableMap receivers must resolve the
// `MutableMap<K, V>.set` extension for the write-back half of the compound
// assignment; the `get` element type (V?) is nullable, so the result type fed
// into `set` has to keep K/V substituted from the concrete receiver.
// Pinned upstream program:
// https://github.com/JetBrains/kotlin/blob/679366a83f/compiler/testData/codegen/box/operatorConventions/kt14227.kt
private fun case_kuu_3131_map_compound_assign() {
    val m = HashMap<String, String>()
    m["a"] = "A"
    m["a"] += "B"
    println(m["a"])

    val viaInterface: MutableMap<String, String> = HashMap()
    viaInterface["x"] = "1"
    viaInterface["x"] += "2"
    println(viaInterface["x"])

    val factory: MutableMap<String, String> = mutableMapOf()
    factory["k"] = "p"
    factory["k"] += "q"
    println(factory["k"])

    val linked = LinkedHashMap<String, String>()
    linked["z"] = "L"
    linked["z"] += "M"
    println(linked["z"])
}

// KUU-3232: a branch whose value is a bare class name denotes the companion
// object, so member lookup on the joined type must resolve companion members.
private fun case_kuu_3232_control_flow_class_name_companion() {
    val t = try { ULong } finally { }
    println(t.MAX_VALUE)
    println((try { ULong } finally { }).MIN_VALUE)

    val c = try { ULong } catch (e: Exception) { ULong }
    println(c.MAX_VALUE)

    val i = if (true) ULong else ULong
    println(i.MAX_VALUE)

    val w = when (1) { 1 -> ULong; else -> ULong }
    println(w.MIN_VALUE)

    println((null ?: ULong).MAX_VALUE)

    val d = UInt
    println(d.MAX_VALUE)
    val di = if (false) UInt else UInt
    println(di.MAX_VALUE)
}

// KUU-2002: CharArray Int selectors and the original Day14 score shape.

class CharArraySumOfGrid {
    private fun Array<CharArray>.score(): Int =
        mapIndexed { y, row ->
            row.sumOf { c -> if (c == 'O') size - y else 0 }
        }.sum()

    private fun Array<CharArray>.explicitScore(): Int =
        this.mapIndexed { y, row ->
            row.sumOf { c -> if (c == 'O') size - y else 0 }
        }.sum()

    fun score(): Int = arrayOf(charArrayOf('O', '.'), charArrayOf('O', 'O')).score()
    fun explicitScore(): Int = arrayOf(charArrayOf('O', '.'), charArrayOf('O', 'O')).explicitScore()
}

private fun caseCharArraySumOfIntDay14() {
    println(charArrayOf('O', '.', 'O').sumOf { c -> if (c == 'O') 2 else 0 })
    var calls = 0
    println(charArrayOf().sumOf { c -> calls++; c.code })
    println(calls)
    println(charArrayOf('a', 'b', 'c').sumOf { c -> -(c.code - 96) })

    val selector: (Char) -> Int = { c -> c.code }
    println(charArrayOf('A', 'Z').sumOf(selector))
    val visited = mutableListOf<Int>()
    println(charArrayOf('C', 'A', 'B').sumOf { c -> visited.add(c.code); 1 })
    println(visited.joinToString(","))
    println(charArrayOf('a', 'b').sumOf { c -> if (c == 'a') Int.MAX_VALUE else 1 })

    println(charArrayOf('\u0000', '\uD83D', '\uDE00', '\uFFFF').sumOf { it.code })

    // Existing overloads and the isolated outer mapIndexed control.
    println(charArrayOf('O', '.', 'O').toList().sumOf { c -> if (c == 'O') 2 else 0 })
    println(arrayOf('O', '.', 'O').sumOf { c -> if (c == 'O') 2 else 0 })
    val grid = arrayOf(charArrayOf('O', '.'), charArrayOf('O', 'O'))
    println(grid.mapIndexed { y, row -> row.size - y }.sum())
    println(grid.mapIndexed { y, row -> row.sumOf { c -> if (c == 'O') grid.size - y else 0 } }.sum())
    println(grid.mapIndexed { y: Int, row: CharArray -> row.sumOf { c: Char -> if (c == 'O') grid.size - y else 0 } }.sum())
    println(CharArraySumOfGrid().score())
    println(CharArraySumOfGrid().explicitScore())
}

// KUU-3395: resolve a scope-function call inside an explicit sumOf selector lambda.
private fun case_kuu_3395_sumof_run_inside_selector() {
    val values = listOf(1, 2)
    println(values.sumOf { x -> run { x } })
}

// KUU-3490: kotlin.Boolean implements Comparable<Boolean> on the JVM, so the
// member call and the relational operators must both resolve. Ordering is
// false < true.
private fun case_kuu_3490_boolean_compareto() {
    println(true.compareTo(false))
    println(false.compareTo(true))
    println(true.compareTo(true))
    println(false.compareTo(false))

    val t = true
    val f = false
    println(t.compareTo(f))
    println(f.compareTo(t))
    println(t > f)
    println(f < t)
    println(t >= t)
    println(f <= f)
    println(t < f)
    println(f > t)

    val c: Comparable<Boolean> = true
    println(c.compareTo(false))

    println(listOf(true, false, true, false).sorted())
    println(listOf(true, false).max())
    println(listOf(true, false).min())
    println(maxOf(true, false))
    println(minOf(true, false))
    println(listOf(true, false, true).sorted().joinToString(","))
}

private fun case_kuu_3491_array_join_to_string() {
    println(arrayOf(1, 2).joinToString())
    println(arrayOf("a", "b").joinToString("-"))

    val buffer = StringBuilder()
    arrayOf(1, 2).joinTo(buffer, ", ")
    println(buffer.toString())
}

// KUU-3537: kotlin.Cloneable and Array.clone() parity — on the JVM every
// array type implements java.lang.Cloneable, so `is`/`as` checks and the
// clone() extensions must agree on both compilers. Unsigned arrays are
// value classes on the JVM and are deliberately excluded.

private fun case_kuu_3537_cloneable() {
    val a = intArrayOf(1, 2, 3)
    val b: Cloneable = a as Cloneable
    println(a is Cloneable)
    println(b is Cloneable)

    // Runtime check through Any erasure.
    val anyA: Any = a
    println(anyA is Cloneable)

    val g = arrayOf("x", "y")
    println(g is Cloneable)
    val anyG: Any = g
    println(anyG is Cloneable)

    // A non-array value must not match.
    val notArray: Any = 7
    println(notArray is Cloneable)

    // clone() produces an independent copy with equal contents.
    val copy = a.clone()
    println(copy.contentToString())
    println(copy.contentEquals(a))
    copy[0] = 9
    println(a.contentToString())

    val gCopy = g.clone()
    println(gCopy.contentToString())
    println(gCopy.contentEquals(g))
}

// KUU-3566: `KotlinReflectionNotSupportedError` must resolve in a catch clause
// (previously KSWIFTK-SEMA-0085, "Unresolved exception type"). The former
// `::foo.getDelegate()` probe was dropped: KUU-3694 (#12067) deliberately
// answers the delegate on native while the JVM throws a reflective-access
// failure, and that divergence is pinned by kuu_3694_kproperty_getdelegate.kt.
private fun case_kuu_3566_reflection_not_supported() {
    try {
        throw KotlinReflectionNotSupportedError("boom")
    } catch (e: KotlinReflectionNotSupportedError) {
        println("OK")
    }
    try {
        throw KotlinReflectionNotSupportedError()
    } catch (e: OutOfMemoryError) {
        println("sibling-caught")
    } catch (e: Error) {
        println("parent-caught")
    }
}

// KUU-3604: sumOf on a direct listOf(...) receiver must infer the selector
// lambda's return type through a nested run { } block (regression coverage;
// the inference fix landed with KUU-3395, which used a val receiver).
private fun case_kuu_3604_sumof_run_selector() {
    println(listOf(1, 2).sumOf { x -> run { x } })
}

// KUU-1982: parsed ULong values retain their unsigned identity at Any return boundaries.
fun parsedULongCallbackShow(value: Any?) {
    println("$value:${value is ULong}")
}

fun parsedULongCallback(block: () -> Any) { parsedULongCallbackShow(block()) }
fun parsedULongNullableCallback(block: () -> Any?) { parsedULongCallbackShow(block()) }

fun parsedULongInspect(text: String, radix: Int, expected: ULong) {
    val parsed = text.toULong(radix)
    println(parsed == expected)
    val any: Any = parsed
    val nullableAny: Any? = parsed
    parsedULongCallbackShow(any)
    parsedULongCallbackShow(nullableAny)
    parsedULongCallback { text.toULong(radix) }
    parsedULongNullableCallback { text.toULong(radix) }
    parsedULongCallback { return@parsedULongCallback text.toULong(radix) }
    val stored: () -> Any = { text.toULong(radix) }
    val storedNullable: () -> Any? = { text.toULongOrNull(radix) }
    parsedULongCallbackShow(stored())
    parsedULongCallbackShow(storedNullable())
}

private fun caseKuu1982ParsedULongAnyCallbackReturns() {
    parsedULongInspect("9223372036854775808", 10, 9223372036854775808uL)
    parsedULongInspect("18446744073709551615", 10, 18446744073709551615uL)
    parsedULongInspect("8000000000000000", 16, 9223372036854775808uL)
    parsedULongInspect("ffffffffffffffff", 16, 18446744073709551615uL)
    parsedULongCallback { "9223372036854775808".toULong() }
    parsedULongCallback { "18446744073709551615".toULong() }
    parsedULongNullableCallback { "9223372036854775808".toULongOrNull() }
    parsedULongNullableCallback { "18446744073709551615".toULongOrNull() }
    parsedULongNullableCallback { "invalid".toULongOrNull() }
    parsedULongNullableCallback { null }
    try {
        parsedULongCallback { "18446744073709551616".toULong() }
    } catch (e: NumberFormatException) {
        println("NFE:${e.message}")
    }
    try {
        parsedULongCallback { "1".toULong(1) }
    } catch (e: IllegalArgumentException) {
        println("IAE:${e.message}")
    }
}

fun ulongLongBoundaryShow(x: Any?) {
    println(x)
}

private fun caseULongLongAnyBoxingBoundary() {
    val big: ULong = 9223372036854775808uL
    val any: Any = big
    println(any)

    val nullU: ULong? = null
    val anyNull: Any? = nullU
    println(anyNull)
    ulongLongBoundaryShow(nullU)

    val presentU: ULong? = 9223372036854775808uL
    val anyPresent: Any? = presentU
    println(anyPresent)
    ulongLongBoundaryShow(presentU)

    val bigL: Long = Long.MIN_VALUE
    val anyL: Any = bigL
    println(anyL)

    val nullL: Long? = null
    ulongLongBoundaryShow(nullL)

    val presentL: Long? = Long.MIN_VALUE
    ulongLongBoundaryShow(presentL)
}

private fun case_kuu_3649_callref_primitive_arg() {
    // Callable-reference arguments crossing into the erased
    // `Any` member-bridge slot must be boxed: `Double` non-null bits
    // (incl. -0.0, whose bit pattern equals the null sentinel) and
    // `Long.MIN_VALUE` collide with the sentinel when passed raw
    // (KUU-3649).
    val reference: (Double?) -> String = Double?::toString
    val value: Double? = -0.0
    println(reference(null))
    println(reference(-0.0))
    println(reference(value))
    println(reference(1.5))
    val ref2: (Any) -> String = Any::toString
    println(ref2(true))
    println(ref2(3.14))
    val intRef: (Int?) -> String = Int?::toString
    println(intRef(null))
    println(intRef(42))
    val boolRef: (Boolean?) -> String = Boolean?::toString
    println(boolRef(null))
    println(boolRef(true))
    val longRef: (Long?) -> String = Long?::toString
    println(longRef(Long.MIN_VALUE))
}

// Positive control for KUU-3667: indexed writes that satisfy the key type keep
// working — MutableMap.set resolves the map writes, while array and mutable
// list receivers keep the member/intrinsic set path.
private fun case_kuu_3667_map_indexed_write_valid() {
    val m = HashMap<String, String>()
    m["a"] = "B"
    m["a"] += "C"
    val arr = intArrayOf(1, 2)
    arr[0] = 5
    var i = 1
    arr[i] = 6
    arr[0] += 2
    val previous = arr[1]++
    val l = mutableListOf(1)
    l[0] = 9
    println(m["a"])
    println(arr[0].toString() + arr[1].toString() + l[0].toString())
    println(previous)
}

@OptIn(kotlin.ExperimentalContextParameters::class)
context(s: String)
fun edgeCrossinlineFoo() = s

fun edgeCrossinlineBar(f: () -> String) = f()

inline fun edgeCrossinlineBaz(crossinline f: () -> String) = edgeCrossinlineBar { f() }

@OptIn(kotlin.ExperimentalContextParameters::class)
context(_: String)
fun edgeCrossinlineQux() = edgeCrossinlineBaz { edgeCrossinlineFoo() }

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseCrossinlineContextParameterCapture() {
    println(context("OK") { edgeCrossinlineQux() })
}

class EdgeGenericContextBox<E>(val x: E)

@OptIn(kotlin.ExperimentalContextParameters::class)
class EdgeGenericContextA<X, Y : Number> {
    context(box: EdgeGenericContextBox<X>, y: Y)
    fun foo(): String = box.x.toString() + y.toString()
}

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseGenericMemberContextParameters() {
    with(EdgeGenericContextBox("OK")) {
        with(56) {
            println(EdgeGenericContextA<String, Int>().foo())
        }
    }
}

@OptIn(kotlin.ExperimentalContextParameters::class)
context(a: String, b: Int)
fun edgeNamedArgsFunction(x: Int = 0) = "$a$b$x"

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseNamedArgumentMultipleContextParameters() {
    with("S") { with(4) { println(edgeNamedArgsFunction(x = 2)) } }
}

@OptIn(kotlin.ExperimentalContextParameters::class)
context(string: String, strings: List<String>)
fun edgeReorderedNamedArgsFunction(x: Any, y: Int = 0): List<Any> = listOf(string, strings, x, y)

@OptIn(kotlin.ExperimentalContextParameters::class)
private fun caseReorderedNamedArgumentsMultipleContextParameters() {
    with("c1") { with(listOf("c2")) { println(edgeReorderedNamedArgsFunction(y = 1, x = listOf(1))) } }
}

class Kuu3276ContextPlusAssignR(var i: Int)
context(c: Int)
operator fun Kuu3276ContextPlusAssignR.plusAssign(o: Kuu3276ContextPlusAssignR) { i += o.i + c }
private fun caseKuu3276ContextPlusAssignLocal() {
    val r = Kuu3276ContextPlusAssignR(0)
    with(5) { r += Kuu3276ContextPlusAssignR(1) }
    println(r.i)
}

class Kuu3276ContextPlusAssignCellArray(val item: Kuu3276ContextPlusAssignR) {
    operator fun get(index: Int): Kuu3276ContextPlusAssignR = item
}
private fun caseKuu3276ContextPlusAssignIndexed() {
    val values = Kuu3276ContextPlusAssignCellArray(Kuu3276ContextPlusAssignR(0))
    with(5) { values[0] += Kuu3276ContextPlusAssignR(1) }
    println(values[0].i)
}

// Regression (KUU-3781): an expression-bodied anonymous function carrying a
// `context(...)` prefix and/or an extension receiver parses and evaluates
// like its block-bodied form. kswiftc previously rejected it with
// KSWIFTK-PARSE-0001 "Expected '{' for anonymous function body." while
// kotlinc accepts the same syntax.

private fun case_kuu_3781_context_anonymous_fun_expr_body() {
    val f = context(a: String) fun () = a
    val g = context(a: String) fun String.() = this + a
    val h = fun String.() = this + "!"

    val direct = f("O")
    val viaWith = with("") { "K".g() }
    val plain = "K".h()
    println(direct + viaWith + plain)
}

// Regression (KUU-3781): calling the stdlib `context(...) { }` scope
// function and `contextOf()` must not require
// @OptIn(ExperimentalContextParameters). kotlin-stdlib 2.4.20 carries no
// marker on these overloads; kswiftc's bundled copy still did and reported
// KSWIFTK-SEMA-OPT-IN on every `context(...) { }` call.

private fun case_kuu_3781_context_block_no_optin() {
    val out = context("O") {
        contextOf<String>() + "K"
    }
    println(out)
}

// KUU-3838: a function type may be an object literal's delegation specifier;
// it maps to the FunctionN interface like a named-class supertype.
private fun case_kuu_3838_object_literal_function_type_supertype() {
    val o: () -> Int = object : () -> Int {
        override fun invoke(): Int = 42
    }
    println(o())
    val p: (Int) -> String = object : (Int) -> String {
        override fun invoke(value: Int): String = "v$value"
    }
    println(p(7))
}

private fun caseMinOfFloatNaNMultiArg() {
    println(minOf(1.0f, Float.NaN, 2.0f))
    println(minOf(2.0f, Float.NaN, 1.0f))
    println(minOf(1.0f, Float.NaN, 2.0f, 3.0f))
    println(minOf(0.0f, -0.0f, 0.0f, 0.0f))

    var operand = 10
    val min = minOf(operand, if (operand == 10) { operand = 20; 15 } else 0)
    println("fixed_min_snapshot=$min:$operand")

    operand = 10
    val max = maxOf(5, operand, if (operand == 10) { operand = 0; 7 } else 0)
    println("fixed_max_snapshot=$max:$operand")
    println("fixed_control=${minOf(operand, 5)}")

    var first = 1.0f
    var second = 2.0f
    val floating = minOf(first, second, if (first == 1.0f) { first = 4.0f; second = 5.0f; 3.0f } else 0.0f)
    println("fixed_float_snapshot=$floating:$first:$second")
}

private fun caseMinOfFloatVararg() {
    println(minOf(3.5f, 1.2f, 2.8f, 0.1f))
    println(minOf(-1.0f, -3.5f, -0.5f, -2.0f))
}

// KUU-3862: a statically `Iterable<T>`-typed receiver resolves the
// maxOf/minOf/maxOfOrNull/minOfOrNull selector overloads through the
// collection member fallback, which picked the first registered
// candidate. `Iterable.maxOfOrNull` registers the `(T) -> Double`
// overload before the generic `(T) -> R` one, so `xs.maxOfOrNull { it }`
// bound it and Int selector results were unboxed as Double bits
// (`3.0E-323` / `1.5E-323`). The selector's inferred return type must
// choose the matching overload.
private fun case_kuu_3862_iterable_maxofornull_selector() {
    val xs: Iterable<Int> = listOf(4, 5, 6)
    println(xs.maxOfOrNull { it })
    println(xs.minOfOrNull { it })
    println(xs.maxOf { it })
    println(xs.minOf { it })
    println(xs.maxOfOrNull { it.toDouble() })
    println(xs.minOfOrNull { it.toDouble() })
    println(xs.maxOfOrNull { it.toFloat() })
    println(xs.minOf { it.toFloat() })
    println(xs.maxOfOrNull { "x" })
    println(xs.minOfOrNull { "y" })
    println(xs.maxOf { it * 2 })
    println(listOf(1, 2, 3).asIterable().maxOfOrNull { it })
    println(listOf(1, 2, 3).asIterable().minOfOrNull { it })

    val mutable: MutableIterable<Int> = mutableListOf(3, 1, 2)
    println(mutable.maxOfOrNull { it })
    println(mutable.minOfOrNull { it })

    val strings: Iterable<String> = listOf("b", "a", "c")
    println(strings.maxOfOrNull { it })
    println(strings.minOfOrNull { it })

    val doubles: Iterable<Double> = listOf(4.0, 5.0, 6.0)
    println(doubles.maxOfOrNull { it })

    val intSelector = { x: Int -> x }
    val doubleSelector: (Int) -> Double = { x -> x.toDouble() }
    println(xs.maxOfOrNull(intSelector))
    println(xs.maxOfOrNull(doubleSelector))
}

// KUU-3875: a local class implementing a FunctionN interface — or declaring
// an `operator invoke` member at all — must still construct via `C()`. The
// invoke convention applies to instances, not to the class name.
private fun case_kuu_3875_local_class_function_supertype() {
    class Nominal : Function0<Int> {
        override fun invoke(): Int = 42
    }
    println(Nominal().invoke())
    println(Nominal()())

    class FnType : () -> Int {
        override fun invoke(): Int = 7
    }
    println(FnType().invoke())

    class Unary : (Int) -> String {
        override fun invoke(value: Int): String = "v$value"
    }
    println(Unary().invoke(5))

    class OperatorOnly {
        operator fun invoke(): Int = 9
    }
    println(OperatorOnly()())
}

// KUU-3997: java.lang.Math.toRadians must match the JDK bit-for-bit.
// The JDK evaluates degrees * (PI / 180); (degrees / 180) * PI differs in
// the last ulp for inputs like 1e10.
private fun case_kuu_3997_java_math_toradians() {
    val degrees = doubleArrayOf(
        0.0, 1.0, 45.0, 90.0, 123.456, 180.0, 360.0, -45.0,
        1e10, Double.MIN_VALUE, 1e-300, 359.999, 1e15
    )
    for (d in degrees) {
        println("$d -> " + Math.toRadians(d))
    }
    println(Math.toDegrees(Math.toRadians(123.456)))
}

// Regression for KUU-4006: an expression-bodied anonymous function inside a
// lambda body was rejected with KSWIFTK-SEMA-0426 "function 'anonymous' must
// have a body." The lambda statement probe tried the assignment parse first,
// which split `fun(): Int = it * it` at `=` and parsed the LHS as a bodiless
// anonymous function — leaking the diagnostic because lambda-body probes did
// not roll back failed speculations the way block/statement probes do.
private fun case_kuu_4006_lambda_expr_body_anonymous_function() {
    val funcs = Array(3) { fun(): Int = it * it }
    println(funcs[0]())
    println(funcs[2]())

    // Multi-statement lambda bodies keep the anonymous function as the
    // trailing expression value.
    val offset = 10
    val shifted = Array(2) {
        val base = it + offset
        fun(): Int = base * 2
    }
    println(shifted[1]())

    // Assignments in lambda bodies still parse as assignment statements.
    var acc = 0
    listOf(1, 2, 3).forEach { acc = acc + it }
    println(acc)

    val runResult = run { fun(): Int = 7 }
    println(runResult())

    val labeled = label@ fun(x: Int): Int = x + 1
    println(labeled(4))

    // Anonymous extension functions in statement position are not named
    // local functions either: `this` binds to the declared receiver.
    val ext = fun Int.(): Int = this + 1
    println(5.ext())
    val scaled = Array(3) { fun Int.(): Int = this * it }
    println(scaled[2].let { f -> 10.f() })

    listOf(1).forEach {
        fun Int.named(): Int = this + it
        println(1.named())
    }
}

// KUU-4019: java.util.Map replace-family members on bundled MutableMap.
private fun case_kuu_4019_mutable_map_replace() {
    val map = mutableMapOf("a" to 1)
    println(map.replace("a", 10))
    println(map.replace("missing", 99))
    println(map.replace("a", 10, 42))
    println(map.replace("a", 999, 77))
    println(map)

    val hash: HashMap<String, Int> = hashMapOf("x" to 1)
    println(hash.replace("x", 2))
    val linked: LinkedHashMap<String, Int> = linkedMapOf("y" to 3)
    println(linked.replace("y", 4))

    val all = mutableMapOf("a" to 1, "b" to 2)
    all.replaceAll { _, value -> value * 10 }
    println(all)

    val nullable = mutableMapOf<String, Int?>("null" to null, "old" to 1)
    println(nullable.replace("null", 5))
    println(nullable.replace("absent", 7))
    println(nullable.containsKey("absent"))
    println(nullable.replace("null", 5, 8))
    println(nullable.replace("absent", null, 9))
    println(nullable)
}

// KUU-4025: bundled hex API parity — Short/Byte and unsigned toHexString
// variants plus String.hexToByte.
// KUU-4040: java.util.Map.compute on bundled MutableMap types — the
// remapping function always runs with the current value or null, a null
// result removes the mapping, and a non-null result is stored and returned.
private fun case_kuu_4040_mutable_map_compute() {
    val map = java.util.HashMap<String, Int>()
    map["a"] = 1
    println(map.compute("a") { _, v -> (v ?: 0) + 10 })
    println(map.compute("missing") { _, v -> if (v == null) 7 else -1 })
    println(map.compute("a") { _, _ -> null })
    println(map.containsKey("a"))
    println(map.compute("missing") { _, _ -> null })
    println(map.size)
    println(map)

    val values = mutableMapOf<String, Int?>("nullVal" to null, "present" to 2)
    println(values.compute("nullVal") { _, v -> if (v == null) 99 else -1 })
    println(values.compute("present") { _, v -> v?.times(3) })
    println(values.compute("absent") { _, v -> if (v == null) 42 else -1 })
    println(values.compute("absent") { _, _ -> null })
    println(values.containsKey("absent"))
    println(values)

    // replaceAll parity (KUU-4019): java.util.HashMap keeps null-valued
    // entries rather than removing them. Iteration order differs between
    // implementations, so only order-insensitive observations are printed.
    val all = java.util.HashMap<String, Int?>()
    all["x"] = 1
    all["y"] = 2
    all.replaceAll { _, _ -> null }
    println(all.size)
    println(all.containsKey("x"))
    println(all.containsKey("y"))
    println(all["x"])
    println(all["y"])
}

private fun case_kuu_4025_hexformat_scalar_variants() {
    // Signed small receivers: fixed-width two's-complement digits.
    println(255.toShort().toHexString()) // 00ff
    println(255.toByte().toHexString()) // ff
    println((-1).toShort().toHexString()) // ffff
    println((-1).toByte().toHexString()) // ff
    println(0.toByte().toHexString()) // 00

    // Unsigned receivers.
    println(255u.toHexString()) // 000000ff
    println(255uL.toHexString()) // 00000000000000ff
    println(255.toUByte().toHexString()) // ff
    println(65535.toUShort().toHexString()) // ffff
    println(UInt.MAX_VALUE.toHexString()) // ffffffff
    println(ULong.MAX_VALUE.toHexString()) // ffffffffffffffff
    println(0u.toHexString()) // 00000000

    // NumberHexFormat options apply to the new receivers too.
    println(255.toByte().toHexString(HexFormat.UpperCase)) // FF
    val fmt = HexFormat { number { prefix = "0x"; removeLeadingZeros = true } }
    println(255.toShort().toHexString(fmt)) // 0xff
    println(255.toByte().toHexString(fmt)) // 0xff
    println(255u.toHexString(fmt)) // 0xff
    println(0.toUByte().toHexString(fmt)) // 0x0
    val padded = HexFormat { number { removeLeadingZeros = true; minLength = 4 } }
    println(255.toByte().toHexString(padded)) // 00ff
    println(255.toUShort().toHexString(padded)) // ffff

    // String.hexToByte rounds out the parser family.
    println("ff".hexToByte()) // -1
    println("80".hexToByte()) // -128
    println("ff".hexToByte().toHexString()) // ff
    println("ffffffff".hexToUInt().toHexString()) // ffffffff
}

private fun case_kuu_4409_local_fun_where() {
    fun <T> f(t: T): T where T : Comparable<T> = t
    fun <T> g(t: T): T
        where T : Comparable<T> {
        return t
    }
    fun <T> h(t: T) where T : Comparable<T> = t
    println(f(1))
    println(g("x"))
    println(h(2))
}

private fun case_kuu_565_implicit_mutable_list() {
    println(mutableListOf(1, 2, 3).apply { remove(1) })
    println(mutableListOf(10, 20, 30).apply { removeAll { it > 15 } })
    println(mutableListOf(10, 20, 30).apply { retainAll { it > 15 } })
    println(mutableListOf(1, 2, 3, 4).apply {
        val iter = iterator()
        while (iter.hasNext()) {
            if (iter.next() % 2 == 0) iter.remove()
        }
    })

    val list = mutableListOf(1, 2, 3)
    with(list) { remove(3) }
    println(list)
    list.run { removeAll { it == 1 } }
    println(list)
}

private fun case_kuu_575_range_value_semantics() {
    val intRange = 1..3
    val sameIntRange = 1..3
    val differentIntRange = 1..4
    val emptyIntRange = 5..2
    val otherEmptyIntRange = 10..0
    val steppedProgression = 1..10 step 3
    val sameSteppedProgression = 1..10 step 3
    val steppedLongProgression = 1L..10L step 3
    val sameSteppedLongProgression = 1L..10L step 3
    val steppedCharProgression = 'a'..'f' step 2
    val sameSteppedCharProgression = 'a'..'f' step 2
    val longUntil = 4294967297L until 4294967300L
    val sameLongUntil = 4294967297L until 4294967300L
    val longDownTo = 4294967299L downTo 4294967297L
    val sameLongDownTo = 4294967299L downTo 4294967297L
    val charUntil = 'a' until 'c'
    val sameCharUntil = 'a' until 'c'
    val charDownTo = 'c' downTo 'a'
    val sameCharDownTo = 'c' downTo 'a'
    val longRange = 1L..3L
    val charRange = 'a'..'c'

    println(intRange == sameIntRange)
    println(intRange == differentIntRange)
    println(emptyIntRange == otherEmptyIntRange)
    println(steppedProgression == sameSteppedProgression)
    println(steppedLongProgression == sameSteppedLongProgression)
    println(steppedCharProgression == sameSteppedCharProgression)
    println(longUntil == sameLongUntil)
    println(longDownTo == sameLongDownTo)
    println(charUntil == sameCharUntil)
    println(charDownTo == sameCharDownTo)
    println(longRange == (1L..3L))
    println(charRange == ('a'..'c'))

    println(intRange.hashCode())
    println(emptyIntRange.hashCode())
    println(steppedProgression.hashCode())
    println(steppedLongProgression.hashCode())
    println(steppedCharProgression.hashCode())
    println(longUntil.hashCode())
    println(longDownTo.hashCode())
    println(charUntil.hashCode())
    println(charDownTo.hashCode())
    println(longRange.hashCode())
    println(charRange.hashCode())

    println(listOf(intRange).contains(sameIntRange))
    println(mapOf(intRange to "int")[sameIntRange])
    println(intRange.equals(sameIntRange))
    println(intRange.hashCode() == sameIntRange.hashCode())
}

private fun case_kuu_583_result_unit_hashcode() {
    val intResultHash: Int = Result.success(1).hashCode()
    val stringResultHash: Int = Result.success("abc").hashCode()
    val firstHash: Int = Result.success(1).hashCode()
    val secondHash: Int = Result.success(1).hashCode()
    val nullResultHash: Int = Result.success(null).hashCode()
    val exception = IllegalStateException("x")
    val failureHash: Int = Result.failure<Int>(exception).hashCode()

    println(intResultHash)
    println(stringResultHash)
    println(firstHash == secondHash)
    println(nullResultHash)
    println(failureHash == exception.hashCode())
}

// KUU-601: A reversed IntProgression must remain iterable in a for-loop.
private fun case_kuu_601_reversed_for_in() {
    for (i in (1..3).reversed()) print(i)
    println()

    val progression = (1..3).reversed()
    for (i in progression) print(i)
    println()

    val range: IntRange = 1..3
    for (i in range.reversed()) print(i)
    println()

    for (i in 3 downTo 1) print(i)
    println()

    println((1..3).reversed().count())
}

// KUU-753: Fully-qualified kotlin package references must resolve through
// class, object, and companion-member paths in expression position.
private fun case_kuu_753_fqn_kotlin_members() {
    println(kotlin.time.Duration.ZERO)
    println(kotlin.math.PI)
    // Pass the object through an existing API so this case stays focused on
    // FQN resolution rather than Charset.toString() formatting.
    println("hello".toByteArray(kotlin.text.Charsets.UTF_8).size)
}

private fun kuDurationDivideCaptured(duration: Duration, scale: Double): Duration {
    val operation: () -> Duration = { duration / scale }
    return operation()
}

private fun caseMonotonicTimeSourceToString() {
    println(TimeSource.Monotonic)
    println(TimeSource.Monotonic.toString())
    val source: TimeSource = TimeSource.Monotonic
    println(source)
    println(source.toString())
    val erased: Any = TimeSource.Monotonic
    println(erased)
    println(erased.toString())
    println("$erased")
}

private fun caseDurationUnitFormatting() {
    val d = 1250.milliseconds
    val absent: Duration? = null
    println(d.toString(DurationUnit.SECONDS))
    println(d.toString(decimals = 2, unit = DurationUnit.SECONDS))
    println(absent?.toString(DurationUnit.SECONDS, 2))
    println((-d).toString(DurationUnit.SECONDS, 1))
    println(30.toDuration(DurationUnit.MICROSECONDS).toString(DurationUnit.MINUTES, 6))
    println(18.toDuration(DurationUnit.NANOSECONDS).toString(DurationUnit.HOURS, 11))
    println(500_000_000_000_000_256L.toDuration(DurationUnit.NANOSECONDS).toString(DurationUnit.MICROSECONDS, 1))
    println((-1).milliseconds.toString(DurationUnit.SECONDS, 2))
    println(d.toString(DurationUnit.SECONDS, 20))
    println(Duration.INFINITE.toString(DurationUnit.SECONDS, 2))
    try {
        println(d.toString(DurationUnit.SECONDS, -1))
    } catch (error: IllegalArgumentException) {
        println(error.message)
    }
}

private fun caseDurationCapturedNegativeZero() {
    for (duration in listOf(Duration.INFINITE, -Duration.INFINITE, 1.seconds, (-1).seconds)) {
        for (scale in listOf(-0.0, 0.0)) {
            val operation: () -> Duration = { duration / scale }
            val withParameter: (Double) -> Duration = { duration / it }
            println(duration / scale)
            println(operation())
            println(kuDurationDivideCaptured(duration, scale))
            println(withParameter(scale))
        }
    }
}

private fun caseDurationInfinityArithmetic() {
    val negative = Duration.parse("-Infinity")
    val positive = Duration.parse("Infinity")
    println(negative + 1.seconds)
    println(1.seconds + negative)
    println(positive + (-1).seconds)
    println((-1).seconds + positive)
    println(negative - 1.seconds)
    println(1.seconds - negative)
    println(positive - positive.unaryMinus())
    println(negative + negative)
    println(positive + positive)
    println(negative + 4_611_686_018_427_387_902L.milliseconds)
    println(-negative)
    println(negative.absoluteValue)
    println(negative * 2)
    println(negative * -2)
    println(negative / 2)
    println(negative / -2)
    println(negative * 0.5)
    println(negative * -0.5)
    println(negative / 0.5)
    println(negative / -0.5)
    println((negative / positive).isNaN())
    println(1.seconds / Double.POSITIVE_INFINITY == 0.seconds)
}

private fun kuReportUndefinedDuration(operation: () -> Duration) {
    try {
        println(operation())
    } catch (e: IllegalArgumentException) {
        println(e.message)
    }
}

private fun caseDurationInfinityUndefinedArithmetic() {
    val positive = Duration.INFINITE
    val negative = Duration.parse("-Infinity")
    kuReportUndefinedDuration { positive + negative }
    kuReportUndefinedDuration { negative + positive }
    kuReportUndefinedDuration { positive - positive }
    kuReportUndefinedDuration { negative - negative }
    kuReportUndefinedDuration { positive * 0 }
    kuReportUndefinedDuration { negative * 0.0 }
    kuReportUndefinedDuration { 0.seconds / 0 }
    kuReportUndefinedDuration { 0.seconds / 0.0 }
    kuReportUndefinedDuration { positive / Double.POSITIVE_INFINITY }
    kuReportUndefinedDuration { negative / Double.NEGATIVE_INFINITY }
    println(positive / 0)
    println(negative / 0)
    println(positive / -0.0)
    println(negative / -0.0)
}

private fun caseMigratedCompilesKotlinVersionComponents() {
    val short = KotlinVersion(2, 1)
    val full = KotlinVersion(2, 1, 20)
    println(short.patch)
    println(full.major)
    println(full.minor)
    println(full.patch)
}

private fun caseMigratedCompilesKotlinVersionComparisonHelpers() {
    val baseline = KotlinVersion(2, 1, 20)
    println(KotlinVersion.CURRENT.isAtLeast(1, 0))
    println(baseline.compareTo(KotlinVersion(2, 1)) > 0)
    println(baseline < KotlinVersion(2, 2, 0))
    println(baseline.isAtLeast(2, 1, 21))
    println(KotlinVersion.CURRENT.toString())
}

private fun caseIntOverflowArithmetic() {
    println(Int.MAX_VALUE + 1)
    println(Int.MIN_VALUE - 1)
    println(Int.MAX_VALUE * 2)
    println(100000 * 100000)
    println(-Int.MIN_VALUE)
    println(Int.MIN_VALUE / -1)
    println(Int.MIN_VALUE % -1)
}

fun edgeIntOverflowAddOne(x: Int): Int = x + 1
fun edgeIntOverflowSquare(x: Int): Int = x * x
fun edgeIntOverflowNegate(x: Int): Int = -x

private fun caseIntOverflowRuntime() {
    println(edgeIntOverflowAddOne(Int.MAX_VALUE))
    println(edgeIntOverflowSquare(100000))
    println(edgeIntOverflowNegate(Int.MIN_VALUE))
    var acc = 1
    for (i in 0 until 31) {
        acc *= 2
    }
    println(acc)
}

private fun caseIntShiftSemantics() {
    println(1 shl 31)
    println(1 shl 32)
    println(1 shl 33)
    println(-1 ushr 28)
    println(-1 ushr 0)
    println(-8 shr 1)
    println(256 shr 4)
    println(Int.MIN_VALUE shr 31)
    println(Int.MIN_VALUE ushr 31)
}

private fun caseIntBitwiseSemantics() {
    println(0xFF and 0x0F)
    println(0xF0 or 0x0F)
    println(0b1010 xor 0b0110)
    println(0.inv())
    println(255.inv())
}

private fun caseLongArithmetic64Bit() {
    println(2147483647L + 1L)
    println(1000000000L * 1000000000L)
    println(1L shl 40)
    println(Long.MAX_VALUE)
    val i = 2000000000
    val l = 3000000000L
    println(i + l)
}

private fun case_kuu_819_long_range_boundary_iteration() {
    // KUU-819: signed range iteration must terminate at the inclusive
    // endpoint instead of wrapping to the opposite boundary.

    // Singleton ranges on the boundary.
    println((Long.MAX_VALUE..Long.MAX_VALUE).toList())
    println((Long.MIN_VALUE..Long.MIN_VALUE).toList())
    println((Long.MAX_VALUE..Long.MAX_VALUE).count())

    // Multi-element progressions ending exactly on the boundary.
    println((Long.MAX_VALUE - 4L..Long.MAX_VALUE step 2L).toList())
    println((Long.MIN_VALUE + 4L downTo Long.MIN_VALUE step 2L).toList())

    // reversed() of a boundary-ending range.
    println((Long.MAX_VALUE - 2L..Long.MAX_VALUE).reversed().toList())

    // Explicit iterator stays exhausted after the endpoint.
    val it = (Long.MAX_VALUE - 1L..Long.MAX_VALUE).iterator()
    while (it.hasNext()) println(it.next())
    println(it.hasNext())

    // Keep the generic Iterable dispatch path working for a range value too.
    val iterableRange: Iterable<Long> = Long.MAX_VALUE..Long.MAX_VALUE
    val iterableIterator = iterableRange.iterator()
    println(iterableIterator.hasNext())
    println(iterableIterator.next())
    println(iterableIterator.hasNext())

    // for-in over a boundary-ending range.
    for (v in Long.MAX_VALUE - 2L..Long.MAX_VALUE) println(v)

    // contains on stepped progressions. NOTE: real kotlinc linear-scans `in`
    // on progressions, so spans are kept small enough to verify — the
    // full-span (>2^63 distance) variants are covered by unit tests and by
    // the ULong cases below.
    println(Int.MAX_VALUE in (Int.MIN_VALUE + 2..Int.MAX_VALUE))
    println(1 in (10 downTo 1 step 3))
    println(0 in (10 downTo 1 step 3))
    println(7 in (1..10 step 3))

    // take/drop/sum on boundary-ending IntRanges.
    println((Int.MAX_VALUE - 1..Int.MAX_VALUE).take(5))
    println((Int.MAX_VALUE - 1..Int.MAX_VALUE).drop(1))
    println((Int.MIN_VALUE..Int.MIN_VALUE).sum())

    // Int sums wrap at 32 bits (Int.MIN + (MIN+1) + (MIN+2) mod 2^32).
    println((Int.MIN_VALUE..Int.MIN_VALUE + 2).sum())

    // Descending ULong contains: the Kotlin-side path keeps ULong
    // comparisons exact; negative step must not sign-extend.
    println((9uL downTo 0uL step 3).contains(0uL))
    println((9uL downTo 0uL step 3).contains(4uL))
    println((9uL downTo 3uL step 3).contains(0uL))
}

// KUU-965: Package-qualified kotlin.comparisons.minOf/maxOf calls fold
// through the same inline lowering as the unqualified spelling instead of
// emitting a reference to the source-backed (never-linked) symbol.
// KUU-3074: expose the enum declaration class through Kotlin's supported JVM property.
enum class Direction {
    NORTH,
    SOUTH {
        override fun toString(): String = "south"
    }
}

fun <E : Enum<E>> declaringSimpleName(value: E): String = value.declaringJavaClass.simpleName

private fun caseMigratedEnumDeclaringJavaClassReturnsDeclarationForEntriesAndGenericReceivers() {
    println(Direction.NORTH.declaringJavaClass.simpleName)
    println(Direction.SOUTH.declaringJavaClass.simpleName)
    println(declaringSimpleName(Direction.SOUTH))
}

val l: Any = {}

private fun caseMigratedDesiredAssertionStatusControlStillWorks() {
    l.javaClass.desiredAssertionStatus()
    println("OK")
}

private fun case_kuu_965_fqn_comparisons_minof() {
    println(kotlin.comparisons.minOf(2L, 3L))
    println(kotlin.comparisons.maxOf(2L, 3L))
    println(kotlin.comparisons.minOf(5, 1))
    println(kotlin.comparisons.maxOf(5, 1))
    println(kotlin.comparisons.minOf(2L, 3L, 1L))
    println(kotlin.comparisons.minOf(4L, 2L, 6L, 1L))
    println(kotlin.comparisons.minOf(2.5, 1.5))
    println(kotlin.comparisons.maxOf(2.5f, 1.5f))
    println(kotlin.comparisons.minOf("abc", "abd"))
    println(kotlin.comparisons.maxOf("abc", "abd"))
    println(kotlin.comparisons.minOf(3, 2, 1, comparator = kotlin.comparisons.naturalOrder<Int>()))
    println(kotlin.comparisons.maxOf(3, 2, 1, comparator = kotlin.comparisons.naturalOrder<Int>()))
}

fun primitiveComparison1ByteComparisons(b: Byte, s: Short, i: Int, l: Long, f: Float, d: Double) {
    println(b.compareTo(b))
    println(b.compareTo(s))
    println(b.compareTo(i))
    println(b.compareTo(l))
    println(b.compareTo(f))
    println(b.compareTo(d))
}
fun primitiveComparison1ShortComparisons(s: Short, b: Byte, i: Int, l: Long, f: Float, d: Double) {
    println(s.compareTo(b))
    println(s.compareTo(s))
    println(s.compareTo(i))
    println(s.compareTo(l))
    println(s.compareTo(f))
    println(s.compareTo(d))
}
data class Point(val x: Float, val y: Double, val label: Char)
private fun caseDataClassToStringFloatDoubleCharProperties() {
    val p = Point(1.5f, 2.75, 'A')
    println(p.toString())
    println(p)
}

data class Pt(val x: Int, val y: Int)
data class Named(val name: String, val pt: Pt)
class Label(val value: String) {
    override fun toString(): String = "label=$value"
}
data class WithLabel(val label: Label)
open class Base {
    override fun toString(): String = "base"
}
class Child : Base() {
    override fun toString(): String = "child"
}
data class WithBase(val value: Base)
private fun caseDataClassToStringNestedUserDefinedClassProperties() {
    println(Pt(1, 2).toString())
    println(Named("n", Pt(1, 2)).toString())
    println(WithLabel(Label("custom")).toString())
    println(WithBase(Base()).toString())
    println(WithBase(Child()).toString())
}

data class NullablePoint(val x: Float?, val y: Double?, val label: Char?)
private fun caseDataClassToStringNullableFloatDoubleCharProperties() {
    val real = NullablePoint(1.5f, 2.75, 'A')
    println(real.toString())
    println(real)

    val allNull = NullablePoint(null, null, null)
    println(allNull.toString())
    println(allNull)
}

private fun kuu854ReturnsMin(): Long? = Long.MIN_VALUE
private fun kuu854TakesNullable(x: Long?): Boolean = x != null

private fun caseNullablePrimitiveLocalSlots() {
    val m: Long? = Long.MIN_VALUE
    println(m)
    println(m != null)

    var v: Long? = 1L
    v = Long.MIN_VALUE
    println(v != null)
    println(v)
    v = null
    println(v != null)

    val d: Double? = -0.0
    println(d != null)
    println(d)
    val f: Float? = -0.0f
    println(f != null)
    val u: ULong? = 9223372036854775808UL
    println(u != null)
    println(u)

    val r = kuu854ReturnsMin()
    println(r != null)
    println(r)
    println(kuu854TakesNullable(Long.MIN_VALUE))

    val elvis: Long? = (null as Long?) ?: Long.MIN_VALUE
    println(elvis != null)
    println(elvis)

    println(m?.plus(1))
    println(when (m) { null -> "isnull"; else -> "notnull" })

    val sc: Long? = Long.MIN_VALUE
    if (sc != null) { println(sc + 1) }
}

private class Kuu854NullablePrimitiveHolder {
    var field: Long? = 0L
    var initialized: Long? = Long.MIN_VALUE
    var viaSetter: Long? = null
        set(v) { field = v }
    var secondary: Long? = null
    constructor()
    constructor(v: Long) : this() { secondary = v }
}

private var kuu854Captured: Long? = null
private fun kuu854Capture(): () -> Unit {
    var cell: Long? = 5L
    return { kuu854Captured = cell; cell = Long.MIN_VALUE }
}

private fun caseNullablePrimitiveFieldsAndRuntime() {
    val h = Kuu854NullablePrimitiveHolder()
    println(h.initialized != null)
    println(h.initialized)
    h.field = Long.MIN_VALUE
    println(h.field != null)
    println(h.field)
    h.viaSetter = Long.MIN_VALUE
    println(h.viaSetter != null)
    println(h.viaSetter)
    val h2 = Kuu854NullablePrimitiveHolder(Long.MIN_VALUE)
    println(h2.secondary != null)
    println(h2.secondary)

    val lam = kuu854Capture()
    lam()
    println(kuu854Captured)

    val anyv: Any = Long.MIN_VALUE
    val cast = anyv as? Long
    println(cast != null)
    println(cast)

    println("-9223372036854775808".toLongOrNull())
    println("-9223372036854775808".toLongOrNull() != null)
    println("abc".toLongOrNull())
    println("9223372036854775808".toULongOrNull() != null)
    println("-0.0".toDoubleOrNull() != null)
    println("-0.0".toFloatOrNull() != null)

    val la = longArrayOf(Long.MIN_VALUE)
    println(la.firstOrNull())
    println(la.firstOrNull() != null)
    println(longArrayOf().firstOrNull())

    val rng = Long.MIN_VALUE..Long.MIN_VALUE
    println(rng.firstOrNull())
    println(rng.lastOrNull())
    println(rng.randomOrNull() != null)

    val arr = arrayOfNulls<Long>(1)
    arr[0] = Long.MIN_VALUE
    println(arr[0])
    println(arr[0] != null)
}

private fun kuu854PairEq(a: Double?, b: Double?) = a == b
private fun kuu854PairNe(a: Double?, b: Double?) = a != b
private fun kuu854MixedEq(a: Double?, b: Double) = a == b
private fun kuu854FloatPairEq(a: Float?, b: Float?) = a == b

private fun caseNullablePrimitiveIeeeEquality() {
    println(kuu854PairEq(-0.0, 0.0))
    println(kuu854PairEq(Double.NaN, Double.NaN))
    println(kuu854PairEq(-0.0, -0.0))
    println(kuu854PairEq(null, -0.0))
    println(kuu854PairEq(-0.0, null))
    println(kuu854PairEq(null, null))
    println(kuu854PairNe(-0.0, 0.0))
    println(kuu854MixedEq(-0.0, 0.0))
    println(kuu854MixedEq(Double.NaN, Double.NaN))
    println(kuu854FloatPairEq(-0.0f, 0.0f))
    println(kuu854FloatPairEq(Float.NaN, Float.NaN))

    val m: Long? = Long.MIN_VALUE
    val m2: Long? = Long.MIN_VALUE
    println(m == Long.MIN_VALUE)
    println(Long.MIN_VALUE == m)
    println(m == m2)
    println(m != m2)
    val u: ULong? = 9223372036854775808UL
    println(u == 9223372036854775808UL)
}

private fun caseNarrowPrimitiveCompareTo() {
    primitiveComparison1ByteComparisons(1, 2, 2, 2L, 1.5f, 1.5)
    primitiveComparison1ShortComparisons(2, 1, 3, 3L, 2.5f, 2.5)
    println(1.toByte().compareTo(2))
    println(1.toShort().compareTo(2))
    println(Byte.MIN_VALUE.compareTo(Byte.MAX_VALUE))
    println(Short.MAX_VALUE.compareTo(Short.MIN_VALUE))
    println(Byte.MAX_VALUE.compareTo(Long.MIN_VALUE))
    println(Short.MIN_VALUE.compareTo(Long.MAX_VALUE))
    println(Short.MAX_VALUE.compareTo(65536L))
    println(Byte.MIN_VALUE.compareTo(-128.0))
    println(0.toByte().compareTo(-0.0))
    println(0.toShort().compareTo(-0.0f))
    println(1.toByte().compareTo(Double.NaN))
    println(1.toShort().compareTo(Float.POSITIVE_INFINITY))
}

fun <T : Comparable<T>> primitiveComparison2Compare(a: T, b: T): Int = a.compareTo(b)
fun primitiveComparison2Receiver(value: Byte?): Byte? {
    println("receiver")
    return value
}
fun primitiveComparison2Argument(): Double {
    println("argument")
    return 2.0
}
private fun caseNarrowPrimitiveCompareToSafeCall() {
    println(primitiveComparison2Receiver(1)?.compareTo(primitiveComparison2Argument()))
    println(primitiveComparison2Receiver(null)?.compareTo(primitiveComparison2Argument()))
    val short: Short? = -32768
    println(short?.compareTo(Long.MAX_VALUE))
    println(short?.compareTo(-32768.5f))
    val absent: Short? = null
    println(absent?.compareTo(primitiveComparison2Argument()))
    println(primitiveComparison2Compare(Byte.MIN_VALUE, Byte.MAX_VALUE))
    println(primitiveComparison2Compare(Short.MAX_VALUE, Short.MIN_VALUE))
    val byteComparable: Comparable<Byte> = Byte.MIN_VALUE
    val shortComparable: Comparable<Short> = Short.MAX_VALUE
    println(byteComparable.compareTo(Byte.MAX_VALUE))
    println(shortComparable.compareTo(Short.MIN_VALUE))
    val comparator: (Byte, Double) -> Int = { a, b -> a.compareTo(b) }
    println(comparator(-128, -127.5))
}

private operator fun UByte.compareTo(other: Int): Int = 123
private operator fun Byte.compareTo(other: UByte): Int = 124

@OptIn(ExperimentalUnsignedTypes::class)
private fun caseUnsignedWidthCompareToAndLexicalSelection() {
    val b = ByteArray(1) { -1 }.asUByteArray()[0]
    val s = ShortArray(1) { -1 }.asUShortArray()[0]
    val i = IntArray(1) { -1 }.asUIntArray()[0]
    val l = LongArray(1) { -1L }.asULongArray()[0]
    println(b.compareTo(b))
    println(b.compareTo(s))
    println(b.compareTo(i))
    println(b.compareTo(l))
    println(s.compareTo(b))
    println(s.compareTo(s))
    println(s.compareTo(i))
    println(s.compareTo(l))
    println(i.compareTo(b))
    println(i.compareTo(s))
    println(i.compareTo(i))
    println(i.compareTo(l))
    println(l.compareTo(b))
    println(l.compareTo(s))
    println(l.compareTo(i))
    println(l.compareTo(l))
    println(i.compareTo(4294967296uL))
    println(i.compareTo(4294967295u))
    println(l.compareTo(18446744073709551615uL))
    println(9223372036854775808uL.compareTo(i))
    println(b.compareTo(3))
    val signed: Byte = 1
    println(signed.compareTo(b))
    val narrow: UByte? = b
    println(narrow?.compareTo(3))
    var nullable: UInt? = i
    var count = 0
    fun argument(): ULong {
        count++
        nullable = 0u
        return 1uL
    }
    println(nullable?.compareTo(argument()))
    nullable = null
    println(nullable?.compareTo(argument()))
    println(count)
}

private fun caseMixedFloatingPointCompareTo() {
    println(1.5.compareTo(2))
    println(1.5.compareTo(2L))
    println(2.0.compareTo(3))
    println(1.5f.compareTo(2))
    println(1.5f.compareTo(2.0))
    println(2.0.compareTo(4607182418800017408L))
    println(1.5.compareTo(2f))
    println(1.5f.compareTo(2L))
    val byte: Byte = 2
    val short: Short = 2
    println(1.5.compareTo(byte))
    println(1.5.compareTo(short))
    println(1.5f.compareTo(byte))
    println(1.5f.compareTo(short))
}

fun primitiveComparison4CompareDouble(a: Double, b: Long): Int = a.compareTo(b)
fun primitiveComparison4CompareFloat(a: Float, b: Double): Int = a.compareTo(b)
private fun caseMixedFloatingPointCompareToEdges() {
    println(primitiveComparison4CompareDouble(-1.5, -2L))
    println(primitiveComparison4CompareDouble(2.0, 2L))
    println(primitiveComparison4CompareDouble(9007199254740992.0, 9007199254740993L))
    println(16777216f.compareTo(16777217))
    println(16777216f.compareTo(16777217L))
    println(primitiveComparison4CompareFloat(16777216f, 16777217.0))
    println(16777217.0.compareTo(16777216f))
    println(Double.NaN.compareTo(2))
    println(Float.NaN.compareTo(Double.NaN))
    println(Float.POSITIVE_INFINITY.compareTo(Long.MAX_VALUE))
    println(Double.NEGATIVE_INFINITY.compareTo(Long.MIN_VALUE))
    println((-0.0).compareTo(0))
    println((-0.0f).compareTo(0L))
    println((-0.0f).compareTo(0.0))
    println(0.0.compareTo(-0.0f))
}

fun primitiveComparison5Receiver(value: Float?): Float? {
    println("receiver")
    return value
}
fun primitiveComparison5Argument(): Double {
    println("argument")
    return 2.0
}
private fun caseMixedFloatingPointCompareToSafeCall() {
    println(primitiveComparison5Receiver(1.5f)?.compareTo(primitiveComparison5Argument()))
    println(primitiveComparison5Receiver(null)?.compareTo(primitiveComparison5Argument()))
    val double: Double? = 1.5
    println(double?.compareTo(2))
    val zero: Float? = -0.0f
    println(zero?.compareTo(0.0))
    val nan: Float? = Float.NaN
    println(nan?.compareTo(Double.NaN))
    val comparator: (Float, Double) -> Int = { a, b -> a.compareTo(b) }
    println(comparator(1.5f, 2.0))
}

fun compareChars(lhs: Char, rhs: Char): Int = lhs.compareTo(rhs)

private fun caseMigratedCharCompareToNormalizesUTF16Boundaries() {
    println(Char.MAX_VALUE.compareTo(Char.MIN_VALUE))
    println(Char.MIN_VALUE.compareTo(Char.MAX_VALUE))
    println(Char.MAX_VALUE.compareTo(Char.MAX_VALUE))
    println(compareChars('\u7FFF', '\u8000'))
    println(compareChars('\uD800', '\uDC00'))
    println(compareChars('\uDFFF', '\uD800'))
    println(compareChars('\uD800', '\uD800'))
    println('z' - 'a')
    println(Char.MAX_VALUE - Char.MIN_VALUE)
    println('a' < 'z')
    println(Char.MAX_VALUE > Char.MIN_VALUE)
}

fun <T : Comparable<T>> compareGeneric(lhs: T, rhs: T): Int = lhs.compareTo(rhs)
fun compareComparable(lhs: Comparable<Char>, rhs: Char): Int = lhs.compareTo(rhs)
fun asComparable(value: Char): Comparable<Char> = value

private fun caseMigratedCharCompareToDistinguishesGenericDispatch() {
    println('z'.compareTo('a'))
    val comparable: Comparable<Char> = asComparable('z')
    println(comparable.compareTo('a'))
    println(comparable)
    println(compareComparable(comparable, 'a'))
    println(compareGeneric('z', 'a'))
    println(compareGeneric('a', 'z'))
    println(compareGeneric(Char.MAX_VALUE, Char.MIN_VALUE))
    println(compareGeneric(Char.MIN_VALUE, Char.MAX_VALUE))
    println(compareGeneric('a', 'a'))
    println(compareComparable('z', 'a'))
    println(compareGeneric(122, 97))
}

fun compareComparable(value: Comparable<Char>): Int = value.compareTo('a')

fun unescaped() {
    val value: Comparable<Char> = 'z'
    println(value.compareTo('a'))
    println(value.compareTo('z'))
    println(value.compareTo('x'))
}

fun escaped() {
    val value: Comparable<Char> = 'z'
    println(value.compareTo('a'))
    println(value)
    println(compareComparable(value))
}

private fun caseMigratedComparableCharLocalEscapeAnalysis() {
    unescaped()
    escaped()
    val nullable: Comparable<Char>? = 'z'
    println(nullable?.compareTo('a'))
    val copySource: Comparable<Char> = 'z'
    val copyTarget = copySource
    println(copySource.compareTo('a'))
    println(copyTarget.compareTo('a'))
    println(copyTarget)
}

class AtomicNullableLoadToken(val text: String)
@OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
fun <T> readAtomicNullableLoad(ref: AtomicReference<T>): T = ref.load()

@OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
private fun caseAtomicNominalNullableLoad() {
    val ints = AtomicReference<Int?>(null)
    println(ints.load())
    println(readAtomicNullableLoad(ints))
    ints.store(7)
    println(readAtomicNullableLoad(ints))
    ints.store(null)
    println(readAtomicNullableLoad(ints))
    println(readAtomicNullableLoad(AtomicReference<Boolean?>(null)))
    println(readAtomicNullableLoad(AtomicReference<Double?>(null)))
    println(readAtomicNullableLoad(AtomicReference<Char?>(null)))
    println(readAtomicNullableLoad(AtomicReference<Long?>(null)))
    println(readAtomicNullableLoad(AtomicReference<String?>(null)))
    val first = AtomicNullableLoadToken("same")
    val second = AtomicNullableLoadToken("same")
    val refs = AtomicReference(first)
    println(readAtomicNullableLoad(refs) === first)
    println(readAtomicNullableLoad(refs) === second)
}

@OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
private fun caseAtomicDynamicStringReferenceIdentity() {
    val first = charArrayOf('s', 'a', 'm', 'e').concatToString()
    val second = charArrayOf('s', 'a', 'm', 'e').concatToString()
    val atomic = AtomicReference(first)
    println(atomic.compareAndSet(second, "wrong"))
    println(atomic.compareAndExchange(second, "wrong") === first)
    println(atomic.load() === first)
    println(atomic.compareAndSet(atomic.load(), "correct"))
    println(atomic.load())
    val array = AtomicArray(arrayOf(first))
    println(array.compareAndSetAt(0, second, "wrong"))
    println(array.compareAndExchangeAt(0, second, "wrong") === first)
    println(array.loadAt(0) === first)
    println(array.compareAndSetAt(0, array.loadAt(0), "correct"))
    println(array.loadAt(0))
}

class AtomicNamedStoreEntry(val name: String)
@OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
private fun caseAtomicArrayNamedStoreAt() {
    val entry = AtomicNamedStoreEntry("item")
    val array = AtomicArray<AtomicNamedStoreEntry?>(arrayOf(null))
    array.storeAt(newValue = entry, index = 0)
    println(array.loadAt(0) === entry)
    println(array.loadAt(0)?.name)
    array.storeAt(index = 0, newValue = null)
    println(array.loadAt(0))
}

data class Token(val value: String)

@OptIn(kotlin.concurrent.atomics.ExperimentalAtomicApi::class)
private fun caseAtomicScalarReferenceAndIntOperations() {
    val initial = Token("a")
    val updated = Token("b")
    val ref = AtomicReference(initial)
    println(ref.load().value)
    println(ref.compareAndSet(Token("x"), updated))
    println(ref.compareAndSet(initial, updated))
    println(ref.exchange(Token("c")).value)
    println(ref.load().value)

    val count = AtomicInt(1)
    println(count.load())
    println(count.addAndFetch(4))
    println(count.fetchAndAdd(3))
    println(count.compareAndExchange(8, 10))
    println(count.compareAndExchange(9, 10))
    println(count.load())
}

private fun casePrimitiveCompareTo() {
    // Int — direct member call
    println(10.compareTo(20))
    println(20.compareTo(10))
    println(7.compareTo(7))
    // Int — inside a (Int, Int) -> Int lambda
    val cmpInt: (Int, Int) -> Int = { x, y -> x.compareTo(y) }
    println(cmpInt(30, 5))
    // Long
    println(100L.compareTo(200L))
    // Double — direct and inside a (Double, Double) -> Int lambda
    println(2.5.compareTo(1.5))
    val cmpDouble: (Double, Double) -> Int = { x, y -> x.compareTo(y) }
    println(cmpDouble(1.0, 9.0))
    // Float — direct and inside a (Float, Float) -> Int lambda
    println(2.5f.compareTo(1.5f))
    val cmpFloat: (Float, Float) -> Int = { x, y -> x.compareTo(y) }
    println(cmpFloat(1.0f, 9.0f))
    // Boolean (false < true)
    println(false.compareTo(true))

    var receiver = 10
    val direct = receiver.compareTo(if (receiver == 10) { receiver = 20; 15 } else 0)
    println("compare_receiver=$direct:$receiver")

    receiver = 10
    val mixed = receiver.compareTo(if (receiver == 10) { receiver = 20; 15.5 } else 0.0)
    println("mixed_compare_receiver=$mixed:$receiver")
    println("compare_receiver_control=${receiver.compareTo(15)}")
}

private fun case_kuu_999_closed_floating_point_range_members() {
    val r = 0.0..1.0
    println(r.start)
    println(r.endInclusive)
    println(r.isEmpty())
    println(r.toString())
    println((1.0..0.0).isEmpty())

    val f = 0.0f..1.0f
    println(f.start)
    println(f.endInclusive)
    println(f.isEmpty())
    println(f.toString())
    println((1.0f..0.0f).isEmpty())

    val doubleRange: ClosedFloatingPointRange<Double> = -1.25..2.5
    val doubleStart: Double = doubleRange.start
    val doubleEnd: Double = doubleRange.endInclusive
    println(doubleStart)
    println(doubleEnd)
    println(doubleEnd - doubleStart)
    println(doubleRange.isEmpty())
    println(doubleRange.toString())
    val doubleAlias = doubleRange
    println(doubleAlias.start)
    println(doubleAlias.endInclusive)

    val floatRange: ClosedFloatingPointRange<Float> = -1.25f..2.5f
    val floatStart: Float = floatRange.start
    val floatEnd: Float = floatRange.endInclusive
    println(floatStart)
    println(floatEnd)
    println(floatEnd - floatStart)
    println(floatRange.isEmpty())
    println(floatRange.toString())
    val floatAlias = floatRange
    println(floatAlias.start)
    println(floatAlias.endInclusive)

    println((-2.5..-1.25).start)
    println((-2.5f..-1.25f).endInclusive)
    println((1.0..1.0).isEmpty())
    println((1.0f..1.0f).isEmpty())
    println((Double.NaN..1.0).start)
    println((0.0..Double.NaN).endInclusive)
    println((Double.NaN..1.0).isEmpty())
    println((0.0..Double.NaN).isEmpty())
    println((Float.NaN..1.0f).start)
    println((0.0f..Float.NaN).endInclusive)
    println((Float.NaN..1.0f).isEmpty())
    println((0.0f..Float.NaN).isEmpty())
    println((Double.NEGATIVE_INFINITY..Double.POSITIVE_INFINITY).start)
    println((Double.NEGATIVE_INFINITY..Double.POSITIVE_INFINITY).endInclusive)
    println((Float.NEGATIVE_INFINITY..Float.POSITIVE_INFINITY).start)
    println((Float.NEGATIVE_INFINITY..Float.POSITIVE_INFINITY).endInclusive)
    println((-0.0..0.0).start)
    println((-0.0f..0.0f).start)
    println((1..3).start)
    println((1L..3L).endInclusive)
}

private fun case_kuu_range_progression_step1_equality() {
    println(1..5 step 1); println((1..5).reversed().reversed()); println((1..3 step 1) == (1..3)); println((1..3) == (1..3 step 1))
    println((1L..3L step 1) == (1L..3L)); println(('a'..'c' step 1) == ('a'..'c')); println((1..3) == (1..3))
}

private fun case_kuu_range_until_empty_step() {
    val r = 5 until 3
    println(r); println(r.step); println((5 until 3 step 2).step); println(r.reversed()); println((5L until 3L).step); println(r.isEmpty())
}

private fun case_kuu_range_until_min_bound() {
    val r = 7 until Int.MIN_VALUE; println("${r.first} ${r.last} ${r.isEmpty()}")
    val u = 7u until 0u; println("${u.first} ${u.last} ${u.isEmpty()}")
    val l = 7L until Long.MIN_VALUE; println("${l.first} ${l.last}")
    val ul = 7uL until 0uL; println("${ul.first} ${ul.last} ${ul.isEmpty()}")
    val c = 'x' until '\u0000'; println("${c.first.code} ${c.last.code} ${c.isEmpty()}")
}

// Preserves source regression kuu4593_definitely_null_assertion_member.kt.
// KUU-4593: Member accesses on a definitely-null `!!` receiver resolve
// against the asserted declared type and still throw NullPointerException.
class Box(val foo: Int) {
    fun bar(): Int = foo
}

fun case_codegen_kuu4593_definitely_null_assertion_member() {
    var b: Box? = Box(1)
    b = null
    try {
        println(b!!.foo)
    } catch (e: NullPointerException) {
        println("prop-npe")
    }

    var l: List<Int>? = listOf(1, 2, 3)
    l = null
    try {
        println(l!!.size)
    } catch (e: NullPointerException) {
        println("size-npe")
    }

    var c: Box? = Box(2)
    c = null
    try {
        println(c!!.bar())
    } catch (e: NullPointerException) {
        println("fun-npe")
    }
}

private fun caseRandomNextBitsMember() {
    val r = Random(7)
    val zero = r.nextBits(0)
    val one = r.nextBits(1)
    val thirtyOne = r.nextBits(31)
    // nextBits(32) spans the full Int range (unlike thirtyOne, it can be
    // negative), so there's no range invariant left to assert beyond the
    // call completing without crashing.
    r.nextBits(32)
    println(zero == 0)
    println(one == 0 || one == 1)
    println(thirtyOne >= 0)
    println(true)
    r.nextBits(33)
    println(true)
}

private fun caseRandomDefaultSingleton() {
    val r = Random.Default
    val value = r.nextInt(10)
    println(value >= 0 && value < 10)
}

private fun caseRandomNextBytesSize() {
    val r = Random(7)
    r.nextBytes(4)
    println(true)
}

private fun caseRandomNextULongOverloads() {
    val r = Random(7)
    r.nextULong()
    println(true)

    val until = r.nextULong(10uL)
    println(until < 10uL)

    val ranged = r.nextULong(10uL, 20uL)
    println(ranged >= 10uL && ranged < 20uL)

    val rangeObj = ULongRange(30uL, 35uL)
    val inRange = r.nextULong(rangeObj)
    println(inRange >= 30uL && inRange <= 35uL)

    try {
        r.nextULong(0uL)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }
}

private fun caseRandomNextBytesRange() {
    val r = Random(7)
    val bytes = byteArrayOf(11, 22, 33, 44, 55)
    r.nextBytes(bytes, 1, 4)
    println(bytes[0] == 11.toByte())
    println(bytes[4] == 55.toByte())

    try {
        r.nextBytes(bytes, 3, 6)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }
}

private fun caseRandomNextUIntOverloads() {
    val r = Random(7)
    r.nextUInt()
    println(true)

    val until = r.nextUInt(10u)
    println(until < 10u)

    val ranged = r.nextUInt(10u, 20u)
    println(ranged >= 10u && ranged < 20u)

    val rangeObj = UIntRange(30u, 35u)
    val inRange = r.nextUInt(rangeObj)
    println(inRange >= 30u && inRange <= 35u)

    try {
        r.nextUInt(0u)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }

    try {
        r.nextUInt(5u..3u)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    } catch (e: Exception) {
        println(false)
    }
}

private fun caseRandomNextUBytesOverloads() {
    val r = Random(7)
    val sized = r.nextUBytes(4)
    println(sized.size == 4)

    val filled = ubyteArrayOf(1.toUByte(), 2.toUByte(), 3.toUByte())
    val returned = r.nextUBytes(filled)
    println(returned.size == 3)

    val ranged = ubyteArrayOf(11.toUByte(), 22.toUByte(), 33.toUByte(), 44.toUByte(), 55.toUByte())
    r.nextUBytes(ranged, 1, 4)
    println(ranged[0] == 11.toUByte())
    println(ranged[4] == 55.toUByte())

    try {
        r.nextUBytes(ranged, 3, 6)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }
}

private fun caseRandomNextDoubleRejectsNaNBounds() {
    val r = Random(7)

    try {
        r.nextDouble(Double.NaN, 10.0)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }

    try {
        r.nextDouble(0.0, Double.NaN)
        println(false)
    } catch (e: IllegalArgumentException) {
        println(true)
    }
}

private fun caseJavaRandomConstructorAndMembers() {
    println(JavaRandom().nextInt(100) in 0..99)
    val r = JavaRandom(42)
    println(r.nextInt(100))
    println(r.nextInt(100))
    println(JavaRandom(42).nextInt())
    println(JavaRandom(42L).nextLong())
    println(JavaRandom(42).nextDouble())
    println(JavaRandom(42).nextBoolean())
    println(JavaRandom(42).nextInt(5, 10))
}

private fun caseRandomAsKotlinRandom() {
    val r1: Random = JavaRandom(42).asKotlinRandom()
    val r2: Random = JavaRandom(42).asKotlinRandom()

    println(r1.nextInt(100) == r2.nextInt(100))
}

private fun caseRandomAsJavaRandom() {
    val javaRandom: java.util.Random = Random(42).asJavaRandom()
    println("ok")
}

// KUU-2386: synthesized hashCode must preserve signed zero and canonicalize NaN.
data class DoubleHashValue(val x: Double)
data class DoubleHashPair(val x: Double, val y: Int)

private fun caseDataClassDoubleHash() {
    println(DoubleHashValue(+0.0).hashCode())
    println(DoubleHashValue(-0.0).hashCode())
    println((+0.0).hashCode() != (-0.0).hashCode())
    println(DoubleHashValue(+0.0) != DoubleHashValue(-0.0))
    println(DoubleHashValue(1.5).hashCode())
    println(DoubleHashValue(-2.5).hashCode())
    println(DoubleHashPair(-0.0, 7).hashCode())
    val nan = Double.fromBits(0x7ff0000000000001L)
    println(DoubleHashValue(nan).hashCode())
    println(DoubleHashValue(Double.NaN).hashCode() == DoubleHashValue(nan).hashCode())
    println(DoubleHashValue(Double.NaN) == DoubleHashValue(Double.NaN))
    val values = hashSetOf(DoubleHashValue(+0.0), DoubleHashValue(-0.0), DoubleHashValue(Double.NaN), DoubleHashValue(Double.NaN))
    println(values.size)
    println(values.contains(DoubleHashValue(-0.0)))
    println(values.contains(DoubleHashValue(Double.NaN)))
}

// KUU-2069: an Any smart cast must unbox a primitive extension receiver.
fun show(value: Any) {
    when (value) {
        is Float -> println(value.toRawBits())
        is Double -> println(value.toRawBits())
    }
}
private fun caseSmartCastFloatingRawBits() {
    println(1.25f.toRawBits())
    println(1.25.toRawBits())
    show(1.25f)
    show(1.25)
}

private fun caseMigratedPrimitiveEquals() {
    println(1.equals(1L))
    println(1L.equals(1))
    println(1.equals('1'))
    println('1'.equals(49))
    println(1.0.equals(1L))
    println(1.toByte().equals(1))
    println(1.toShort().equals(1))
    println(1u.equals(1))
    println(1.equals(1))
    println(1L.equals(1L))
    println('1'.equals('1'))
    println(1.0.equals(1.0))
}

// The following Day21 reproducer retains its upstream copyright and license notice.
// SPDX-License-Identifier: Apache-2.0
// License: Tests/CompilerBackendTests/Fixtures/aoc-day01/LICENSE.txt
// KUU-1912: countSteps is copied unchanged from Todd Ginsberg's Day21.kt.
// Copyright (c) 2023 by Todd Ginsberg.
// https://github.com/tginsberg/advent-2023-kotlin/blob/0d5732508025a7e340366594c879b99fe6e7cbf0/src/main/kotlin/com/ginsberg/advent2023/Day21.kt
// Inject the known start to isolate KUU-1891; print distances to isolate KUU-1926.
data class Point2D(val x: Int, val y: Int) {
    fun cardinalNeighbors(): Set<Point2D> = setOf(
        Point2D(x, y - 1), Point2D(x + 1, y), Point2D(x, y + 1), Point2D(x - 1, y)
    )
}
fun Array<CharArray>.isSafe(at: Point2D) =
    at.y in this.indices && at.x in this[at.y].indices
operator fun Array<CharArray>.get(at: Point2D): Char = this[at.y][at.x]
class Garden(input: List<String>, private val start: Point2D) {
    private val gardenMap: Array<CharArray> = input.map { it.toCharArray() }.toTypedArray()
    fun distances(max: Int): List<Int> = countSteps(max).values.sorted()
    private fun countSteps(max: Int = gardenMap.size): Map<Point2D, Int> = buildMap {
        val queue = ArrayDeque<Pair<Point2D, Int>>().apply {
            add(start to 0)
        }
        while (queue.isNotEmpty()) {
            queue.removeFirst().let { (location, distance) ->
                if (location !in this && distance <= max) {
                    this[location] = distance
                    queue.addAll(
                        location
                            .cardinalNeighbors()
                            .filter { it !in this }
                            .filter { gardenMap.isSafe(it) }
                            .filter { gardenMap[it] != '#' }
                            .map { it to distance + 1 }
                    )
                }
            }
        }
    }
}
private fun caseBuildMapDay21CountSteps() {
    val input = listOf(
        "...........", ".....###.#.", ".###.##..#.", "..#.#...#..", "....#.#....",
        ".##..S####.", ".##..#...#.", ".......##..", ".##.#.####.", ".##..##.##.", "..........."
    )
    val garden = Garden(input, Point2D(5, 5))
    println(garden.distances(-1))
    println(garden.distances(0))
    println(garden.distances(2))
    println(garden.distances(6))
    println(garden.distances(10))
}

fun main() {
    println("[migrated_primitive_equals]")
    caseMigratedPrimitiveEquals()
    println("[smart_cast_floating_raw_bits]")
    caseSmartCastFloatingRawBits()

    println("[RandomNextBitsMember]")
    caseRandomNextBitsMember()
    println("[RandomDefaultSingleton]")
    caseRandomDefaultSingleton()
    println("[RandomNextBytesSize]")
    caseRandomNextBytesSize()
    println("[RandomNextULongOverloads]")
    caseRandomNextULongOverloads()
    println("[RandomNextBytesRange]")
    caseRandomNextBytesRange()
    println("[RandomNextUIntOverloads]")
    caseRandomNextUIntOverloads()
    println("[RandomNextUBytesOverloads]")
    caseRandomNextUBytesOverloads()
    println("[RandomNextDoubleRejectsNaNBounds]")
    caseRandomNextDoubleRejectsNaNBounds()
    println("[buffered_output_stream_boundaries]")
    caseBufferedOutputStreamBoundaries()
    println("[RandomAsKotlinRandom]")
    caseRandomAsKotlinRandom()
    println("[RandomAsJavaRandom]")
    caseRandomAsJavaRandom()
    println("[java_random_constructor_and_members]")
    caseJavaRandomConstructorAndMembers()
    println("[kuu3400_primitive_to_big_decimal]")
    case_kuu3400_primitive_to_big_decimal()
    println("[kuu4593_definitely_null_assertion_member]")
    case_codegen_kuu4593_definitely_null_assertion_member()
    println("[kuu1142_private_use_surrogate_collision]")
    case_kuu1142_private_use_surrogate_collision()
    println("[kuu1110_char_directionality_enum_api]")
    caseKuu1110CharDirectionalityEnumAPI()
    println("[kuu1326_no_when_branch_matched_exception]")
    case_kuu1326_no_when_branch_matched_exception()
    println("[ThrowableSuppressedExceptionsRuntime]")
    caseThrowableSuppressedExceptionsRuntime()
    println("[ThrowableStringTemplateConcatIllegalState]")
    caseThrowableStringTemplateConcatIllegalState()
    println("[ThrowableStringTemplateConcatArithmetic]")
    caseThrowableStringTemplateConcatArithmetic()
    println("[TodoNotImplementedError]")
    caseTodoNotImplementedError()
    println("[kuu1326_throwable_suppressed_array]")
    case_kuu1326_throwable_suppressed_array()
    println("[kuu1366_arraydeque_list_hierarchy]")
    case_kuu1366_arraydeque_list_hierarchy()
    println("[kuu2067_enum_set_none_of]")
    case_kuu2067_enum_set_none_of()
    println("[kuu1390_hexformat_number_dsl]")
    case_kuu1390_hexformat_number_dsl()
    println("[kuu3907_filterto_arraylist_capacity_destination]")
    case_kuu3907_filterto_arraylist_capacity_destination()
    println("[kuu4026_mutable_collection_remove_if]")
    case_kuu4026_mutable_collection_remove_if()
    println("[kuu4100_tocollection_arraydeque_destination]")
    case_kuu4100_tocollection_arraydeque_destination()
    println("[kuu4392_destination_factory_inference]")
    case_kuu4392_destination_factory_inference()
    println("[kuu4447_map_entries_remove_equivalent]")
    case_kuu4447_map_entries_remove_equivalent()
    println("[kuu4448_collection_ctor_valid]")
    case_kuu4448_collection_ctor_valid()
    println("[kuu4458_indexed_set_if_expr]")
    case_kuu4458_indexed_set_if_expr()
    println("[kuu4578_map_factory_delegate_inference]")
    case_kuu4578_map_factory_delegate_inference()
    println("[kuu4593_definitely_null_assertion_npe]")
    case_kuu4593_definitely_null_assertion_npe()
    println("[kuu4595_local_class_member_return_inference]")
    case_kuu4595_local_class_member_return_inference()
    println("[kuu2018_thread_local_initial_value]")
    case_kuu2018_thread_local_initial_value()
    println("[kuu2018_thread_local_contracts]")
    case_kuu2018_thread_local_contracts()
    println("[kuu3597_inner_local_capture_with_outer_field] ${caseKuu3597InnerLocalCaptureWithOuterField()}")
    println("[kuu626_string_compareto_utf16_surrogate_order]")
    case_kuu626_string_compareto_utf16_surrogate_order()
    println("[kuu627_list_get_out_of_bounds]")
    case_kuu627_list_get_out_of_bounds()
    println("[kuu960_collection_hof_nullable_lambda_result]")
    case_kuu960_collection_hof_nullable_lambda_result()
    println("[migrated_nullable_boolean_xor_unboxes_receiver_before_intrinsic_call]")
    caseMigratedNullableBooleanXorUnboxesReceiverBeforeIntrinsicCall()
    println("[boolean_extension_takes_selected_argument_type]")
    caseBooleanExtensionTakesSelectedArgumentType()
    println("[migrated_nullable_char_array_concat_to_string_through_safe_call]")
    caseMigratedNullableCharArrayConcatToStringThroughSafeCall()
    println("[migrated_nullable_char_code_unboxes_the_receiver_and_boxes_the_int_result]")
    caseMigratedNullableCharCodeUnboxesTheReceiverAndBoxesTheIntResult()
    println("[kuu_1431_nested_implicit_it]")
    case_kuu_1431_nested_implicit_it()
    println("[kuu_2072_result_equals_hashcode]")
    case_kuu_2072_result_equals_hashcode()
    caseDataClassEqualsOverSuperclass()
    println("[kuu_2852_boxed_nan_equals]")
    case_kuu_2852_boxed_nan_equals()
    println("[kuu4450_stringjoiner_merge]")
    caseKuu4450StringJoinerMerge()
    println("[kuu4451_properties_getproperty]")
    caseKuu4451PropertiesGetProperty()
    println("[kuu_2869_unsigned_small_ranges]")
    case_kuu_2869_unsigned_small_ranges()
    caseImplicitAndNullableUnsignedNarrowing()
    println("[kuu_3123_mutable_map_java8_defaults]")
    case_kuu_3123_mutable_map_java8_defaults()
    println("[kuu_3126_list_get_safe_call_chain]")
    case_kuu_3126_list_get_safe_call_chain()
    println("[kuu_3131_map_compound_assign]")
    case_kuu_3131_map_compound_assign()
    println("[kuu_3232_control_flow_class_name_companion]")
    case_kuu_3232_control_flow_class_name_companion()
    println("[kuu_3395_sumof_run_inside_selector]")
    case_kuu_3395_sumof_run_inside_selector()
    println("[chararray_sumof_int_day14]")
    caseCharArraySumOfIntDay14()

    println("[kuu_3490_boolean_compareto]")
    case_kuu_3490_boolean_compareto()
    println("[kuu_3491_array_join_to_string]")
    case_kuu_3491_array_join_to_string()
    println("[kuu_3537_cloneable]")
    case_kuu_3537_cloneable()
    println("[kuu_3566_reflection_not_supported]")
    case_kuu_3566_reflection_not_supported()
    println("[kuu_3604_sumof_run_selector]")
    case_kuu_3604_sumof_run_selector()
    println("[kuu1982_parsed_ulong_any_callback_returns]")
    caseKuu1982ParsedULongAnyCallbackReturns()
    println("[ulong_long_any_boxing_boundary]")
    caseULongLongAnyBoxingBoundary()
    println("[kuu_3649_callref_primitive_arg]")
    case_kuu_3649_callref_primitive_arg()
    println("[kuu_3667_map_indexed_write_valid]")
    case_kuu_3667_map_indexed_write_valid()
    println("[CrossinlineContextParameterCapture]")
    caseCrossinlineContextParameterCapture()
    println("[GenericMemberContextParameters]")
    caseGenericMemberContextParameters()
    println("[NamedArgumentMultipleContextParameters]")
    caseNamedArgumentMultipleContextParameters()
    println("[ReorderedNamedArgumentsMultipleContextParameters]")
    caseReorderedNamedArgumentsMultipleContextParameters()
    println("[kuu3276_context_plus_assign_local]")
    caseKuu3276ContextPlusAssignLocal()
    println("[kuu3276_context_plus_assign_indexed]")
    caseKuu3276ContextPlusAssignIndexed()
    println("[kuu_3781_context_anonymous_fun_expr_body]")
    case_kuu_3781_context_anonymous_fun_expr_body()
    println("[kuu_3781_context_block_no_optin]")
    case_kuu_3781_context_block_no_optin()
    println("[kuu_3838_object_literal_function_type_supertype]")
    case_kuu_3838_object_literal_function_type_supertype()
    println("[MinOfFloatNaNMultiArg]")
    caseMinOfFloatNaNMultiArg()
    println("[MinOfFloatVararg]")
    caseMinOfFloatVararg()
    println("[kuu_3862_iterable_maxofornull_selector]")
    case_kuu_3862_iterable_maxofornull_selector()
    println("[kuu_3875_local_class_function_supertype]")
    case_kuu_3875_local_class_function_supertype()
    println("[kuu_3997_java_math_toradians]")
    case_kuu_3997_java_math_toradians()
    println("[kuu_4006_lambda_expr_body_anonymous_function]")
    case_kuu_4006_lambda_expr_body_anonymous_function()
    println("[kuu_4019_mutable_map_replace]")
    case_kuu_4019_mutable_map_replace()
    println("[kuu_4040_mutable_map_compute]")
    case_kuu_4040_mutable_map_compute()
    println("[kuu_4025_hexformat_scalar_variants]")
    case_kuu_4025_hexformat_scalar_variants()
    println("[kuu_4409_local_fun_where]")
    case_kuu_4409_local_fun_where()
    println("[kuu_565_implicit_mutable_list]")
    case_kuu_565_implicit_mutable_list()
    println("[kuu_575_range_value_semantics]")
    case_kuu_575_range_value_semantics()
    println("[kuu_583_result_unit_hashcode]")
    case_kuu_583_result_unit_hashcode()
    println("[kuu_601_reversed_for_in]")
    case_kuu_601_reversed_for_in()
    println("[kuu_753_fqn_kotlin_members]")
    case_kuu_753_fqn_kotlin_members()
    println("[duration_captured_negative_zero]")
    caseDurationCapturedNegativeZero()
    println("[duration_unit_formatting]")
    caseDurationUnitFormatting()
    println("[time_source_monotonic_to_string]")
    caseMonotonicTimeSourceToString()
    println("[duration_infinity_arithmetic]")
    caseDurationInfinityArithmetic()
    println("[duration_infinity_undefined_arithmetic]")
    caseDurationInfinityUndefinedArithmetic()
    println("[int_overflow_arithmetic]")
    caseIntOverflowArithmetic()
    println("[migrated_compiles_kotlin_version_components]")
    caseMigratedCompilesKotlinVersionComponents()
    println("[migrated_compiles_kotlin_version_comparison_helpers]")
    caseMigratedCompilesKotlinVersionComparisonHelpers()
    println("[int_overflow_runtime]")
    caseIntOverflowRuntime()
    println("[int_shift_semantics]")
    caseIntShiftSemantics()
    println("[int_bitwise_semantics]")
    caseIntBitwiseSemantics()
    println("[long_arithmetic64_bit]")
    caseLongArithmetic64Bit()
    println("[kuu_819_long_range_boundary_iteration]")
    case_kuu_819_long_range_boundary_iteration()
    println("[kuu_965_fqn_comparisons_minof]")
    case_kuu_965_fqn_comparisons_minof()
    println("[migrated_enum_declaring_java_class_returns_declaration_for_entries_and_generic_receivers]")
    caseMigratedEnumDeclaringJavaClassReturnsDeclarationForEntriesAndGenericReceivers()
    println("[migrated_desired_assertion_status_control_still_works]")
    caseMigratedDesiredAssertionStatusControlStillWorks()
    println("[narrow_primitive_compare_to]")
    caseNarrowPrimitiveCompareTo()
    println("[nullable_primitive_local_slots]")
    caseNullablePrimitiveLocalSlots()
    println("[nullable_primitive_fields_and_runtime]")
    caseNullablePrimitiveFieldsAndRuntime()
    println("[nullable_primitive_ieee_equality]")
    caseNullablePrimitiveIeeeEquality()
    println("[data_class_to_string_float_double_char_properties]")
    caseDataClassToStringFloatDoubleCharProperties()
    println("[data_class_double_hash_signed_zero_nan]")
    caseDataClassDoubleHash()
    println("[data_class_to_string_nested_user_defined_class_properties]")
    caseDataClassToStringNestedUserDefinedClassProperties()
    println("[data_class_to_string_nullable_float_double_char_properties]")
    caseDataClassToStringNullableFloatDoubleCharProperties()
    println("[narrow_primitive_compare_to_safe_call]")
    caseNarrowPrimitiveCompareToSafeCall()
    caseUnsignedWidthCompareToAndLexicalSelection()
    println("[mixed_floating_point_compare_to]")
    caseMixedFloatingPointCompareTo()
    println("[mixed_floating_point_compare_to_edges]")
    caseMixedFloatingPointCompareToEdges()
    println("[mixed_floating_point_compare_to_safe_call]")
    caseMixedFloatingPointCompareToSafeCall()
    println("[primitive_compare_to]")
    casePrimitiveCompareTo()
    println("[atomic_scalar_reference_and_int_operations]")
    caseAtomicScalarReferenceAndIntOperations()
    println("[atomic_nominal_nullable_load]")
    caseAtomicNominalNullableLoad()
    println("[atomic_dynamic_string_reference_identity]")
    caseAtomicDynamicStringReferenceIdentity()
    println("[atomic_array_named_store_at]")
    caseAtomicArrayNamedStoreAt()
    println("[migrated_char_compare_to_normalizes_utf16_boundaries]")
    caseMigratedCharCompareToNormalizesUTF16Boundaries()
    println("[migrated_char_compare_to_distinguishes_generic_dispatch]")
    caseMigratedCharCompareToDistinguishesGenericDispatch()
    println("[migrated_comparable_char_local_escape_analysis]")
    caseMigratedComparableCharLocalEscapeAnalysis()
    println("[kuu_999_closed_floating_point_range_members]")
    case_kuu_999_closed_floating_point_range_members()
    println("[kuu_2918_contains_any_abstract_set]")
    caseKuu2918ContainsAnyAbstractSet()
    println("[kuu_range_progression_step1_equality]")
    case_kuu_range_progression_step1_equality()
    println("[kuu_range_until_empty_step]")
    case_kuu_range_until_empty_step()
    println("[kuu_range_until_min_bound]")
    case_kuu_range_until_min_bound()
    println("[tailrec_rebound_callback]")
    case_tailrec_rebound_callback()
    println("[opaque_instant_erased_cast_and_bound_equals]")
    caseOpaqueInstantErasedCastAndBoundEquals()
    println("[build_map_day21_count_steps]")
    caseBuildMapDay21CountSteps()
}

private fun case_tailrec_rebound_callback() {
    tailrec fun rebind(n: Int, callback: (Int) -> Int): Int {
        if (n == 0) return callback(n)
        return rebind(n - 1) { value -> callback(value + 1) }
    }
    println(rebind(2) { it })
}

@OptIn(kotlin.time.ExperimentalTime::class)
private fun caseOpaqueInstantErasedCastAndBoundEquals() {
    val first = Instant.fromEpochMilliseconds(-1)
    val second = Instant.fromEpochMilliseconds(-1)
    val instant: Any = first
    val unrelated: Any = "not an instant"
    println(instant is Instant)
    println(unrelated is Instant)
    println((first::equals)(second))
}

private fun caseBufferedOutputStreamBoundaries() {
    val sink = java.io.ByteArrayOutputStream()
    for (size in listOf(0,-1)) try { sink.buffered(size); println("accepted") } catch(e: IllegalArgumentException) { println("bad") }
    val b: java.io.OutputStream = sink.buffered(3)
    println(b === sink)
    println(b.buffered(0) === b)
    b.write(1)
    b.write(2)
    println(sink.size())
    b.write(3)
    println(sink.size())
    b.write(4)
    println(sink.size())
    b.flush()
    println(sink.toByteArray().joinToString(","))
    b.write(byteArrayOf(5,6,7,8))
    println(sink.toByteArray().joinToString(","))
    b.write(9)
    b.close()
    println(sink.toByteArray().joinToString(","))
}

// KUU-2918: Collection.contains bridges return false for an incompatible erased value.
class MySet<K, V, E : Map.Entry<K, V>> : AbstractSet<E>() {
    override fun contains(element: E): Boolean = element.key !== null
    override val size: Int get() = 0
    override fun isEmpty(): Boolean = false
    override fun containsAll(elements: Collection<E>) = false
    override fun iterator(): Iterator<E> = TODO()
}

private class TestEntry<K, V>(
    override val key: K,
    override val value: V
) : Map.Entry<K, V>

private fun caseKuu2918ContainsAnyAbstractSet() {
    val set = MySet<Int, Int, Map.Entry<Int, Int>>()
    println(set.contains(object {} as Any?))

    val erased: Collection<Any?> = set
    println(erased.contains(object {} as Any?))
    println(erased.contains(TestEntry(1, 2)))
}
