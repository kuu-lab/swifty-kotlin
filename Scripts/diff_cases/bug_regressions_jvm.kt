// DIFF_JVM
// JVM-origin regressions also run in the native lane to preserve shared behavior coverage.

import kotlin.reflect.KProperty

class ValueDelegate
operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 1
private fun case_kuu2023_local_operator_priority() {
    operator fun ValueDelegate.getValue(thisRef: Any?, property: KProperty<*>): Int = 2
    val answer by ValueDelegate()
    println(answer)
}

// KUU-1082: .next() on iterator {} builder results
// (KIR verifier: expression read but never defined; exhaustion must throw
// a catchable NoSuchElementException, not panic)
private fun case_kuu1082_iterator_builder_next() {
    println(iterator { yield(10) }.next())

    val it: Iterator<Int> = iterator { yield(10) }
    println(it.next())

    val it2 = iterator { yield(1); yield(2) }
    while (it2.hasNext()) {
        println(it2.next())
    }

    val it3 = iterator { yield(9) }
    println(it3.next())
    try {
        it3.next()
        println("no throw")
    } catch (e: NoSuchElementException) {
        println("caught NSEE")
    }
}

// KUU-1394: MutableList.addFirst/addLast and MutableMap.remove(key, value)
// were missing from the bundled stdlib surface (on JVM they resolve as
// java.util.SequencedCollection members of List and the java.util.Map.remove
// key/value default method). ArrayDeque's own addFirst/addLast members must
// keep winning over the new extensions, and the two-argument remove must
// only drop the entry when the key is currently mapped to the given value.
private fun case_kuu1394_mutable_ends_map_remove() {
    val l = mutableListOf(2, 3)
    l.addFirst(1)
    l.addLast(4)
    println(l)
    println(l.removeFirst())
    println(l.removeLast())

    val e = mutableListOf<Int>()
    e.addLast(5)
    e.addFirst(0)
    println(e)

    val d = ArrayDeque<Int>()
    d.addFirst(1)
    d.addLast(2)
    println(d)

    val m = mutableMapOf(1 to "a", 2 to "b")
    println(m.remove(1, "a"))
    println(m.remove(1, "a"))
    println(m.remove(2, "x"))
    println(m.remove(9, "a"))

    val n = mutableMapOf<String, Int?>("a" to null, "b" to 2)
    println(n.remove("a", null))
    println(n.remove("b", null))
    println(n.remove("z", null))

    val p: MutableMap<out Int, String> = mutableMapOf(5 to "v")
    println(p.remove(5, "v"))

    val oneArgProjection: MutableMap<out Int, String> = mutableMapOf(6 to "w")
    println(oneArgProjection.remove(6))
    println(oneArgProjection.remove(6))

    println(m)
    println(l)
}

// KUU-1420: `for (e in map)` elements are real Map.Entry objects. On
// MutableMap the element is MutableEntry and setValue writes through; on
// read-only Map the element supports key/value reads. Destructuring keeps
// yielding key/value pairs.
private fun case_kuu1420_for_loop_map_entry() {
    val mutable = mutableMapOf("a" to 1, "b" to 2)
    for (e in mutable) {
        e.setValue(e.value + 10)
    }
    println(mutable)
    for (e in mutable) {
        println("${e.key}:${e.value}")
    }

    val readOnly: Map<String, Int> = mapOf("x" to 7, "y" to 8)
    for (e in readOnly) {
        println("${e.key}=${e.value}")
    }

    for ((k, v) in mutable) {
        println("$k->$v")
    }
    for ((k, v) in readOnly) {
        println("$k,$v")
    }
}

private fun case_kuu1853_nullable_string_assignment() {
    var s: String? = null
    s = if (true) "x" else "y"
    println(s)

    var s2: String? = null
    s2 = "direct"
    println(s2)

    var number: Int? = null
    number = 1
    println(number)

    var flag: Boolean? = null
    flag = true
    println(flag)

    var initialized: String? = "initial"
    initialized = "updated"
    println(initialized)
}

private fun case_kuu1877_byteshort_times_div_rem() {
    val byte: Byte = 6
    val short: Short = 9
    println(byte.times(3))
    println(byte.div(2))
    println(byte.rem(4))
    println(short.times(3))
    println(short.div(2))
    println(short.rem(4))

    val nullableByte: Byte? = byte
    val nullableShort: Short? = short
    println(nullableByte?.times(3))
    println(nullableByte?.div(2))
    println(nullableByte?.rem(4))
    println(nullableShort?.times(3))
    println(nullableShort?.div(2))
    println(nullableShort?.rem(4))

    val nullByte: Byte? = null
    val nullShort: Short? = null
    println(nullByte?.times(3))
    println(nullByte?.div(2))
    println(nullByte?.rem(4))
    println(nullShort?.times(3))
    println(nullShort?.div(2))
    println(nullShort?.rem(4))
}

// KUU-629: MutableList.set/add(index, element)/addAll(index, collection) must
// throw IndexOutOfBoundsException for an out-of-range index, not a raw Throwable.
private fun case_kuu629_mutable_list_indexed_mutation_out_of_bounds() {
    val l = mutableListOf(1, 2)
    try {
        l[5] = 9
        println("set-missing")
    } catch (e: IndexOutOfBoundsException) {
        println("set-ioobe")
    } catch (e: Exception) {
        println("set-other")
    }

    try {
        l.add(5, 9)
        println("add-missing")
    } catch (e: IndexOutOfBoundsException) {
        println("add-ioobe")
    } catch (e: Exception) {
        println("add-other")
    }

    try {
        l.addAll(5, listOf(9))
        println("addAll-missing")
    } catch (e: IndexOutOfBoundsException) {
        println("addAll-ioobe")
    } catch (e: Exception) {
        println("addAll-other")
    }

    try {
        l[-1] = 9
        println("set-neg-missing")
    } catch (e: IndexOutOfBoundsException) {
        println("set-neg-ioobe")
    }

    // In-bounds indexed mutation still succeeds.
    l[0] = 7
    l.add(1, 8)
    l.addAll(2, listOf(9))
    println(l)
}

// KUU-631: Array.contentDeepHashCode() is java.util.Arrays.deepHashCode —
// result = 31 * result + elementHashCode(element) folded in 32-bit wrapping
// Int at every step (recursing into nested arrays). KSwiftK's runtime bridge
// accumulated in 64-bit Int, so any fold whose running total leaves Int32
// range — deep nesting, long arrays, or large-hashCode elements — diverged
// from kotlinc.

private fun case_kuu631_array_deep_hashcode_int32_wrap() {
    // The Linear repro: a 3-deep tree whose combines overflow Int32.
    val deep8 = arrayOf(
        arrayOf(arrayOf(1, 2), arrayOf(3, 4)),
        arrayOf(arrayOf(5, 6), arrayOf(7, 8)),
        arrayOf(arrayOf(9, 10), arrayOf(11, 12))
    )
    println(deep8.contentDeepHashCode())

    // A shallow array still overflows once element hashCodes are large:
    // string elements push 31*acc + h past Int32 within 2-3 combines.
    val strings = arrayOf(
        "averylongstringvaluethathashesbig",
        "anotherlongstringvalueforthepair",
        "yetanotherstringtooverflow"
    )
    println(strings.contentDeepHashCode())

    // Long flat arrays wrap mid-fold even with small Int elements.
    val longFlat = Array(40) { it * 31 + 7 }
    println(longFlat.contentDeepHashCode())

    // Nested arrays recurse: IntArray elements hash as their Int values and
    // a nested object array folds supplementary-plane string hashCodes.
    val intNested: Array<Any?> = arrayOf(
        intArrayOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10),
        arrayOf("𐀀", "😀")
    )
    println(intNested.contentDeepHashCode())

    // Consistency: equal deep content must hash equally, and differ for
    // different content.
    val left = arrayOf(arrayOf(1, 2), arrayOf(3, 4))
    val same = arrayOf(arrayOf(1, 2), arrayOf(3, 4))
    val different = arrayOf(arrayOf(1, 2), arrayOf(4, 3))
    println(left.contentDeepHashCode() == same.contentDeepHashCode())
    println(left.contentDeepHashCode() == different.contentDeepHashCode())
    println(left.contentDeepHashCode())
    println(different.contentDeepHashCode())
}

private fun case_kuu678_mutable_list_remove_member() {
    val values: MutableList<Int> = mutableListOf(1, 2, 1)
    println(values.remove(1))
    println(values)
    println(values.remove(3))
    println(values)
}

// KUU-745: Sequence.elementAt must throw a catchable IndexOutOfBoundsException.
private fun case_kuu745_sequence_element_at_out_of_bounds() {
    try {
        sequenceOf(1, 2, 3).elementAt(10)
        println("missing-positive")
    } catch (e: IndexOutOfBoundsException) {
        println("caught-index")
    }

    try {
        sequenceOf(1, 2, 3).elementAt(-1)
        println("missing-negative")
    } catch (e: Exception) {
        println("caught-exception")
    }
}

// KUU-1860: Match Kotlin/JVM MutableMap.putIfAbsent for absent, present, and null mappings.
// Pinned upstream program: https://github.com/DmitryTsyvtsyn/Kotlin-Algorithms-and-Design-Patterns/blob/1f89f062a056e24cc289ffdd0c6e23cadf8df887/src/main/kotlin/structures/Graph.kt

private fun case_kuu_1860_mutable_map_put_if_absent() {
    val values = linkedMapOf<String, String?>("null" to null, "present" to "old")
    println(values.putIfAbsent("new", "first"))
    println(values.putIfAbsent("present", "replacement"))
    println(values.putIfAbsent("null", "filled"))
    println(values.entries.joinToString(",") { "${it.key}=${it.value}" })
}

// KUU-2207: local generic class type parameters resolve in constructors and members.
private fun case_kuu_2207_minimal_local_generic_class() {
    class Local<T>(val value: T)
    println(Local<String>("OK").value)
}

private fun case_kuu_2790_lambda_postfix_increment() {
    var counter = 1
    val increment: () -> Int = { counter++ }
    println(increment())
    println(counter)

    val decrement: () -> Int = { counter-- }
    println(decrement())
    println(counter)

    var arrayCounter = 10
    val values = Array<Int>(2) { arrayCounter++ }
    println(values[0])
    println(values[1])
    println(arrayCounter)
}

// KUU-2851: List/Iterable single and elementAt extension declarations.
private fun case_kuu_2851_jvm_collection_element_accessors() {
    val values = listOf(1, 2, 3)
    println(values.singleOrNull())
    println(values.singleOrNull { it == 2 })
    println(values.singleOrNull { it > 0 })
    println(listOf(2).single())
    println(values.single { it == 2 })
    println(values.elementAtOrNull(5))
    println(values.elementAtOrElse(5) { it })
    println(values.elementAt(1))
    val iterable: Iterable<Int> = values
    println(iterable.singleOrNull())
    println(iterable.elementAtOrNull(1))
    val singleton: Iterable<Int> = listOf(2)
    println(singleton.single())
}

// KUU-2857: StringBuilder JVM declarations expose setCharAt alongside existing mutations.
private fun case_kuu_2857_string_builder_set_char_at() {
    val sb = StringBuilder("abc")
    sb.setCharAt(0, 'z')
    println(sb)
    sb.setLength(2)
    println(sb.substring(0, 2))
    sb.deleteRange(0, 1)
    println(sb)
}

// KUU-2937: primitive member calls on values smartcast to primitives via
// `is`/`!is` on `Any` must operate on the unboxed value, not the box handle.
// Adapted from JetBrains intrinsics/charToInt.kt.
private fun case_kuu_2937_smartcasted_char_toint_via_any() {
    val x: Any = 'A'
    var y = 0
    if (x is Char) { y = x.toInt() }
    println(y)

    val l: Any = 99L
    if (l is Long) { println(l.toInt()) }
    if (l is Long) { println(l + 1) }

    val d: Any = 1.5
    if (d is Double) { println(d.toInt()) }
    if (d is Double) { println(d + 0.5) }

    val i: Any = 42
    if (i is Int) { println(i.toLong()) }
    if (i is Int) { println(i.inv()) }

    val b: Any = 5.toByte()
    if (b is Byte) { println(b.toInt()) }

    val s: Any = 6.toShort()
    if (s is Short) { println(s.toInt()) }
}

private fun case_kuu_3043_indexed_numeric_plus_assign() {
    val longs = mutableListOf(0L, 0L, 0L)
    longs[1] += 5
    println(longs)

    val doubles = mutableListOf(0.0, 0.0)
    doubles[1] += 5
    println(doubles)

    val ints = mutableListOf(0, 0, 0)
    ints[1] += 5
    println(ints)
}

// KUU-3374: deprecated String case-conversion APIs remain compilable warnings.
private fun case_kuu_3374_deprecated_string_case_conversion() {
    println("Abc".decapitalize())
    println("aBc".capitalize())
}

// KUU-3413: JVM StringBuilder exposes getChars with source and destination offsets.
private fun case_kuu_3413_string_builder_get_chars() {
    val destination = charArrayOf('_', '_', '_', '_')
    StringBuilder("ab").getChars(0, 2, destination, 1)
    println(destination.concatToString())
}

interface Reader { fun read(): Int }
fun String.reader(): Reader = object : Reader {
    override fun read(): Int = get(0).code
}
private fun caseKuu2050ImplicitStringReceiver() { println("A".reader().read()) }

// KUU-3471: Char.toFloat() converts the UTF-16 code unit to Float like the
// other deprecated Char numeric conversions.
private fun case_kuu_3471_char_tofloat() {
    println('a'.toFloat())
    println('A'.toFloat())
    println('0'.toFloat())
    println('z'.toFloat())
    println('\u0000'.toFloat())
    println('\uFFFF'.toFloat())
    println('\uD800'.toFloat())
    println(Char.MIN_VALUE.toFloat())
    println(Char.MAX_VALUE.toFloat())
}

private fun case_kuu_3638_callref_primitive_tostring() {
    // Primitive `Type::toString` callable references invoked as function
    // values: the unbound receiver argument crosses the erased `Any`
    // member-bridge boundary and must arrive boxed (KUU-3638).
    val boolToString: (Boolean) -> String = Boolean::toString
    println(boolToString(true))
    println(boolToString(false))
    val charToString: (Char) -> String = Char::toString
    println(charToString('A'))
    println(charToString('0'))
    val intToString: (Int) -> String = Int::toString
    println(intToString(42))
    val longToString: (Long) -> String = Long::toString
    println(longToString(Long.MIN_VALUE))
    val floatToString: (Float) -> String = Float::toString
    println(floatToString(1.5f))
    val doubleToString: (Double) -> String = Double::toString
    println(doubleToString(-0.0))
    println(doubleToString(3.25))
    val byteToString: (Byte) -> String = Byte::toString
    println(byteToString(7))
    val shortToString: (Short) -> String = Short::toString
    println(shortToString(300))
    val ulongToString: (ULong) -> String = ULong::toString
    println(ulongToString(ULong.MAX_VALUE))
    // Bound receiver keeps the same box through the member bridge.
    val b = true
    val boundRef: () -> String = b::toString
    println(boundRef())
    // Direct-call control: already used the typed bridge path.
    println(true.toString())
    // `Any::toString` invoked with primitive arguments.
    val anyToString: (Any) -> String = Any::toString
    println(anyToString(true))
    println(anyToString(42))
    println(anyToString("hi"))
}

// KUU-3661: map/forEach-family HOFs over List<Double?>/List<Long?>/List<ULong?>
// must preserve the null-vs-value distinction across the erased callback
// boundary. Unboxing an element whose box payload collides with the null
// sentinel (Long.MIN_VALUE, ULong 2^63, Double -0.0) must not turn it into
// null, and a real null element must not decode as the colliding value.
private fun case_kuu_3661_nullable_primitive_hof() {
    println(listOf(1.5, null, -0.0).map { it.toString() })
    println(listOf(1L, null, Long.MIN_VALUE).map { it.toString() })
    println(listOf(1.5f, null, -0.0f).map { it.toString() })
    println(listOf(1uL, null, ULong.MAX_VALUE).map { it.toString() })
    println(listOf(1, null, 2).map { it.toString() })
    println(listOf("a", null, "b").map { it.toString() })

    listOf(1L, null, Long.MIN_VALUE).forEach { println(it.toString()) }
    listOf(1.5, null, -0.0).forEach { println(it.toString()) }

    println(listOf(1L, null, Long.MIN_VALUE).count { it != null })
    println(listOf(1.5, null, -0.0).count { it != null })
    println(listOf(1L, null, Long.MIN_VALUE).filter { it != null })
    println(listOf(1.5, null, -0.0).filter { it != null })

    // Adjacent boundaries the same sentinel boxes must survive: comparator
    // dispatch, fold accumulators, sequence transform results, filterNotNull.
    println(listOf<Long?>(1L, null, Long.MIN_VALUE).sortedWith(compareBy { it }))
    println(listOf<Double?>(1.5, null, -0.0).sortedWith(compareBy { it }))
    println(listOf(1L, null, Long.MIN_VALUE).fold(-1L as Long?) { acc, it -> (acc ?: 0L) + (it ?: 0L) })
    println(listOf(1.5, null, -0.0).fold(-1.5 as Double?) { acc, it -> (acc ?: 0.0) + (it ?: 0.0) })
    println(sequenceOf(1L, null, Long.MIN_VALUE).map { it }.toList())
    println(sequenceOf(1.5, null, -0.0).map { it }.toList())
    println(listOf<Long?>(1L, null, Long.MIN_VALUE).filterNotNull())
    println(listOf<Double?>(1.5, null, -0.0).filterNotNull())

    // Non-nullable element lists keep the same paths honest.
    println(listOf(1L, 2L, Long.MIN_VALUE).map { it + 1L })
    println(listOf(1.5, -0.0, 2.5).map { it * 2.0 })
    println(listOf(1uL, 2uL, ULong.MAX_VALUE).map { it.toString() })
}

// KUU-3661: toString() on nullable Float?/Double?/ULong? receivers must
// render "null" for real nulls — their null sentinel bit pattern coincides
// with a legitimate value (0.0/-0.0/ULong 2^63), so the tagged Any-member
// bridge needs a null check first. Real sentinel-colliding values must keep
// their actual digits, and every other primitive must be unaffected.
private fun case_kuu_3661_nullable_primitive_toString() {
    val nullDouble: Double? = null
    val nullFloat: Float? = null
    val nullULong: ULong? = null
    val nullLong: Long? = null
    val nullInt: Int? = null
    val nullChar: Char? = null
    val nullBool: Boolean? = null
    println(nullDouble.toString())
    println(nullFloat.toString())
    println(nullULong.toString())
    println(nullLong.toString())
    println(nullInt.toString())
    println(nullChar.toString())
    println(nullBool.toString())

    val negZero: Double? = -0.0
    val negZeroF: Float? = -0.0f
    val ulongMax: ULong? = ULong.MAX_VALUE
    val ulongSentinel: ULong? = 9223372036854775808uL
    val longMin: Long? = Long.MIN_VALUE
    println(negZero.toString())
    println(negZeroF.toString())
    println(ulongMax.toString())
    println(ulongSentinel.toString())
    println(longMin.toString())

    // Safe calls distinguish nullable minimum values from the null branch.
    val intMin: Int? = Int.MIN_VALUE
    println(intMin?.toString())
    println(longMin?.toString())
    println(nullInt?.toString())
    println(nullLong?.toString())

    // Non-null receivers must keep working through the same fallback path.
    println((-0.0).toString())
    println((-0.0f).toString())
    println(ULong.MAX_VALUE.toString())
    println(9223372036854775808uL.toString())
    println(Long.MIN_VALUE.toString())
    println(0.0.toString())
    println(1.5.toString())
}

private fun case_safe_scalar_rendering_preserves_non_null_bits() {
    fun nonNullLong(value: Long) = value?.toString()
    fun nonNullDouble(value: Double) = value?.toString()
    fun nonNullULong(value: ULong) = value?.toString()

    fun narrowedLong(value: Long?): String? {
        if (value == null) return null
        return value?.toString()
    }
    fun narrowedDouble(value: Double?): String? {
        if (value == null) return null
        return value?.toString()
    }
    fun narrowedULong(value: ULong?): String? {
        if (value == null) return null
        return value?.toString()
    }

    println(nonNullLong(Long.MIN_VALUE))
    println(nonNullDouble(-0.0))
    println(nonNullULong(9223372036854775808uL))
    println(narrowedLong(Long.MIN_VALUE))
    println(narrowedDouble(-0.0))
    println(narrowedULong(9223372036854775808uL))
    println(narrowedLong(null))
    println(narrowedDouble(null))
    println(narrowedULong(null))
}

// KUU-3819: Map.values is a MutableCollection and resolves Iterable extrema
// through the collection member fallback. Arity-first candidate selection
// bound maxOrNull() to the bundled Iterable<Double> overload, which threw
// ClassCastException unboxing Int elements as Double. Element-type-aware
// candidate selection must pick the generic Comparable overload instead.
private fun case_kuu_3819_map_values_maxornull() {
    val values = mapOf(1 to 11, 2 to 12).values
    println(values.minOrNull())
    println(values.maxOrNull())

    val mutable: MutableCollection<Int> = mutableListOf(3, 1, 2)
    println(mutable.minOrNull())
    println(mutable.maxOrNull())

    val doubles: MutableCollection<Double> = mutableListOf(1.5, 2.5)
    println(doubles.minOrNull())
    println(doubles.maxOrNull())

    val empty: Collection<Int> = listOf()
    println(empty.maxOrNull())
}

// KUU-3952: JVM stdlib IntProgression must align `last` to the
// step like upstream getProgressionLastElement (e.g. (1..6 step 2).last == 5).
private fun case_kuu_3952_jvm_int_progression_step_last() {
    // Basic alignment: the closed-range end is pulled back to the final
    // element reachable by step.
    println((1..6 step 2).last)
    println(1..6 step 2)
    println((1..7 step 2).last)
    println(1..10 step 3)
    println(1..9 step 3)
    println((1..5 step 1).last)
    // Negative direction keeps sign through step.
    println(6 downTo 1 step 2)
    println((6 downTo 1 step 2).last)
    println(5 downTo 1 step 2)
    println(10 downTo 0 step 3)
    // Empty progressions keep the original end bound.
    println(5..1 step 2)
    println(0 downTo 1 step 2)
    // Iteration order is unchanged by the alignment.
    for (x in 1..6 step 2) { println(x) }
    for (x in 10 downTo 0 step 3) { println(x) }
    println((1..6 step 2).toList())
    println((10 downTo 0 step 3).toList())
    println((5..1 step 2).toList())
    // Overflow edges: wrapping arithmetic must not misalign `last`.
    println(0..2147483647 step 2)
    println((2147483645..2147483647 step 2).last)
    println((-2147483648..2147483647 step 3).last)
    println((-2147483648..0 step 2).last)
    println((2147483647 downTo -2147483648 step 3).last)
    // equals/hashCode observe the aligned last element.
    println((1..6 step 2) == (1..5 step 2))
    println((1..6 step 2).hashCode() == (1..5 step 2).hashCode())
}

fun oneCapture(a: Double): Double {
    fun within(x: Double, y: Double): Double = x + y + a
    var x = 1.0
    var y = 2.0
    fun rxy(): Double = within(x, y)
    return rxy()
}

fun twoCaptures(a: Double, b: Double): Double {
    fun within(x: Double, y: Double): Double = x + y + a + b
    var x = 1.0
    var y = 2.0
    fun rxy(): Double = within(x, y)
    return rxy()
}

fun directCall(a: Double, b: Double): Double {
    fun within(x: Double, y: Double): Double = x + y + a + b
    return within(1.0, 2.0)
}

fun noCapture(): Double {
    fun within(x: Double, y: Double): Double = x + y
    var x = 1.0
    var y = 2.0
    fun rxy(): Double = within(x, y)
    return rxy()
}

private fun caseKuu2328SiblingLocalFunctionCaptures() {
    println(oneCapture(10.0))
    println(twoCaptures(10.0, 20.0))
    println(directCall(10.0, 20.0))
    println(noCapture())
}

// KUU-4037: a function value stored into an array-backed generic collection
// used to be re-wrapped in a fresh function box on every erased-storage
// crossing, minting a new object each time — so `===`, `contains`, `indexOf`,
// `remove`, `setOf` dedup and `Map` key lookups all silently failed. The
// container slot now keeps the already-boxed value's own object, matching
// kotlinc's single-object semantics.

private fun case_kuu_4037_function_value_identity_in_collections() {
    val f: (Int) -> Unit = { }
    println(listOf(f)[0] === f)
    println(arrayOf(f)[0] === f)
    println(f in listOf(f))
    println(f in setOf(f))

    val m = mutableMapOf<(Int) -> Unit, Int>()
    m[f] = 1
    println(m[f])

    println((f to 1).first === f)
    val a: Any? = f
    println(a === f)

    val ml = mutableListOf(f)
    println(ml[0] !== f)
    println(ml.indexOf(f))
    println(ml.remove(f))

    // Function values whose parameters/return are non-Any (a raw-value ABI)
    // must keep identity too: the box already serves the declared element
    // signature it is read back as.
    val g1: (Int) -> Int = { it + 1 }
    val g2: (Int) -> Int = { it + 2 }
    println(listOf(g1)[0] === g1)
    println(listOf(g1)[0](9))
    println(listOf(g1, g1, g2).map { it(9) })
    println(setOf(g1, g1, g2).size)

    val m2 = mutableMapOf<(Int) -> Int, String>()
    m2[g1] = "a"
    m2[g2] = "b"
    println(m2[g1])
    println(m2[g2])

    // Arity-2 and receiver lambdas round-trip through the same erased slots.
    val two: (Int, Int) -> Int = { x, y -> x + y }
    println(listOf(two)[0] === two)
    println(listOf(two)[0](3, 4))
    val ext: String.() -> Int = { length }
    println(listOf(ext)[0] === ext)
    println(listOf(ext)[0]("abc"))

    // An explicitly widened element type still invokes through the declared
    // signature — the value itself stays the same object.
    val cov: () -> Int = { 42 }
    val covList: List<() -> Any> = listOf(cov)
    println(covList[0]())
    println(covList[0] === cov)
}

// KUU-4052: JVM IntProgression membership (`in`), `isEmpty`, and
// nested `step` dispatch to kotlin.ranges facade/class methods instead of
// failing with "Unsupported JVM membership receiver/member".
private fun case_kuu_4052_jvm_int_progression_membership() {
    // Membership on a stepped IntProgression.
    println(5 in (1..6 step 2))
    println(3 in (1..6 step 2))
    println(4 in (1..6 step 2))
    println(5 !in (1..6 step 2))
    println(4 !in (1..6 step 2))
    // Empty progressions never contain a member.
    println(5 in (5..1 step 2))
    // Membership on descending progressions materialized by downTo.
    println(5 in (5 downTo 1))
    println(4 in (5 downTo 1))
    println(6 in (5 downTo 1))
    println(5 in (5 downTo 1 step 2))
    println(3 in (5 downTo 1 step 2))
    println(4 in (5 downTo 1 step 2))
    // isEmpty dispatches on the IntProgression class member.
    println((5..1 step 2).isEmpty())
    println((1..6 step 2).isEmpty())
    println((5 downTo 1 step 2).isEmpty())
    // A raw `downTo` receiver materializes an IntProgression even though its
    // marker type looks like IntRange; member calls must dispatch on the
    // progression class (a JVM IntRange receiver would fail verification).
    println((5 downTo 1).isEmpty())
    println((0 downTo 0).isEmpty())
    println((5 downTo 1).first)
    println((5 downTo 1).last)
    println((5 downTo 1).step)
    println((5 downTo 1).contains(3))
    println((5 downTo 1).reversed())
    val descending = 5 downTo 1
    println(descending.isEmpty())
    println(descending.step)
    println(descending.last)
    println(3 in descending)
    for (i in 3 downTo 1) { println(i) }
    // Nested step resolves the IntProgression.step infix operator.
    println((1..10 step 3) step 2)
    println((6 downTo 1 step 2) step 3)
    val p = 1..10 step 3
    println(p step 2)
    println(p.contains(7))
    println(p.contains(8))
    // Long-range endpoints keep the Long-widened modulo check exact.
    println(1 in (-2147483648..2147483647 step 2))
    println(0 in (-2147483648..2147483647 step 2))
    println(2147483646 in (-2147483648..2147483647 step 2))
    // Existing range surfaces are unchanged.
    println(5 in (1..10))
    println(5 in (1 until 10))
    println((1..6 step 2).first)
    println((1..6 step 2).last)
    println((1..6 step 2).step)
}

// KUU-4071: member equals(other: Any?) on a Char receiver must box through the
// wrapper type instead of failing with "Unsupported JVM member: equals".
private fun case_kuu_4071_char_member_equals() {
    println('a'.equals('b'))
    println('a'.equals('a'))
    val c: Char = 'x'
    println(c.equals('x'))
    println(c.equals('y'))
    println(c.equals("x"))
    println(c.equals(null))
    println(c.equals(120))

    val nc: Char? = 'x'
    println(nc?.equals('x'))
    println(nc?.equals('y'))
    val missing: Char? = null
    println(missing?.equals('x'))

    println(1.equals(1))
    println(1.equals(1L))
    println(1L.equals(1L))
    println(true.equals(true))
    println(true.equals(1))
    println(1.5.equals(1.5))
    println(1.5f.equals(1.5f))
    println(Double.NaN.equals(Double.NaN))
    println((-0.0).equals(0.0))
    println(1u.equals(1u))
    println(1u.equals(1))
    println(127.toByte().equals(127.toByte()))
    println(1.toShort().equals(1.toShort()))
    println('a'.equals(97))
}

// KUU-4120: a `var` captured by a local/anonymous function or object literal
// created inside a `while` body must share one cell with the loop condition.
// Boxing it lazily at the capture site re-created the cell every iteration
// and left the condition reading a stale unboxed register -> infinite loop.
private fun case_kuu_4120_capture_cell_in_while_body() {
    // Anonymous function created in the loop body captures `j`; `j++` must
    // reach the same storage `j < 3` reads.
    var j = 0
    while (j < 3) {
        println((fun(): Int = j)())
        j++
    }
    println("done " + j)

    // The same capture through a named local function.
    var k = 0
    while (k < 3) {
        fun read(): Int = k
        println(read())
        k++
    }
    println("done " + k)

    // Writes performed inside the anonymous function itself.
    var m = 0
    while (m < 3) {
        val bump = fun(): Int { m += 1; return m }
        println(bump())
    }
    println("done " + m)

    // `var` declared without an initializer, first assigned before the loop.
    var n: Int
    n = 0
    while (n < 2) {
        val read = fun(): Int = n
        println(read())
        n++
    }
    println("done " + n)

    // Object-literal member capturing the loop variable.
    var p = 0
    while (p < 2) {
        val box = object {
            fun read(): Int = p
        }
        println(box.read())
        p++
    }
    println("done " + p)

    // do-while: the condition is lowered after the body but the capture cell
    // must still be the single one created at `var q`.
    var q = 0
    do {
        val read = fun(): Int = q
        println(read())
        q++
    } while (q < 2)
    println("done " + q)
}

// KUU-4167: an unsuffixed integer literal adapts to the wider primitive
// parameter of the selected minOf/maxOf overload, matching kotlinc.
private fun case_kuu_4167_maxof_minof_literal_widening() {
    println(maxOf(1, 2L))
    println(minOf(1, 2L))
    println(maxOf(1L, 2))
    println(minOf(1L, 2))
    println(maxOf(1, 2))
    println(minOf(1, 2))
    println(maxOf(1, 2, 3L))
    println(minOf(1, 2L, 3))
    println(maxOf(-5, 2L))
    println(minOf(-5L, 2))
    val x = 5L
    println(maxOf(1, x))
    println(minOf(x, 2))
    println(maxOf(7, 2, 9L))
    println(maxOf(1, 5000000000))
    println(minOf(1, 5000000000))
    println(maxOf(1, 2, 5000000000))
}

// KUU-4319: Regex must match isolated UTF-16 surrogate code units the way
// java.util.regex does, and match results/replacements must round-trip them
// instead of collapsing to U+FFFD.
private fun case_kuu_4319_regex_isolated_surrogate() {
    val hi = "\uD800"
    val lo = "\uDC00"
    val mixed = "a\uD800b"

    // Property matches on isolated surrogates.
    println(Regex("\\p{Cs}").containsMatchIn(hi))
    println(Regex("\\p{Cs}").containsMatchIn(lo))
    println(Regex("\\p{C}").containsMatchIn(hi))
    println(Regex("[\\uD800-\\uDFFF]").containsMatchIn(lo))
    println(Regex("\\p{Cs}").containsMatchIn(mixed))
    // A well-formed pair is one supplementary scalar, not Cs.
    println(Regex("\\p{Cs}").containsMatchIn("\uD800\uDC00"))
    println(Regex("\\p{IsCOMMON}").containsMatchIn(hi))
    println(Regex("\\p{InHigh Surrogates}").containsMatchIn(hi))
    println(Regex("\\p{InHigh Surrogates}").containsMatchIn(lo))
    println(Regex("\\p{InLow Surrogates}").containsMatchIn(lo))

    // Match results keep UTF-16 offsets; group values round-trip.
    val m = Regex("(a)?(\\p{Cs})").find("xa\uD800b")!!
    println(m.value.length)
    println(m.groupValues[2].length)
    println(m.groupValues[1])
    println(m.range.first)
    println(m.range.last)

    // findAll / replace / replaceFirst / split / matchEntire.
    println(Regex("\\p{Cs}").findAll("a\uD800b\uDC00c").count())
    println("a\uD800b".replace(Regex("\\p{Cs}"), "X").length)
    println("a\uD800b".replaceFirst(Regex("\\p{Cs}"), "X").length)
    println("a\uD800b".split(Regex("\\p{Cs}")).size)
    println(Regex("\\p{Cs}").matchEntire(lo) != null)

    val seq = Regex("\\p{Cs}").findAll("x\uD800y\uDC00").toList()
    println(seq.size)
    println(seq[0].range.first)
    println(seq[1].range.first)
}

private fun case_kuu_4334_local_fun_boxed_capture() {
    val unrelated: () -> Int = { 30 }
    fun local(): Int {
        val x = unrelated
        return x()
    }
    println(local())

    val seed = 4
    fun helper(): Int = seed + 1
    val ref: () -> Int = ::helper
    fun localRef(): Int = ref()
    println(localRef())

    class WrongArity(val value: Int)
    val receiverFn: WrongArity.() -> Int = { value * 2 }
    fun localReceiver(): Int {
        val apply = receiverFn
        return apply(WrongArity(21))
    }
    println(localReceiver())
}

private fun case_kuu_4363_lambda_param_import() {
    listOf(1, 2).forEach { import -> println(import) }
}

private fun case_kuu_4515_local_class_member_capture() {
    val m = mapOf("k" to 5)
    class P(val name: String) { operator fun getValue(r: Any?, p: Any): Int = m.getValue(name) }
    val v: Int by P("k")
    println(v)
}

// Copies the stdout-only JVM M4 fixture: classesConstructorsPropertiesAndDynamicDispatch
interface JvmM4Named {
    val name: String
    fun label(): String = name
}
open class JvmM4Base(val start: Int) {
    protected fun adjusted(value: Int): Int = value + start
    open fun score(): Int = start
}
class JvmM4Counter(var count: Int): JvmM4Base(count), JvmM4Named {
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
fun JvmM4Show(x: JvmM4Named): String = x.label()
// A literal null check must not dispatch to the user-defined equals.
private fun case_jvm_m4_null_literal_comparison() {
    class Strange {
        var calls = 0
        override fun equals(other: Any?): Boolean {
            calls++
            println("equals")
            return true
        }

        override fun hashCode(): Int = 0
    }
    val strange = Strange()
    val left = strange == null
    val right = null == strange
    println(left)
    println(right)
    check(!left && !right && strange.calls == 0)
    val explicit = strange.equals(null)
    println(explicit)
    check(explicit && strange.calls == 1)
}

private interface M4PrivateHelper {
    private fun helper(): Int = 1
    fun run(): Int = helper()
}

private class M4PrivateHelperImplementation : M4PrivateHelper

private fun case_jvm_m4_private_interface_method() {
    val target: M4PrivateHelper = M4PrivateHelperImplementation()
    val result = target.run()
    check(result == 1)
    println(result)
}

private fun case_jvm_m4_class_dispatch() {
    val c = JvmM4Counter()
    println(c.count)
    c.count = 20
    println(c.add(2))
    println(c.doubled)
    println(c.score())
    println(JvmM4Show(c))
    val b: JvmM4Base = c
    println(b.score())
    println(c.protectedCall())
    println(c.privateCall())
}

// Copies the stdout-only JVM M4 fixture: initializationOrderCustomAccessorsAndConstructorChains
fun JvmM4Trace(n: Int): Int { println(n); return n }
open class JvmM4Parent(open val number: Int) {
    val copied = number
    init { println(copied) }
}
class JvmM4Child(override val number: Int): JvmM4Parent(number)
class JvmM4Storage {
    var value = JvmM4Trace(1)
        get() { field += 1; return field }
        set(v) { field = v * 2 }
    init { value = 5; println(2) }
    val fixed: Int
    init { this.fixed = JvmM4Trace(3) }
    var raw: Int
        get() = field
    init { raw = 4 }
    constructor(n: Int) { value = n }
    constructor(): this(6) { value = 7 }
    fun readRaw(): Int = raw
}
private fun case_jvm_m4_initialization_order() {
    val child = JvmM4Child(7)
    println(child.number)
    println(child.copied)
    val store = JvmM4Storage()
    println(store.value)
    println(store.fixed)
    println(store.readRaw())
    store.value += 1
    println(store.value)
}

// Copies the stdout-only JVM M4 fixture: abstractClassesCovariantBridgesAndInterfaceSuper
open class JvmM4Item { open fun number(): Int = 1 }
class JvmM4ChildItem: JvmM4Item() { override fun number(): Int = 2 }
interface JvmM4Factory { fun create(): JvmM4Item; val current: JvmM4Item }
abstract class JvmM4AbstractFactory: JvmM4Factory {
    abstract override fun create(): JvmM4ChildItem
    abstract override val current: JvmM4ChildItem
}
class JvmM4Maker: JvmM4AbstractFactory() {
    override fun create(): JvmM4ChildItem = JvmM4ChildItem()
    override val current: JvmM4ChildItem get() = JvmM4ChildItem()
}
open class JvmM4InheritedFactoryBase {
    fun create(): JvmM4ChildItem = JvmM4ChildItem()
    val current: JvmM4ChildItem = JvmM4ChildItem()
}
class JvmM4InheritedMaker: JvmM4InheritedFactoryBase(), JvmM4Factory
interface JvmM4A { val amount: Int get() = 3; fun score(): Int = 4 }
interface JvmM4B: JvmM4A
class JvmM4C: JvmM4B {
    override val amount: Int get() = super<JvmM4B>.amount + 1
    override fun score(): Int = super<JvmM4B>.score() + 1
}
private fun case_jvm_m4_covariant_super() {
    val factory: JvmM4Factory = JvmM4Maker()
    println(factory.create().number())
    println(factory.current.number())
    val abstractFactory: JvmM4AbstractFactory = JvmM4Maker()
    println(abstractFactory.create().number())
    val c: JvmM4A = JvmM4C()
    println(c.amount)
    println(c.score())
    val inherited: JvmM4Factory = JvmM4InheritedMaker()
    println(inherited.create().number())
    println(inherited.current.number())
}

private fun divisor(): Int { print("arg:"); return 3 }

private fun caseJvmFloorDivNamedSafe() {
    println("[jvm_floordiv_named_safe]")
    val negative = -7L
    val three = 3
    val absent: Long? = null
    val present: Long? = -7L
    println(negative.floorDiv(other = three))
    println(absent?.floorDiv(other = divisor()))
    println(present?.floorDiv(other = divisor()))
}

private fun Long.mod(label: String): String = "$label:$this"
private fun Int.mod(value: Int): Int = value + 80

private class CustomMod {
    fun Long.mod(value: Int): Int = value + 40
    fun run(): Int = 5L.mod(3)
}

private fun caseJvmRuntimeNumericMod() {
    println("[jvm_runtime_numeric_mod]")
    val five = 5L
    val negative = -5L
    val three = 3
    val seven = 7
    val minusThree = -3L
    println(five.mod(three))
    println(negative.mod(three))
    println(7.mod(minusThree))
    println(negative % three)
    println(five.mod("user"))
    println(CustomMod().run())
    println(seven.mod(three))
    val minimum = Long.MIN_VALUE
    println(minimum.mod(-1))
    try { println(five.mod(0)) } catch (e: ArithmeticException) { println("ArithmeticException") }

    val negOne = -1.0
    val one = 1.0
    val posInfinity = Double.POSITIVE_INFINITY
    val negInfinity = Double.NEGATIVE_INFINITY
    println(negOne.mod(posInfinity))
    println(one.mod(negInfinity))
    println(one.mod(posInfinity))
    val negFour = -4.0
    val two = 2.0
    println(1.0 / negFour.mod(two))
    println(one.mod(Double.NaN).isNaN())
    val floatNeg = -1.0f
    val floatPosInfinity = Float.POSITIVE_INFINITY
    println(floatNeg.mod(floatPosInfinity))
    val zero = 0.0
    val floatZero = 0.0f
    val floatOne = 1.0f
    println(one.mod(zero).isNaN())
    println(floatOne.mod(floatZero).isNaN())
    println(1.0 / zero.mod(-two))
}

// KUU-3179: inline object init blocks must forward captures through enclosing lambdas.
fun doSomething(action: () -> Unit) {
    action()
}

class CompilerBug1(result: String) {
    var result = "Failed"
    init {
        run { object { init { doSomething { completed(result) } } } }
    }
    fun completed(value: String) { this.result = value }
}

private fun case_kuu3179_nested_init_lambda_capture() {
    println(CompilerBug1("OK").result)
}

// KUU-3590: preserve the enclosing receiver through run and an object initializer.
class C(result: String) {
    var result: String = "Failed"
    init {
        run {
            object {
                init { completed(result) }
            }
        }
    }
    fun completed(value: String) { this.result = value }
}

private fun case_kuu3590_nested_init_outer_member() { println(C("OK").result) }

fun main() {
    println("[kuu3179_nested_init_lambda_capture]")
    case_kuu3179_nested_init_lambda_capture()
    println("[kuu3590_nested_init_outer_member]")
    case_kuu3590_nested_init_outer_member()
    caseJvmFloorDivNamedSafe()
    caseJvmRuntimeNumericMod()
    println("[jvm_m4_class_dispatch]"); case_jvm_m4_class_dispatch()
    println("[jvm_m4_null_literal_comparison]")
    case_jvm_m4_null_literal_comparison()
    println("[jvm_m4_private_interface_method]")
    case_jvm_m4_private_interface_method()
    println("[jvm_m4_initialization_order]"); case_jvm_m4_initialization_order()
    println("[jvm_m4_covariant_super]"); case_jvm_m4_covariant_super()
    println("[kuu1082_iterator_builder_next]")
    case_kuu1082_iterator_builder_next()
    println("[kuu1394_mutable_ends_map_remove]")
    case_kuu1394_mutable_ends_map_remove()
    println("[kuu1420_for_loop_map_entry]")
    case_kuu1420_for_loop_map_entry()
    println("[kuu1853_nullable_string_assignment]")
    case_kuu1853_nullable_string_assignment()
    println("[kuu1877_byteshort_times_div_rem]")
    case_kuu1877_byteshort_times_div_rem()
    println("[kuu629_mutable_list_indexed_mutation_out_of_bounds]")
    case_kuu629_mutable_list_indexed_mutation_out_of_bounds()
    println("[kuu631_array_deep_hashcode_int32_wrap]")
    case_kuu631_array_deep_hashcode_int32_wrap()
    println("[kuu678_mutable_list_remove_member]")
    case_kuu678_mutable_list_remove_member()
    println("[kuu745_sequence_element_at_out_of_bounds]")
    case_kuu745_sequence_element_at_out_of_bounds()
    println("[kuu_1860_mutable_map_put_if_absent]")
    case_kuu_1860_mutable_map_put_if_absent()
    println("[kuu_2207_minimal_local_generic_class]")
    case_kuu_2207_minimal_local_generic_class()
    println("[kuu2023_local_operator_priority]")
    case_kuu2023_local_operator_priority()
    println("[kuu_2790_lambda_postfix_increment]")
    case_kuu_2790_lambda_postfix_increment()
    println("[kuu_2851_jvm_collection_element_accessors]")
    case_kuu_2851_jvm_collection_element_accessors()
    println("[kuu_2857_string_builder_set_char_at]")
    case_kuu_2857_string_builder_set_char_at()
    println("[kuu_2937_smartcasted_char_toint_via_any]")
    case_kuu_2937_smartcasted_char_toint_via_any()
    println("[kuu_3043_indexed_numeric_plus_assign]")
    case_kuu_3043_indexed_numeric_plus_assign()
    println("[kuu_3374_deprecated_string_case_conversion]")
    case_kuu_3374_deprecated_string_case_conversion()
    println("[kuu_3413_string_builder_get_chars]")
    case_kuu_3413_string_builder_get_chars()
    println("[object_literal_implicit_string_receiver]")
    caseKuu2050ImplicitStringReceiver()
    println("[kuu_3471_char_tofloat]")
    case_kuu_3471_char_tofloat()
    println("[kuu_3638_callref_primitive_tostring]")
    case_kuu_3638_callref_primitive_tostring()
    println("[kuu_3661_nullable_primitive_hof]")
    case_kuu_3661_nullable_primitive_hof()
    println("[kuu_3661_nullable_primitive_toString]")
    case_kuu_3661_nullable_primitive_toString()
    println("[safe_scalar_rendering_preserves_non_null_bits]")
    case_safe_scalar_rendering_preserves_non_null_bits()
    println("[kuu_3819_map_values_maxornull]")
    case_kuu_3819_map_values_maxornull()
    println("[kuu_3952_jvm_int_progression_step_last]")
    case_kuu_3952_jvm_int_progression_step_last()
    println("[sibling_local_function_captures]")
    caseKuu2328SiblingLocalFunctionCaptures()
    println("[kuu_4037_function_value_identity_in_collections]")
    case_kuu_4037_function_value_identity_in_collections()
    println("[kuu_4052_jvm_int_progression_membership]")
    case_kuu_4052_jvm_int_progression_membership()
    println("[kuu_4071_char_member_equals]")
    case_kuu_4071_char_member_equals()
    println("[kuu_4120_capture_cell_in_while_body]")
    case_kuu_4120_capture_cell_in_while_body()
    println("[kuu_4167_maxof_minof_literal_widening]")
    case_kuu_4167_maxof_minof_literal_widening()
    println("[kuu_4319_regex_isolated_surrogate]")
    case_kuu_4319_regex_isolated_surrogate()
    println("[kuu_4334_local_fun_boxed_capture]")
    case_kuu_4334_local_fun_boxed_capture()
    println("[kuu_4363_lambda_param_import]")
    case_kuu_4363_lambda_param_import()
    println("[kuu_4515_local_class_member_capture]")
    case_kuu_4515_local_class_member_capture()
    println("[kuu1971_local_class_sibling_scopes]")
    case_kuu1971_local_class_sibling_scopes()
}

// KUU-1971: same-named local classes must keep their own members.
private fun case_kuu1971_local_class_sibling_scopes() {
    run {
        class S { val a = 1 }
        val s = S(); println("a=${s.a}")
    }
    run {
        class S { var got = 0 }
        val s = S()
        s.got = 5
        println("got=${s.got}")
    }

    run {
        class S { fun first() = "first"; fun shared() = 10 }
        val s: S = S()
        println(s.first())
        println(s.shared())
    }
    run {
        class S { fun second() = "second"; fun shared() = 20 }
        val s: S = S()
        println(s.second())
        println(s.shared())
    }

    class S { val outer = 70 }
    run {
        class S { val inner = 80 }
        val s: S = S()
        println(s.inner)
    }
    val s: S = S()
    println(s.outer)
}
